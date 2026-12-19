-- Sustituye el cobro en línea por reservas con pago presencial.

update public.configuracion_pagos
set pagos_habilitados = false,
    actualizado_en = now()
where id = true;

alter table public.compras
  drop constraint if exists compras_estado_check;

alter table public.compras
  add constraint compras_estado_check check (
    estado in (
      'pendiente_pago', 'reservada', 'pagada', 'abordada', 'rechazada',
      'expirada', 'cancelada', 'revision_manual', 'reembolsada'
    )
  ),
  alter column estado set default 'reservada',
  alter column proveedor_pago set default 'presencial',
  add column if not exists confirmado_por uuid,
  add column if not exists confirmado_por_nombre text,
  add column if not exists confirmado_en timestamptz,
  add column if not exists abordado_por uuid,
  add column if not exists abordado_por_nombre text,
  add column if not exists abordado_en timestamptz,
  add column if not exists cancelado_por uuid,
  add column if not exists cancelado_por_nombre text,
  add column if not exists cancelado_en timestamptz,
  add column if not exists cancelada_por_pasajero_en timestamptz;

create index if not exists compras_reservas_activas_correo_idx
  on public.compras (lower(correo), expira_en)
  where estado = 'reservada';

create index if not exists compras_reservas_activas_telefono_idx
  on public.compras ((regexp_replace(telefono, '[^0-9]', '', 'g')), expira_en)
  where estado = 'reservada';

create or replace function private.bloquear_edicion_viaje_con_compras()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cambio_protegido boolean;
begin
  if tg_op = 'DELETE' then
    raise exception 'Los viajes se cancelan desde el panel para conservar el historial.'
      using errcode = '55000';
  end if;

  v_cambio_protegido :=
    new.ruta_id is distinct from old.ruta_id
    or new.autobus_id is distinct from old.autobus_id
    or new.fecha_servicio is distinct from old.fecha_servicio
    or new.salida is distinct from old.salida
    or new.llegada_estimada is distinct from old.llegada_estimada
    or new.precio is distinct from old.precio
    or new.moneda is distinct from old.moneda
    or new.nombre_conductor is distinct from old.nombre_conductor
    or new.observaciones is distinct from old.observaciones
    or new.estado = 'cancelado';

  if v_cambio_protegido and exists (
    select 1
    from public.compras as compra
    where compra.viaje_id = old.id
      and (
        compra.estado in ('pagada', 'abordada', 'revision_manual')
        or (compra.estado in ('reservada', 'pendiente_pago') and compra.expira_en > now())
      )
  ) then
    raise exception 'No se puede modificar un viaje con reservas o boletos activos.'
      using errcode = '55000';
  end if;

  return new;
end;
$$;

