alter table public.cooperativas
  add column ruc_sin_vencimiento boolean not null default true,
  add column vigencia_ruc_hasta date,
  add column vigencia_permiso_alcaldia_hasta date,
  add constraint cooperativas_vigencia_ruc_coherente
    check (
      (ruc_sin_vencimiento and vigencia_ruc_hasta is null)
      or (not ruc_sin_vencimiento and vigencia_ruc_hasta is not null)
    );

alter table public.viajes
  add column nombre_conductor text,
  add column observaciones text,
  add constraint viajes_nombre_conductor_longitud
    check (nombre_conductor is null or char_length(nombre_conductor) between 2 and 150),
  add constraint viajes_observaciones_longitud
    check (observaciones is null or char_length(observaciones) <= 1000);

create table public.compra_asientos (
  compra_id uuid not null references public.compras (id) on delete cascade,
  viaje_id bigint not null references public.viajes (id),
  numero_asiento smallint not null check (numero_asiento between 1 and 100),
  primary key (compra_id, numero_asiento),
  unique (viaje_id, numero_asiento)
);

alter table public.compra_asientos enable row level security;
revoke all on public.compra_asientos from public, anon, authenticated;

do $$
begin
  if exists (
    select compra.viaje_id
    from public.compras as compra
    join public.viajes as viaje on viaje.id = compra.viaje_id
    join public.autobuses as autobus
      on autobus.id = viaje.autobus_id
     and autobus.cooperativa_id = viaje.cooperativa_id
    where compra.estado = 'pagada'
       or (compra.estado in ('pendiente_pago', 'revision_manual')
           and compra.expira_en > now())
    group by compra.viaje_id, autobus.capacidad
    having sum(compra.cantidad) > autobus.capacidad
  ) then
    raise exception 'Hay reservas existentes que exceden la capacidad de un vehículo; revisa las compras antes de asignar asientos.';
  end if;
end;
$$;

with compras_activas as (
  select
    compra.id,
    compra.viaje_id,
    compra.cantidad,
    coalesce(
      sum(compra.cantidad) over (
        partition by compra.viaje_id
        order by compra.creado_en, compra.id
        rows between unbounded preceding and 1 preceding
      ),
      0
    )::integer as asientos_anteriores
  from public.compras as compra
  where compra.estado = 'pagada'
     or (compra.estado in ('pendiente_pago', 'revision_manual')
         and compra.expira_en > now())
)
insert into public.compra_asientos (compra_id, viaje_id, numero_asiento)
select
  compra.id,
  compra.viaje_id,
  (compra.asientos_anteriores + asiento.numero)::smallint
from compras_activas as compra
cross join lateral generate_series(1, compra.cantidad) as asiento(numero);

create or replace function private.cooperativa_documentos_vigentes(p_cooperativa_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.cooperativas as cooperativa
    where cooperativa.id = p_cooperativa_id
      and cooperativa.estado = 'activa'
      and (cooperativa.ruc_sin_vencimiento
           or cooperativa.vigencia_ruc_hasta >= (timezone('America/Managua', now()))::date)
      and cooperativa.vigencia_permiso_alcaldia_hasta
          >= (timezone('America/Managua', now()))::date
      and exists (
        select 1
        from storage.objects as documento
        where documento.bucket_id = 'cooperative-documents'
          and documento.name = cooperativa.documento_ruc_path
      )
      and exists (
        select 1
        from storage.objects as documento
        where documento.bucket_id = 'cooperative-documents'
          and documento.name = cooperativa.permiso_alcaldia_path
      )
  )
$$;

revoke execute on function private.cooperativa_documentos_vigentes(uuid)
  from public, anon, authenticated;

create or replace function private.viaje_es_publico(
  p_cooperativa_id uuid,
  p_ruta_id bigint
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.cooperativas as cooperativa
    join public.rutas as ruta
      on ruta.id = p_ruta_id
     and ruta.cooperativa_id = cooperativa.id
    where cooperativa.id = p_cooperativa_id
      and ruta.activa
      and private.cooperativa_documentos_vigentes(cooperativa.id)
  )
$$;

revoke execute on function public.registrar_cooperativa(
  smallint, text, text, text, text, text, text, text
) from public, anon, authenticated;
revoke execute on function private.registrar_cooperativa(
  smallint, text, text, text, text, text, text, text
) from public, anon, authenticated;