create or replace function private.liberar_reservas_presenciales_expiradas(
  p_viaje_id bigint default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reserva record;
  v_liberadas integer := 0;
begin
  for v_reserva in
    update public.compras as compra
       set estado = 'expirada',
           actualizado_en = now()
     where compra.estado = 'reservada'
       and compra.expira_en <= now()
       and (p_viaje_id is null or compra.viaje_id = p_viaje_id)
    returning compra.id, compra.viaje_id, compra.cantidad
  loop
    delete from public.compra_asientos
    where compra_id = v_reserva.id;

    update public.viajes as viaje
       set cupos_disponibles = least(
             autobus.capacidad,
             viaje.cupos_disponibles + v_reserva.cantidad
           ),
           actualizado_en = now()
      from public.autobuses as autobus
     where viaje.id = v_reserva.viaje_id
       and autobus.id = viaje.autobus_id
       and autobus.cooperativa_id = viaje.cooperativa_id;

    v_liberadas := v_liberadas + 1;
  end loop;

  return v_liberadas;
end;
$$;

revoke execute on function private.liberar_reservas_presenciales_expiradas(bigint)
  from public, anon, authenticated;

create or replace function public.listar_asientos_disponibles(p_viaje_id bigint)
returns table (numero_asiento smallint)
language sql
stable
security definer
set search_path = ''
as $$
  select asiento.numero::smallint
  from public.viajes as viaje
  join public.autobuses as autobus
    on autobus.id = viaje.autobus_id and autobus.cooperativa_id = viaje.cooperativa_id
  cross join lateral generate_series(1, autobus.capacidad) as asiento(numero)
  where viaje.id = p_viaje_id
    and viaje.estado = 'publicado'
    and viaje.salida > now() + interval '30 minutes'
    and private.cooperativa_documentos_vigentes(viaje.cooperativa_id)
    and not exists (
      select 1
      from public.compra_asientos as ocupado
      join public.compras as compra on compra.id = ocupado.compra_id
      where ocupado.viaje_id = viaje.id
        and ocupado.numero_asiento = asiento.numero
        and (
          compra.estado in ('pagada', 'abordada', 'revision_manual')
          or (compra.estado = 'reservada' and compra.expira_en > now())
          or (compra.estado = 'pendiente_pago' and compra.expira_en > now())
        )
    )
  order by asiento.numero
$$;

create or replace function private.crear_reserva_presencial(
  p_viaje_id bigint,
  p_nombre_completo text,
  p_correo text,
  p_telefono text,
  p_cantidad smallint,
  p_asientos smallint[]
)
returns table (
  numero_orden text,
  clave_consulta uuid,
  total numeric,
  moneda char(3),
  expira_en timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_viaje record;
  v_compra_id uuid;
  v_orden text;
  v_correo text := lower(trim(p_correo));
  v_telefono text := regexp_replace(trim(p_telefono), '[^0-9+]', '', 'g');
  v_telefono_normalizado text := regexp_replace(trim(p_telefono), '[^0-9]', '', 'g');
  v_asientos_cantidad integer;
  v_asientos_unicos integer;
  v_activas integer;
  v_total numeric(12, 2);
  v_expira_en timestamptz;
begin
  if p_viaje_id is null
     or nullif(trim(p_nombre_completo), '') is null
     or char_length(trim(p_nombre_completo)) not between 3 and 180
     or v_correo !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
     or char_length(v_telefono_normalizado) not between 8 and 15
     or p_cantidad is null or p_cantidad not between 1 and 10
     or p_asientos is null then
    raise exception 'Completa correctamente los datos de la reserva.'
      using errcode = '22023';
  end if;

  select count(*), count(distinct asiento)
    into v_asientos_cantidad, v_asientos_unicos
  from unnest(p_asientos) as seleccionado(asiento);
  if v_asientos_cantidad <> p_cantidad or v_asientos_unicos <> p_cantidad then
    raise exception 'Selecciona un asiento diferente por cada pasajero.'
      using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_correo, 0));
  perform pg_advisory_xact_lock(hashtextextended(v_telefono_normalizado, 0));
  perform pg_advisory_xact_lock(p_viaje_id);
  perform private.liberar_reservas_presenciales_expiradas(p_viaje_id);

  select count(*) into v_activas
  from public.compras as compra
  where compra.estado = 'reservada'
    and compra.expira_en > now()
    and (
      lower(compra.correo) = v_correo
      or regexp_replace(compra.telefono, '[^0-9]', '', 'g') = v_telefono_normalizado
    );
  if v_activas >= 3 then
    raise exception 'Ya existen tres reservas activas para este correo o teléfono.'
      using errcode = '54000';
  end if;

  select
    viaje.id,
    viaje.cooperativa_id,
    viaje.precio,
    viaje.moneda,
    viaje.cupos_disponibles,
    viaje.salida,
    viaje.estado,
    autobus.capacidad
    into v_viaje
  from public.viajes as viaje
  join public.autobuses as autobus
    on autobus.id = viaje.autobus_id
   and autobus.cooperativa_id = viaje.cooperativa_id
  where viaje.id = p_viaje_id
  for update of viaje;

  if v_viaje.id is null
     or v_viaje.estado <> 'publicado'
     or v_viaje.salida <= now() + interval '30 minutes'
     or not private.cooperativa_documentos_vigentes(v_viaje.cooperativa_id) then
    raise exception 'Las reservas cierran 30 minutos antes de la salida.'
      using errcode = '22023';
  end if;
  if v_viaje.cupos_disponibles < p_cantidad then
    raise exception 'No hay suficientes asientos disponibles.'
      using errcode = '22023';
  end if;
  if exists (
    select 1
    from unnest(p_asientos) as seleccionado(asiento)
    where seleccionado.asiento is null
       or seleccionado.asiento < 1
       or seleccionado.asiento > v_viaje.capacidad
  ) then
    raise exception 'Uno de los asientos seleccionados no pertenece al vehículo.'
      using errcode = '22023';
  end if;
  if exists (
    select 1
    from public.compra_asientos as ocupado
    where ocupado.viaje_id = p_viaje_id
      and ocupado.numero_asiento = any(p_asientos)
  ) then
    raise exception 'Uno de los asientos acaba de ser reservado. Elige otro.'
      using errcode = '23505';
  end if;

  v_total := round(v_viaje.precio * p_cantidad, 2);
  v_expira_en := v_viaje.salida - interval '30 minutes';
  v_orden := 'RES-' || to_char(clock_timestamp(), 'YYYYMMDD') || '-'
    || upper(substr(replace(extensions.gen_random_uuid()::text, '-', ''), 1, 10));

  update public.viajes
     set cupos_disponibles = cupos_disponibles - p_cantidad,
         actualizado_en = now()
   where id = p_viaje_id;

  insert into public.compras (
    numero_orden, viaje_id, cooperativa_id, nombre_completo, correo, telefono,
    direccion_facturacion, ciudad_facturacion, departamento_facturacion,
    codigo_postal, cantidad, precio_unitario, moneda_base, moneda_pago,
    tipo_cambio_nio_usd, total_base, total_pago, estado, proveedor_pago,
    expira_en
  )
  values (
    v_orden, p_viaje_id, v_viaje.cooperativa_id, trim(p_nombre_completo),
    v_correo, v_telefono, 'PAGO PRESENCIAL', 'PAGO PRESENCIAL', 'NI', '00000',
    p_cantidad, v_viaje.precio, v_viaje.moneda, v_viaje.moneda, 1,
    v_total, v_total, 'reservada', 'presencial', v_expira_en
  )
  returning id into v_compra_id;

  insert into public.compra_asientos (compra_id, viaje_id, numero_asiento)
  select v_compra_id, p_viaje_id, seleccionado.asiento
  from unnest(p_asientos) as seleccionado(asiento);

  return query
  select compra.numero_orden, compra.clave_consulta, compra.total_pago,
         compra.moneda_pago, compra.expira_en
  from public.compras as compra
  where compra.id = v_compra_id;