create or replace function public.registrar_cooperativa_verificada(
  p_departamento_id smallint,
  p_razon_social text,
  p_nombre_comercial text,
  p_ruc text,
  p_telefono text,
  p_nombre_responsable text,
  p_documento_ruc_path text,
  p_permiso_alcaldia_path text,
  p_ruc_sin_vencimiento boolean,
  p_vigencia_ruc_hasta date,
  p_vigencia_permiso_alcaldia_hasta date
)
returns table (cooperativa_id uuid, estado text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cooperativa_id uuid;
  v_estado text;
  v_hoy date := (timezone('America/Managua', now()))::date;
begin
  if p_ruc_sin_vencimiento is null
     or (p_ruc_sin_vencimiento and p_vigencia_ruc_hasta is not null)
     or (not p_ruc_sin_vencimiento and p_vigencia_ruc_hasta is null)
     or p_vigencia_permiso_alcaldia_hasta is null then
    raise exception 'Indica la vigencia del RUC y del permiso de la Alcaldía.'
      using errcode = '22023';
  end if;

  v_cooperativa_id := private.registrar_cooperativa(
    p_departamento_id,
    p_razon_social,
    p_nombre_comercial,
    p_ruc,
    p_telefono,
    p_nombre_responsable,
    p_documento_ruc_path,
    p_permiso_alcaldia_path
  );

  update public.cooperativas as cooperativa
     set ruc_sin_vencimiento = p_ruc_sin_vencimiento,
         vigencia_ruc_hasta = p_vigencia_ruc_hasta,
         vigencia_permiso_alcaldia_hasta = p_vigencia_permiso_alcaldia_hasta,
         estado = case
           when (p_ruc_sin_vencimiento or p_vigencia_ruc_hasta >= v_hoy)
             and p_vigencia_permiso_alcaldia_hasta >= v_hoy
             then 'activa'
           else 'pendiente'
         end,
         aprobado_en = case
           when (p_ruc_sin_vencimiento or p_vigencia_ruc_hasta >= v_hoy)
             and p_vigencia_permiso_alcaldia_hasta >= v_hoy
             then now()
           else null
         end,
         actualizado_en = now()
   where cooperativa.id = v_cooperativa_id
  returning cooperativa.estado into v_estado;

  return query select v_cooperativa_id, v_estado;
end;
$$;

create or replace function public.actualizar_documentos_cooperativa(
  p_documento_ruc_path text,
  p_permiso_alcaldia_path text,
  p_ruc_sin_vencimiento boolean,
  p_vigencia_ruc_hasta date,
  p_vigencia_permiso_alcaldia_hasta date
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_usuario_id uuid := auth.uid();
  v_cooperativa_id uuid;
  v_estado_actual text;
  v_estado_nuevo text;
  v_hoy date := (timezone('America/Managua', now()))::date;
  v_prefijo_path text;
begin
  if v_usuario_id is null then
    raise exception 'Debes iniciar sesión para actualizar los documentos.'
      using errcode = '42501';
  end if;
  if p_ruc_sin_vencimiento is null
     or (p_ruc_sin_vencimiento and p_vigencia_ruc_hasta is not null)
     or (not p_ruc_sin_vencimiento and p_vigencia_ruc_hasta is null)
     or p_vigencia_permiso_alcaldia_hasta is null
     or nullif(trim(p_documento_ruc_path), '') is null
     or nullif(trim(p_permiso_alcaldia_path), '') is null then
    raise exception 'Completa las vigencias y adjunta ambos documentos.'
      using errcode = '22023';
  end if;

  select perfil.cooperativa_id
    into v_cooperativa_id
  from public.perfiles_cooperativa as perfil
  where perfil.usuario_id = v_usuario_id
    and perfil.activo
    and perfil.rol = 'administrador';

  if v_cooperativa_id is null then
    raise exception 'No se encontró una cooperativa administrable para esta cuenta.'
      using errcode = '42501';
  end if;

  select cooperativa.estado
    into v_estado_actual
  from public.cooperativas as cooperativa
  where cooperativa.id = v_cooperativa_id
  for update;

  if v_estado_actual not in ('activa', 'pendiente') then
    raise exception 'El estado actual de la cooperativa no permite actualizar documentos.'
      using errcode = '42501';
  end if;

  v_prefijo_path := v_usuario_id::text || '/';
  if left(p_documento_ruc_path, char_length(v_prefijo_path)) <> v_prefijo_path
     or left(p_permiso_alcaldia_path, char_length(v_prefijo_path)) <> v_prefijo_path
     or not exists (
       select 1 from storage.objects
       where bucket_id = 'cooperative-documents'
         and name = p_documento_ruc_path
     )
     or not exists (
       select 1 from storage.objects
       where bucket_id = 'cooperative-documents'
         and name = p_permiso_alcaldia_path
     ) then
    raise exception 'Los documentos no existen o no pertenecen a la cuenta autenticada.'
      using errcode = '42501';
  end if;

  v_estado_nuevo := case
    when (p_ruc_sin_vencimiento or p_vigencia_ruc_hasta >= v_hoy)
      and p_vigencia_permiso_alcaldia_hasta >= v_hoy
      then 'activa'
    else 'pendiente'
  end;

  update public.cooperativas
     set documento_ruc_path = trim(p_documento_ruc_path),
         permiso_alcaldia_path = trim(p_permiso_alcaldia_path),
         ruc_sin_vencimiento = p_ruc_sin_vencimiento,
         vigencia_ruc_hasta = p_vigencia_ruc_hasta,
         vigencia_permiso_alcaldia_hasta = p_vigencia_permiso_alcaldia_hasta,
         estado = v_estado_nuevo,
         aprobado_en = case when v_estado_nuevo = 'activa' then now() else null end,
         actualizado_en = now()
   where id = v_cooperativa_id;

  return v_estado_nuevo;
end;
$$;

revoke execute on function public.registrar_cooperativa_verificada(
  smallint, text, text, text, text, text, text, text, boolean, date, date
) from public, anon, authenticated;
revoke execute on function public.actualizar_documentos_cooperativa(
  text, text, boolean, date, date
) from public, anon, authenticated;
grant execute on function public.registrar_cooperativa_verificada(
  smallint, text, text, text, text, text, text, text, boolean, date, date
) to authenticated;
grant execute on function public.actualizar_documentos_cooperativa(
  text, text, boolean, date, date
) to authenticated;

create or replace function private.validar_vigencia_documental_viaje()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_debe_validar boolean := false;
begin
  if new.estado = 'publicado' then
    if tg_op = 'INSERT' then
      v_debe_validar := true;
    else
      v_debe_validar :=
        new.estado is distinct from old.estado
        or new.cooperativa_id is distinct from old.cooperativa_id
        or new.ruta_id is distinct from old.ruta_id
        or new.autobus_id is distinct from old.autobus_id
        or new.fecha_servicio is distinct from old.fecha_servicio
        or new.salida is distinct from old.salida
        or new.llegada_estimada is distinct from old.llegada_estimada
        or new.precio is distinct from old.precio
        or new.moneda is distinct from old.moneda
        or new.nombre_conductor is distinct from old.nombre_conductor
        or new.observaciones is distinct from old.observaciones;
    end if;

    if v_debe_validar
       and not private.cooperativa_documentos_vigentes(new.cooperativa_id) then
      raise exception 'La cooperativa no está autorizada: revisa la vigencia de sus documentos.'
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists validar_vigencia_documental_viaje on public.viajes;
create trigger validar_vigencia_documental_viaje
before insert or update on public.viajes
for each row execute function private.validar_vigencia_documental_viaje();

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
        compra.estado in ('pagada', 'revision_manual')
        or (compra.estado = 'pendiente_pago' and compra.expira_en > now())
      )
  ) then
    raise exception 'No se puede editar ni eliminar un viaje con boletos vendidos o pagos en curso.'
      using errcode = '55000';
  end if;

  return new;