end;
$$;

create or replace function public.crear_reserva_presencial(
  p_viaje_id bigint,
  p_nombre_completo text,
  p_correo text,
  p_telefono text,
  p_cantidad smallint,
  p_asientos smallint[]
)
returns table (
  numero_orden text,
  clave_consulta uuid,
  total numeric,
  moneda char(3),
  expira_en timestamptz
)
language sql
security definer
set search_path = ''
as $$
  select * from private.crear_reserva_presencial(
    p_viaje_id, p_nombre_completo, p_correo, p_telefono, p_cantidad, p_asientos
  )
$$;

create or replace function public.obtener_reserva_presencial(
  p_numero_orden text,
  p_clave_consulta uuid
)
returns table (
  compra_id uuid,
  numero_orden text,
  estado text,
  nombre_completo text,
  correo text,
  telefono text,
  cantidad smallint,
  total numeric,
  moneda char(3),
  expira_en timestamptz,
  salida timestamptz,
  cooperativa text,
  origen text,
  destino text,
  terminal_origen text,
  terminal_destino text,
  asientos smallint[],
  puede_cancelar boolean,
  confirmado_en timestamptz,
  abordado_en timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    compra.id,
    compra.numero_orden,
    case
      when compra.estado = 'reservada' and compra.expira_en <= now() then 'expirada'
      else compra.estado
    end,
    compra.nombre_completo,
    compra.correo,
    compra.telefono,
    compra.cantidad,
    compra.total_pago,
    compra.moneda_pago,
    compra.expira_en,
    viaje.salida,
    cooperativa.nombre_comercial,
    origen.nombre,
    destino.nombre,
    terminal_origen.nombre,
    terminal_destino.nombre,
    coalesce(asientos.numeros, array[]::smallint[]),
    compra.estado = 'reservada' and compra.expira_en > now(),
    compra.confirmado_en,
    compra.abordado_en
  from public.compras as compra
  join public.viajes as viaje on viaje.id = compra.viaje_id
  join public.cooperativas as cooperativa on cooperativa.id = compra.cooperativa_id
  join public.rutas as ruta
    on ruta.id = viaje.ruta_id and ruta.cooperativa_id = viaje.cooperativa_id
  join public.terminales as terminal_origen on terminal_origen.id = ruta.terminal_origen_id
  join public.destinos as origen on origen.id = terminal_origen.destino_id
  join public.terminales as terminal_destino on terminal_destino.id = ruta.terminal_destino_id
  join public.destinos as destino on destino.id = terminal_destino.destino_id
  left join lateral (
    select array_agg(asiento.numero_asiento order by asiento.numero_asiento) as numeros
    from public.compra_asientos as asiento
    where asiento.compra_id = compra.id
  ) as asientos on true
  where compra.numero_orden = p_numero_orden
    and compra.clave_consulta = p_clave_consulta
    and compra.proveedor_pago = 'presencial'
$$;

create or replace function public.cancelar_reserva_presencial(
  p_numero_orden text,
  p_clave_consulta uuid
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_reserva record;
begin
  select compra.id, compra.viaje_id, compra.cantidad, compra.estado
    into v_reserva
  from public.compras as compra
  where compra.numero_orden = p_numero_orden
    and compra.clave_consulta = p_clave_consulta
    and compra.proveedor_pago = 'presencial'
  for update;

  if v_reserva.id is null then
    raise exception 'La reserva no existe.' using errcode = '22023';
  end if;
  if v_reserva.estado <> 'reservada' then
    raise exception 'Esta reserva ya no puede cancelarse desde el enlace.'
      using errcode = '55000';
  end if;

  update public.compras
     set estado = 'cancelada',
         cancelada_por_pasajero_en = now(),
         actualizado_en = now()
   where id = v_reserva.id;
  delete from public.compra_asientos where compra_id = v_reserva.id;
  update public.viajes as viaje
     set cupos_disponibles = least(
           autobus.capacidad,
           viaje.cupos_disponibles + v_reserva.cantidad
         ),
         actualizado_en = now()
    from public.autobuses as autobus
   where viaje.id = v_reserva.viaje_id
     and autobus.id = viaje.autobus_id
     and autobus.cooperativa_id = viaje.cooperativa_id;

  return 'cancelada';
end;
$$;

create or replace function public.listar_reservas_cooperativa(p_limite integer default 200)
returns table (
  compra_id uuid,
  numero_orden text,
  estado text,
  nombre_completo text,
  correo text,
  telefono text,
  cantidad smallint,
  asientos smallint[],
  total numeric,
  moneda char(3),
  expira_en timestamptz,
  salida timestamptz,
  origen text,
  destino text,
  confirmado_por_nombre text,
  confirmado_en timestamptz,
  abordado_por_nombre text,
  abordado_en timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cooperativa_id uuid := private.cooperativa_actual();
begin
  if v_cooperativa_id is null or p_limite is null or p_limite not between 1 and 500 then
    raise exception 'No se pudieron consultar las reservas.' using errcode = '42501';
  end if;
  perform private.liberar_reservas_presenciales_expiradas(null);

  return query
  select
    compra.id,
    compra.numero_orden,
    compra.estado,
    compra.nombre_completo,
    compra.correo,
    compra.telefono,
    compra.cantidad,
    coalesce(asientos.numeros, array[]::smallint[]),
    compra.total_pago,
    compra.moneda_pago,
    compra.expira_en,
    viaje.salida,
    origen.nombre,
    destino.nombre,
    compra.confirmado_por_nombre,
    compra.confirmado_en,
    compra.abordado_por_nombre,
    compra.abordado_en
  from public.compras as compra
  join public.viajes as viaje on viaje.id = compra.viaje_id
  join public.rutas as ruta
    on ruta.id = viaje.ruta_id and ruta.cooperativa_id = viaje.cooperativa_id
  join public.terminales as terminal_origen on terminal_origen.id = ruta.terminal_origen_id
  join public.destinos as origen on origen.id = terminal_origen.destino_id
  join public.terminales as terminal_destino on terminal_destino.id = ruta.terminal_destino_id
  join public.destinos as destino on destino.id = terminal_destino.destino_id
  left join lateral (
    select array_agg(asiento.numero_asiento order by asiento.numero_asiento) as numeros
    from public.compra_asientos as asiento
    where asiento.compra_id = compra.id
  ) as asientos on true
  where compra.cooperativa_id = v_cooperativa_id
    and compra.proveedor_pago = 'presencial'
    and viaje.salida >= now() - interval '1 day'
  order by viaje.salida, compra.creado_en
  limit p_limite;
end;
$$;

create or replace function public.gestionar_reserva_presencial(
  p_compra_id uuid,
  p_accion text
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cooperativa_id uuid := private.cooperativa_actual();
  v_usuario_id uuid := auth.uid();
  v_operador text;
  v_reserva record;
begin
  if v_cooperativa_id is null or v_usuario_id is null
     or p_accion not in ('confirmar_pago', 'cancelar', 'marcar_abordaje') then
    raise exception 'Acción de reserva no permitida.' using errcode = '42501';
  end if;

  select coalesce(nullif(trim(perfil.nombre_completo), ''), auth_user.email, v_usuario_id::text)
    into v_operador
  from auth.users as auth_user
  left join public.perfiles_cooperativa as perfil on perfil.usuario_id = auth_user.id
  where auth_user.id = v_usuario_id;

  select compra.id, compra.viaje_id, compra.cantidad, compra.estado,
         compra.expira_en, viaje.salida
    into v_reserva
  from public.compras as compra
  join public.viajes as viaje on viaje.id = compra.viaje_id
  where compra.id = p_compra_id
    and compra.cooperativa_id = v_cooperativa_id
    and compra.proveedor_pago = 'presencial'
  for update of compra;

  if v_reserva.id is null then
    raise exception 'La reserva no existe.' using errcode = '22023';
  end if;

  if p_accion = 'confirmar_pago' then
    if v_reserva.estado <> 'reservada' or v_reserva.expira_en <= now() then
      raise exception 'La reserva ya no está disponible para confirmar.' using errcode = '55000';
    end if;
    update public.compras
       set estado = 'pagada',
           pagada_en = now(),
           confirmado_por = v_usuario_id,
           confirmado_por_nombre = v_operador,
           confirmado_en = now(),
           actualizado_en = now()
     where id = v_reserva.id;
    insert into public.boletos (compra_id, numero_boleto)
    values (
      v_reserva.id,
      'BOL-' || to_char(clock_timestamp(), 'YYYYMMDD') || '-'
        || upper(substr(replace(extensions.gen_random_uuid()::text, '-', ''), 1, 10))
    )
    on conflict (compra_id) do nothing;
    return 'pagada';
  elsif p_accion = 'cancelar' then
    if v_reserva.estado not in ('reservada', 'pagada') then
      raise exception 'La reserva ya no puede cancelarse.' using errcode = '55000';
    end if;
    update public.compras
       set estado = 'cancelada',
           cancelado_por = v_usuario_id,
           cancelado_por_nombre = v_operador,
           cancelado_en = now(),
           actualizado_en = now()
     where id = v_reserva.id;
    update public.boletos set estado = 'anulado' where compra_id = v_reserva.id;
    delete from public.compra_asientos where compra_id = v_reserva.id;
    update public.viajes as viaje
       set cupos_disponibles = least(
             autobus.capacidad,
             viaje.cupos_disponibles + v_reserva.cantidad
           ),
           actualizado_en = now()
      from public.autobuses as autobus
     where viaje.id = v_reserva.viaje_id
       and autobus.id = viaje.autobus_id
       and autobus.cooperativa_id = viaje.cooperativa_id;
    return 'cancelada';
  else
    if v_reserva.estado <> 'pagada' then
      raise exception 'Confirma el pago antes de marcar el abordaje.' using errcode = '55000';
    end if;
    update public.compras
       set estado = 'abordada',
           abordado_por = v_usuario_id,
           abordado_por_nombre = v_operador,
           abordado_en = now(),
           actualizado_en = now()
     where id = v_reserva.id;
    update public.boletos
       set estado = 'usado', usado_en = now()
     where compra_id = v_reserva.id;
    return 'abordada';
  end if;
end;
$$;

revoke execute on function private.crear_reserva_presencial(bigint, text, text, text, smallint, smallint[])
  from public, anon, authenticated;
revoke execute on function public.crear_reserva_presencial(bigint, text, text, text, smallint, smallint[])
  from public, anon, authenticated;
revoke execute on function public.obtener_reserva_presencial(text, uuid)
  from public, anon, authenticated;
revoke execute on function public.cancelar_reserva_presencial(text, uuid)
  from public, anon, authenticated;
revoke execute on function public.listar_reservas_cooperativa(integer)
  from public, anon, authenticated;
revoke execute on function public.gestionar_reserva_presencial(uuid, text)
  from public, anon, authenticated;

grant execute on function public.crear_reserva_presencial(bigint, text, text, text, smallint, smallint[])
  to anon, authenticated, service_role;
grant execute on function public.obtener_reserva_presencial(text, uuid)
  to anon, authenticated, service_role;
grant execute on function public.cancelar_reserva_presencial(text, uuid)
  to anon, authenticated, service_role;
grant execute on function public.listar_reservas_cooperativa(integer)
  to authenticated, service_role;
grant execute on function public.gestionar_reserva_presencial(uuid, text)
  to authenticated, service_role;

-- Deshabilita la vía anterior aunque las funciones históricas se conservan
-- para no perder la trazabilidad de pagos ya registrados.
revoke execute on function public.crear_reserva(
  bigint, text, text, text, smallint, smallint[], char, text, text, text, text
) from service_role;
revoke execute on function public.confirmar_pago(text, numeric, char, text, text, text)
  from service_role;
revoke execute on function public.cerrar_reserva_pago(text, text)
  from service_role;

create extension if not exists pg_cron with schema pg_catalog;

do $$
declare
  v_job_id bigint;
begin
  select jobid into v_job_id
  from cron.job
  where jobname = 'vamonosya-liberar-reservas-presenciales';
  if v_job_id is not null then
    perform cron.unschedule(v_job_id);
  end if;
  perform cron.schedule(
    'vamonosya-liberar-reservas-presenciales',
    '*/5 * * * *',
    $job$select private.liberar_reservas_presenciales_expiradas(null);$job$
  );
end;
$$;