end;
$$;

drop trigger if exists bloquear_edicion_viaje_con_compras on public.viajes;
create trigger bloquear_edicion_viaje_con_compras
before update or delete on public.viajes
for each row execute function private.bloquear_edicion_viaje_con_compras();

create or replace function public.guardar_viaje(
  p_viaje_id bigint,
  p_terminal_origen_id bigint,
  p_terminal_destino_id bigint,
  p_placa text,
  p_capacidad smallint,
  p_nombre_conductor text,
  p_fecha_servicio date,
  p_hora_salida time,
  p_hora_llegada time,
  p_precio numeric,
  p_moneda char(3),
  p_observaciones text default null
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cooperativa_id uuid := private.cooperativa_actual();
  v_terminal_origen record;
  v_terminal_destino record;
  v_ruta_id bigint;
  v_autobus_id bigint;
  v_capacidad_autobus smallint;
  v_estado_autobus text;
  v_codigo_ruta text;
  v_placa text;
  v_unidad text;
  v_salida timestamptz;
  v_llegada timestamptz;
  v_duracion smallint;
  v_viaje_id bigint;
begin
  if v_cooperativa_id is null
     or not private.cooperativa_documentos_vigentes(v_cooperativa_id) then
    raise exception 'La cooperativa no está autorizada. Verifica que sus documentos estén vigentes.'
      using errcode = '42501';
  end if;
  if p_terminal_origen_id is null
     or p_terminal_destino_id is null
     or p_terminal_origen_id = p_terminal_destino_id
     or nullif(trim(p_placa), '') is null
     or char_length(trim(p_placa)) > 20
     or nullif(trim(p_nombre_conductor), '') is null
     or char_length(trim(p_nombre_conductor)) > 150
     or p_capacidad is null or p_capacidad not between 1 and 100
     or p_fecha_servicio is null
     or p_hora_salida is null or p_hora_llegada is null
     or p_hora_salida = p_hora_llegada
     or p_precio is null or p_precio <= 0
     or p_moneda is null or p_moneda not in ('NIO', 'USD')
     or (p_observaciones is not null and char_length(trim(p_observaciones)) > 1000) then
    raise exception 'Revisa los datos del viaje y del vehículo.'
      using errcode = '22023';
  end if;

  select terminal.id, terminal.destino_id, terminal.nombre, destino.nombre as destino_nombre
    into v_terminal_origen
  from public.terminales as terminal
  join public.destinos as destino on destino.id = terminal.destino_id
  where terminal.id = p_terminal_origen_id
    and terminal.activo and destino.activo;

  select terminal.id, terminal.destino_id, terminal.nombre, destino.nombre as destino_nombre
    into v_terminal_destino
  from public.terminales as terminal
  join public.destinos as destino on destino.id = terminal.destino_id
  where terminal.id = p_terminal_destino_id
    and terminal.activo and destino.activo;

  if v_terminal_origen.id is null or v_terminal_destino.id is null
     or v_terminal_origen.destino_id = v_terminal_destino.destino_id then
    raise exception 'Elige terminales activos en dos destinos diferentes.'
      using errcode = '22023';
  end if;

  v_salida := (p_fecha_servicio + p_hora_salida) at time zone 'America/Managua';
  v_llegada := (p_fecha_servicio + p_hora_llegada) at time zone 'America/Managua';
  if p_hora_llegada < p_hora_salida then
    v_llegada := v_llegada + interval '1 day';
  end if;
  if v_salida <= now() then
    raise exception 'La salida debe ser una fecha y hora futuras.'
      using errcode = '22023';
  end if;

  v_duracion := ceil(extract(epoch from (v_llegada - v_salida)) / 60)::smallint;
  v_placa := upper(regexp_replace(trim(p_placa), '\s+', ' ', 'g'));
  v_unidad := 'PLACA-' || replace(v_placa, ' ', '');

  select autobus.id, autobus.capacidad, autobus.estado
    into v_autobus_id, v_capacidad_autobus, v_estado_autobus
  from public.autobuses as autobus
  where autobus.cooperativa_id = v_cooperativa_id
    and upper(autobus.placa) = v_placa
  for update;

  if v_autobus_id is null then
    insert into public.autobuses (
      cooperativa_id, numero_unidad, placa, capacidad, tipo_servicio, estado
    )
    values (
      v_cooperativa_id, v_unidad, v_placa, p_capacidad, 'ordinario', 'activo'
    )
    returning id into v_autobus_id;
  elsif v_capacidad_autobus <> p_capacidad then
    raise exception 'La placa ya está registrada con una capacidad distinta.'
      using errcode = '22023';
  elsif v_estado_autobus <> 'activo' then
    raise exception 'El vehículo de esa placa no está activo.'
      using errcode = '22023';
  end if;

  select ruta.id into v_ruta_id
  from public.rutas as ruta
  where ruta.cooperativa_id = v_cooperativa_id
    and ruta.terminal_origen_id = p_terminal_origen_id
    and ruta.terminal_destino_id = p_terminal_destino_id
  limit 1
  for update;

  if v_ruta_id is null then
    v_codigo_ruta := 'RT-' || upper(substr(md5(
      p_terminal_origen_id::text || ':' || p_terminal_destino_id::text
    ), 1, 20));
    insert into public.rutas (
      cooperativa_id, codigo, nombre, terminal_origen_id,
      terminal_destino_id, duracion_estimada_minutos, activa
    )
    values (
      v_cooperativa_id,
      v_codigo_ruta,
      v_terminal_origen.destino_nombre || ' → ' || v_terminal_destino.destino_nombre,
      p_terminal_origen_id,
      p_terminal_destino_id,
      greatest(v_duracion, 1),
      true
    )
    on conflict (cooperativa_id, codigo) do update
      set activa = true
    returning id into v_ruta_id;
  end if;

  if p_viaje_id is not null then
    select viaje.id into v_viaje_id
    from public.viajes as viaje
    where viaje.id = p_viaje_id
      and viaje.cooperativa_id = v_cooperativa_id
      and viaje.estado <> 'cancelado'
    for update;

    if v_viaje_id is null then
      raise exception 'El viaje no existe o ya fue eliminado.'
        using errcode = '22023';
    end if;
    if exists (
      select 1
      from public.compras as compra
      where compra.viaje_id = v_viaje_id
        and (
          compra.estado in ('pagada', 'revision_manual')
          or (compra.estado = 'pendiente_pago' and compra.expira_en > now())
        )
    ) then
      raise exception 'No se puede editar un viaje con boletos vendidos o pagos en curso.'
        using errcode = '55000';
    end if;

    update public.viajes
       set ruta_id = v_ruta_id,
           autobus_id = v_autobus_id,
           horario_id = null,
           fecha_servicio = p_fecha_servicio,
           salida = v_salida,
           llegada_estimada = v_llegada,
           precio = p_precio,
           moneda = p_moneda,
           cupos_disponibles = p_capacidad,
           nombre_conductor = trim(p_nombre_conductor),
           observaciones = nullif(trim(p_observaciones), ''),
           estado = 'publicado',
           actualizado_en = now()
     where id = v_viaje_id;
  else
    insert into public.viajes (
      cooperativa_id, ruta_id, autobus_id, fecha_servicio, salida,
      llegada_estimada, precio, moneda, cupos_disponibles, estado,
      publicado_en, nombre_conductor, observaciones
    )
    values (
      v_cooperativa_id, v_ruta_id, v_autobus_id, p_fecha_servicio, v_salida,
      v_llegada, p_precio, p_moneda, p_capacidad, 'publicado',
      now(), trim(p_nombre_conductor), nullif(trim(p_observaciones), '')
    )
    returning id into v_viaje_id;
  end if;

  return v_viaje_id;
end;
$$;

create or replace function public.eliminar_viaje(p_viaje_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cooperativa_id uuid := private.cooperativa_actual();
begin
  if v_cooperativa_id is null then
    raise exception 'No se encontró una cooperativa administrable.'
      using errcode = '42501';
  end if;
  update public.viajes as viaje
     set estado = 'cancelado',
         actualizado_en = now()
   where viaje.id = p_viaje_id
     and viaje.cooperativa_id = v_cooperativa_id
     and viaje.estado = 'publicado';
  if not found then
    raise exception 'El viaje no existe o ya no está disponible.'
      using errcode = '22023';
  end if;
end;
$$;

create or replace function public.listar_viajes_cooperativa(p_limite integer default 200)
returns table (
  id bigint,
  fecha_servicio date,
  salida timestamptz,
  llegada_estimada timestamptz,
  terminal_origen_id bigint,
  terminal_destino_id bigint,
  origen text,
  destino text,
  terminal_origen text,
  terminal_destino text,
  placa text,
  capacidad smallint,
  nombre_conductor text,
  precio numeric,
  moneda char(3),
  cupos_disponibles smallint,
  observaciones text,
  estado text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_cooperativa_id uuid := private.cooperativa_actual();
begin
  if v_cooperativa_id is null
     or p_limite is null or p_limite not between 1 and 500 then
    raise exception 'No se pudo consultar la lista de viajes.'
      using errcode = '22023';
  end if;

  return query
  select
    viaje.id,
    viaje.fecha_servicio,
    viaje.salida,
    viaje.llegada_estimada,
    ruta.terminal_origen_id,
    ruta.terminal_destino_id,
    origen.nombre,
    destino.nombre,
    terminal_origen.nombre,
    terminal_destino.nombre,
    autobus.placa,
    autobus.capacidad,
    viaje.nombre_conductor,
    viaje.precio,
    viaje.moneda,
    (viaje.cupos_disponibles + coalesce((
      select sum(compra.cantidad)
      from public.compras as compra
      where compra.viaje_id = viaje.id
        and compra.estado = 'pendiente_pago'
        and compra.expira_en <= now()
    ), 0))::smallint,
    viaje.observaciones,
    viaje.estado
  from public.viajes as viaje
  join public.rutas as ruta
    on ruta.id = viaje.ruta_id and ruta.cooperativa_id = viaje.cooperativa_id
  join public.terminales as terminal_origen on terminal_origen.id = ruta.terminal_origen_id
  join public.destinos as origen on origen.id = terminal_origen.destino_id
  join public.terminales as terminal_destino on terminal_destino.id = ruta.terminal_destino_id
  join public.destinos as destino on destino.id = terminal_destino.destino_id
  join public.autobuses as autobus
    on autobus.id = viaje.autobus_id and autobus.cooperativa_id = viaje.cooperativa_id
  where viaje.cooperativa_id = v_cooperativa_id
    and viaje.estado = 'publicado'
    and viaje.salida > now()
  order by viaje.salida
  limit p_limite;
end;
$$;

revoke execute on function public.guardar_viaje(
  bigint, bigint, bigint, text, smallint, text, date, time, time, numeric, char, text
) from public, anon, authenticated;
revoke execute on function public.eliminar_viaje(bigint) from public, anon, authenticated;
revoke execute on function public.listar_viajes_cooperativa(integer)
  from public, anon, authenticated;
grant execute on function public.guardar_viaje(
  bigint, bigint, bigint, text, smallint, text, date, time, time, numeric, char, text
) to authenticated;
grant execute on function public.eliminar_viaje(bigint) to authenticated;
grant execute on function public.listar_viajes_cooperativa(integer) to authenticated;

revoke delete on public.viajes from authenticated;

drop function public.buscar_viajes(bigint, bigint, date, smallint);
drop function private.buscar_viajes(bigint, bigint, date, smallint);
drop function public.listar_viajes(date, integer);
drop function private.listar_viajes(date, integer);

create function private.buscar_viajes(
  p_origen_id bigint,
  p_destino_id bigint,
  p_fecha date,
  p_pasajeros smallint
)
returns table (
  id bigint,
  cooperativa text,
  salida timestamptz,
  llegada_estimada timestamptz,
  origen text,
  destino text,
  terminal_origen text,
  terminal_destino text,
  precio numeric,
  moneda char(3),
  cupos_disponibles smallint,
  tipo_servicio text,
  placa text,
  capacidad smallint,
  nombre_conductor text,
  observaciones text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if p_origen_id is null or p_destino_id is null or p_fecha is null
     or p_origen_id = p_destino_id
     or p_pasajeros is null or p_pasajeros not between 1 and 100 then
    raise exception 'Revisa el origen, destino, fecha y pasajeros.'
      using errcode = '22023';
  end if;

  return query
  select
    viaje.id,
    cooperativa.nombre_comercial,
    viaje.salida,
    viaje.llegada_estimada,
    origen.nombre,
    destino.nombre,
    terminal_origen.nombre,
    terminal_destino.nombre,
    viaje.precio,
    viaje.moneda,
    (viaje.cupos_disponibles + expiradas.cupos_liberados)::smallint,
    autobus.tipo_servicio,
    autobus.placa,
    autobus.capacidad,
    viaje.nombre_conductor,
    viaje.observaciones
  from public.viajes as viaje
  join public.cooperativas as cooperativa on cooperativa.id = viaje.cooperativa_id
  join public.rutas as ruta
    on ruta.id = viaje.ruta_id and ruta.cooperativa_id = viaje.cooperativa_id
  join public.terminales as terminal_origen on terminal_origen.id = ruta.terminal_origen_id
  join public.destinos as origen on origen.id = terminal_origen.destino_id
  join public.terminales as terminal_destino on terminal_destino.id = ruta.terminal_destino_id
  join public.destinos as destino on destino.id = terminal_destino.destino_id
  join public.autobuses as autobus
    on autobus.id = viaje.autobus_id and autobus.cooperativa_id = viaje.cooperativa_id
  left join lateral (
    select coalesce(sum(compra.cantidad), 0)::smallint as cupos_liberados
    from public.compras as compra
    where compra.viaje_id = viaje.id
      and compra.estado = 'pendiente_pago'
      and compra.expira_en <= now()
  ) as expiradas on true
  where viaje.estado = 'publicado'
    and private.cooperativa_documentos_vigentes(cooperativa.id)
    and ruta.activa
    and autobus.estado = 'activo'
    and origen.activo
    and destino.activo
    and terminal_origen.activo
    and terminal_destino.activo
    and origen.id = p_origen_id
    and destino.id = p_destino_id
    and viaje.fecha_servicio = p_fecha
    and viaje.salida > now()
    and viaje.cupos_disponibles + expiradas.cupos_liberados >= p_pasajeros
  order by viaje.salida, viaje.precio;
end;
$$;

create function public.buscar_viajes(
  origen_id bigint,
  destino_id bigint,
  fecha date,
  pasajeros smallint default 1
)
returns table (
  id bigint,
  cooperativa text,
  salida timestamptz,
  llegada_estimada timestamptz,
  origen text,
  destino text,
  terminal_origen text,
  terminal_destino text,
  precio numeric,
  moneda char(3),
  cupos_disponibles smallint,
  tipo_servicio text,
  placa text,
  capacidad smallint,
  nombre_conductor text,
  observaciones text
)
language sql
stable
security definer
set search_path = ''
as $$
  select * from private.buscar_viajes(origen_id, destino_id, fecha, pasajeros)
$$;

create function private.listar_viajes(
  p_fecha_desde date,
  p_limite integer
)
returns table (
  id bigint,
  cooperativa text,
  salida timestamptz,
  llegada_estimada timestamptz,
  origen text,
  destino text,
  terminal_origen text,
  terminal_destino text,
  precio numeric,
  moneda char(3),
  cupos_disponibles smallint,
  tipo_servicio text,
  placa text,
  capacidad smallint,
  nombre_conductor text,
  observaciones text
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if p_fecha_desde is null or p_limite is null or p_limite not between 1 and 200 then
    raise exception 'La fecha y el límite de viajes no son válidos.'
      using errcode = '22023';
  end if;

  return query
  select
    viaje.id,
    cooperativa.nombre_comercial,
    viaje.salida,
    viaje.llegada_estimada,
    origen.nombre,
    destino.nombre,
    terminal_origen.nombre,
    terminal_destino.nombre,
    viaje.precio,
    viaje.moneda,
    (viaje.cupos_disponibles + expiradas.cupos_liberados)::smallint,
    autobus.tipo_servicio,
    autobus.placa,
    autobus.capacidad,
    viaje.nombre_conductor,
    viaje.observaciones
  from public.viajes as viaje
  join public.cooperativas as cooperativa on cooperativa.id = viaje.cooperativa_id
  join public.rutas as ruta
    on ruta.id = viaje.ruta_id and ruta.cooperativa_id = viaje.cooperativa_id
  join public.terminales as terminal_origen on terminal_origen.id = ruta.terminal_origen_id
  join public.destinos as origen on origen.id = terminal_origen.destino_id
  join public.terminales as terminal_destino on terminal_destino.id = ruta.terminal_destino_id
  join public.destinos as destino on destino.id = terminal_destino.destino_id
  join public.autobuses as autobus
    on autobus.id = viaje.autobus_id and autobus.cooperativa_id = viaje.cooperativa_id
  left join lateral (
    select coalesce(sum(compra.cantidad), 0)::smallint as cupos_liberados
    from public.compras as compra
    where compra.viaje_id = viaje.id
      and compra.estado = 'pendiente_pago'
      and compra.expira_en <= now()
  ) as expiradas on true
  where viaje.estado = 'publicado'
    and private.cooperativa_documentos_vigentes(cooperativa.id)
    and ruta.activa
    and autobus.estado = 'activo'
    and origen.activo
    and destino.activo
    and terminal_origen.activo
    and terminal_destino.activo
    and viaje.fecha_servicio >= p_fecha_desde
    and viaje.salida > now()
  order by viaje.salida, cooperativa.nombre_comercial
  limit p_limite;
end;
$$;

create function public.listar_viajes(
  fecha_desde date default current_date,
  limite integer default 100
)
returns table (
  id bigint,
  cooperativa text,
  salida timestamptz,
  llegada_estimada timestamptz,
  origen text,
  destino text,
  terminal_origen text,
  terminal_destino text,
  precio numeric,
  moneda char(3),
  cupos_disponibles smallint,
  tipo_servicio text,
  placa text,
  capacidad smallint,
  nombre_conductor text,
  observaciones text
)
language sql
stable
security definer
set search_path = ''
as $$
  select * from private.listar_viajes(fecha_desde, limite)
$$;

revoke execute on function private.buscar_viajes(bigint, bigint, date, smallint)
  from public, anon, authenticated;
revoke execute on function private.listar_viajes(date, integer)
  from public, anon, authenticated;
revoke execute on function public.buscar_viajes(bigint, bigint, date, smallint)
  from public, anon, authenticated;
revoke execute on function public.listar_viajes(date, integer)
  from public, anon, authenticated;
grant execute on function public.buscar_viajes(bigint, bigint, date, smallint)
  to anon, authenticated, service_role;
grant execute on function public.listar_viajes(date, integer)
  to anon, authenticated, service_role;

create function public.listar_asientos_disponibles(p_viaje_id bigint)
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
    and viaje.salida > now()
    and private.cooperativa_documentos_vigentes(viaje.cooperativa_id)
    and not exists (
      select 1
      from public.compra_asientos as comprado
      join public.compras as compra on compra.id = comprado.compra_id
      where comprado.viaje_id = viaje.id
        and comprado.numero_asiento = asiento.numero
        and (
          compra.estado in ('pagada', 'revision_manual')
          or (compra.estado = 'pendiente_pago' and compra.expira_en > now())
        )
    )
  order by asiento.numero
$$;

revoke execute on function public.listar_asientos_disponibles(bigint)
  from public, anon, authenticated;
grant execute on function public.listar_asientos_disponibles(bigint)
  to anon, authenticated, service_role;

create or replace function private.liberar_reservas_expiradas(p_viaje_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cantidad integer;
begin
  with expiradas as (
    update public.compras
       set estado = 'expirada',
           actualizado_en = now()
     where viaje_id = p_viaje_id
       and estado = 'pendiente_pago'
       and expira_en <= now()
    returning id, cantidad
  ),
  asientos_liberados as (
    delete from public.compra_asientos as asiento
    using expiradas
    where asiento.compra_id = expiradas.id
    returning asiento.compra_id
  )
  select coalesce(sum(expiradas.cantidad), 0)::integer
    into v_cantidad
  from expiradas
  cross join (select count(*) from asientos_liberados) as conteo;

  if v_cantidad > 0 then
    update public.viajes
       set cupos_disponibles = least(100, cupos_disponibles + v_cantidad),
           actualizado_en = now()
     where id = p_viaje_id;
  end if;
end;
$$;

drop function public.crear_reserva(
  bigint, text, text, text, smallint, char, text, text, text, text
);
drop function private.crear_reserva(
  bigint, text, text, text, smallint, char, text, text, text, text
);

create function private.crear_reserva(
  p_viaje_id bigint,
  p_nombre_completo text,
  p_correo text,
  p_telefono text,
  p_cantidad smallint,
  p_asientos smallint[],
  p_moneda_pago char(3),
  p_direccion text,
  p_ciudad text,
  p_departamento text,
  p_codigo_postal text
)
returns table (
  compra_id uuid,
  numero_orden text,
  clave_consulta uuid,
  total_pago numeric,
  moneda_pago char(3),
  expira_en timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_viaje record;
  v_config record;
  v_total_base numeric(12, 2);
  v_total_pago numeric(12, 2);
  v_orden text;
  v_compra_id uuid;
  v_asientos_cantidad integer;
  v_asientos_unicos integer;
begin
  if p_viaje_id is null
     or nullif(trim(p_nombre_completo), '') is null
     or lower(trim(p_correo)) !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
     or nullif(trim(p_telefono), '') is null
     or p_cantidad is null or p_cantidad not between 1 and 10
     or p_asientos is null
     or p_moneda_pago is null or p_moneda_pago not in ('NIO', 'USD')
     or nullif(trim(p_direccion), '') is null
     or nullif(trim(p_ciudad), '') is null
     or nullif(trim(p_departamento), '') is null
     or nullif(trim(p_codigo_postal), '') is null then
    raise exception 'Completa correctamente los datos del pasajero y la facturación.'
      using errcode = '22023';
  end if;

  select count(*), count(distinct asiento)
    into v_asientos_cantidad, v_asientos_unicos
  from unnest(p_asientos) as seleccionado(asiento);
  if v_asientos_cantidad <> p_cantidad or v_asientos_unicos <> p_cantidad then
    raise exception 'Selecciona un asiento diferente por cada pasajero.'
      using errcode = '22023';
  end if;

  select * into v_config
  from public.configuracion_pagos
  where id = true;
  if not coalesce(v_config.pagos_habilitados, false) then
    raise exception 'Los pagos en línea todavía no están habilitados.'
      using errcode = '55000';
  end if;

  perform pg_advisory_xact_lock(p_viaje_id);
  perform private.liberar_reservas_expiradas(p_viaje_id);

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
     or v_viaje.salida <= now()
     or not private.cooperativa_documentos_vigentes(v_viaje.cooperativa_id) then
    raise exception 'El viaje ya no está disponible para compra.'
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
    raise exception 'Uno de los asientos acaba de ser reservado. Elige otros asientos.'
      using errcode = '23505';
  end if;

  v_total_base := round(v_viaje.precio * p_cantidad, 2);
  v_total_pago := case
    when v_viaje.moneda = p_moneda_pago then v_total_base
    when v_viaje.moneda = 'NIO' and p_moneda_pago = 'USD'
      then round(v_total_base / v_config.tipo_cambio_nio_usd, 2)
    else round(v_total_base * v_config.tipo_cambio_nio_usd, 2)
  end;
  v_orden := 'VY-' || to_char(clock_timestamp(), 'YYYYMMDD') || '-'
    || upper(substr(replace(extensions.gen_random_uuid()::text, '-', ''), 1, 10));

  update public.viajes
     set cupos_disponibles = cupos_disponibles - p_cantidad,
         actualizado_en = now()
   where id = p_viaje_id;

  insert into public.compras (
    numero_orden,
    viaje_id,
    cooperativa_id,
    nombre_completo,
    correo,
    telefono,
    direccion_facturacion,
    ciudad_facturacion,
    departamento_facturacion,
    codigo_postal,
    cantidad,
    precio_unitario,
    moneda_base,
    moneda_pago,
    tipo_cambio_nio_usd,
    total_base,
    total_pago
  )
  values (
    v_orden,
    p_viaje_id,
    v_viaje.cooperativa_id,
    trim(p_nombre_completo),
    lower(trim(p_correo)),
    trim(p_telefono),
    trim(p_direccion),
    trim(p_ciudad),
    upper(trim(p_departamento)),
    trim(p_codigo_postal),
    p_cantidad,
    v_viaje.precio,
    v_viaje.moneda,
    p_moneda_pago,
    v_config.tipo_cambio_nio_usd,
    v_total_base,
    v_total_pago
  )
  returning id into v_compra_id;

  insert into public.compra_asientos (compra_id, viaje_id, numero_asiento)
  select v_compra_id, p_viaje_id, seleccionado.asiento
  from unnest(p_asientos) as seleccionado(asiento);

  return query
  select compra.id, compra.numero_orden, compra.clave_consulta,
         compra.total_pago, compra.moneda_pago, compra.expira_en
  from public.compras as compra
  where compra.id = v_compra_id;
end;
$$;

create function public.crear_reserva(
  p_viaje_id bigint,
  p_nombre_completo text,
  p_correo text,
  p_telefono text,
  p_cantidad smallint,
  p_asientos smallint[],
  p_moneda_pago char(3),
  p_direccion text,
  p_ciudad text,
  p_departamento text,
  p_codigo_postal text
)
returns table (
  compra_id uuid,
  numero_orden text,
  clave_consulta uuid,
  total_pago numeric,
  moneda_pago char(3),
  expira_en timestamptz
)
language sql
security definer
set search_path = ''
as $$
  select * from private.crear_reserva(
    p_viaje_id, p_nombre_completo, p_correo, p_telefono, p_cantidad, p_asientos,
    p_moneda_pago, p_direccion, p_ciudad, p_departamento, p_codigo_postal
  )
$$;

create or replace function private.cerrar_reserva(
  p_numero_orden text,
  p_estado text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_compra record;
begin
  if p_estado not in ('rechazada', 'cancelada') then
    raise exception 'Estado de cierre no permitido.' using errcode = '22023';
  end if;

  select id, viaje_id, cantidad, estado
    into v_compra
  from public.compras
  where numero_orden = p_numero_orden
  for update;
  if v_compra.id is null then
    raise exception 'La reserva no existe.' using errcode = '22023';
  end if;

  if v_compra.estado = 'pendiente_pago' then
    update public.compras
       set estado = p_estado,
           actualizado_en = now()
     where id = v_compra.id;
    delete from public.compra_asientos where compra_id = v_compra.id;
    update public.viajes
       set cupos_disponibles = least(100, cupos_disponibles + v_compra.cantidad),
           actualizado_en = now()
     where id = v_compra.viaje_id;
  end if;
end;
$$;

create or replace function public.cerrar_reserva_pago(
  p_numero_orden text,
  p_estado text default 'cancelada'
)
returns void
language sql
security definer
set search_path = ''
as $$
  select private.cerrar_reserva(p_numero_orden, p_estado)
$$;

create function public.obtener_asientos_boleto(
  p_numero_orden text,
  p_clave_consulta uuid
)
returns table (asientos smallint[])
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    array_agg(asiento.numero_asiento order by asiento.numero_asiento),
    array[]::smallint[]
  )
  from public.compras as compra
  join public.boletos as boleto on boleto.compra_id = compra.id
  left join public.compra_asientos as asiento on asiento.compra_id = compra.id
  where compra.numero_orden = p_numero_orden
    and compra.clave_consulta = p_clave_consulta
    and compra.estado = 'pagada'
  group by compra.id
$$;

create function public.verificar_asientos_boleto(p_token uuid)
returns table (asientos smallint[])
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    array_agg(asiento.numero_asiento order by asiento.numero_asiento),
    array[]::smallint[]
  )
  from public.boletos as boleto
  join public.compras as compra on compra.id = boleto.compra_id
  left join public.compra_asientos as asiento on asiento.compra_id = compra.id
  where boleto.token_verificacion = p_token
    and compra.estado = 'pagada'
  group by compra.id
$$;

revoke execute on function private.liberar_reservas_expiradas(bigint)
  from public, anon, authenticated;
revoke execute on function private.crear_reserva(
  bigint, text, text, text, smallint, smallint[], char, text, text, text, text
) from public, anon, authenticated;
revoke execute on function private.cerrar_reserva(text, text)
  from public, anon, authenticated;
revoke execute on function public.crear_reserva(
  bigint, text, text, text, smallint, smallint[], char, text, text, text, text
) from public, anon, authenticated;
revoke execute on function public.cerrar_reserva_pago(text, text)
  from public, anon, authenticated;
revoke execute on function public.obtener_asientos_boleto(text, uuid)
  from public, anon, authenticated;
revoke execute on function public.verificar_asientos_boleto(uuid)
  from public, anon, authenticated;

grant execute on function private.liberar_reservas_expiradas(bigint) to service_role;
grant execute on function private.crear_reserva(
  bigint, text, text, text, smallint, smallint[], char, text, text, text, text
) to service_role;
grant execute on function private.cerrar_reserva(text, text) to service_role;
grant execute on function public.crear_reserva(
  bigint, text, text, text, smallint, smallint[], char, text, text, text, text
) to service_role;
grant execute on function public.cerrar_reserva_pago(text, text) to service_role;
grant execute on function public.obtener_asientos_boleto(text, uuid)
  to anon, authenticated, service_role;
grant execute on function public.verificar_asientos_boleto(uuid)
  to anon, authenticated, service_role;
