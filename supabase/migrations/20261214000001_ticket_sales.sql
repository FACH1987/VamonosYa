-- Compras, reservas temporales y boletos verificables.
-- Los datos personales no se exponen mediante tablas: solo se consultan por
-- funciones con una clave aleatoria o desde Edge Functions con service_role.

create table if not exists public.configuracion_pagos (
  id boolean primary key default true check (id),
  pagos_habilitados boolean not null default false,
  tipo_cambio_nio_usd numeric(12, 6) not null check (tipo_cambio_nio_usd > 0),
  actualizado_en timestamptz not null default now()
);

insert into public.configuracion_pagos (id, pagos_habilitados, tipo_cambio_nio_usd)
values (true, false, 36.624300)
on conflict (id) do nothing;

create table if not exists public.compras (
  id uuid primary key default extensions.gen_random_uuid(),
  numero_orden text not null unique,
  clave_consulta uuid not null default extensions.gen_random_uuid(),
  viaje_id bigint not null references public.viajes (id),
  cooperativa_id uuid not null references public.cooperativas (id),
  nombre_completo text not null check (char_length(nombre_completo) between 3 and 180),
  correo text not null check (char_length(correo) between 3 and 254),
  telefono text not null check (char_length(telefono) between 7 and 30),
  direccion_facturacion text not null check (char_length(direccion_facturacion) between 3 and 250),
  ciudad_facturacion text not null check (char_length(ciudad_facturacion) between 2 and 100),
  departamento_facturacion text not null check (char_length(departamento_facturacion) between 2 and 20),
  codigo_postal text not null check (char_length(codigo_postal) between 3 and 20),
  cantidad smallint not null check (cantidad between 1 and 10),
  precio_unitario numeric(12, 2) not null check (precio_unitario >= 0),
  moneda_base char(3) not null check (moneda_base in ('NIO', 'USD')),
  moneda_pago char(3) not null check (moneda_pago in ('NIO', 'USD')),
  tipo_cambio_nio_usd numeric(12, 6) not null check (tipo_cambio_nio_usd > 0),
  total_base numeric(12, 2) not null check (total_base >= 0),
  total_pago numeric(12, 2) not null check (total_pago >= 0),
  estado text not null default 'pendiente_pago'
    check (estado in ('pendiente_pago', 'pagada', 'rechazada', 'expirada', 'cancelada', 'revision_manual', 'reembolsada')),
  proveedor_pago text not null default 'tilopay',
  referencia_pago text,
  autorizacion_pago text,
  ambiente_pago text,
  expira_en timestamptz not null default (now() + interval '15 minutes'),
  pagada_en timestamptz,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  unique (numero_orden, clave_consulta)
);

create index if not exists compras_viaje_estado_expira_idx
  on public.compras (viaje_id, estado, expira_en);
create index if not exists compras_correo_creado_idx
  on public.compras (lower(correo), creado_en desc);

create table if not exists public.boletos (
  id uuid primary key default extensions.gen_random_uuid(),
  compra_id uuid not null unique references public.compras (id),
  numero_boleto text not null unique,
  token_verificacion uuid not null unique default extensions.gen_random_uuid(),
  estado text not null default 'valido'
    check (estado in ('valido', 'usado', 'anulado')),
  correo_estado text not null default 'pendiente'
    check (correo_estado in ('pendiente', 'enviado', 'error')),
  correo_referencia text,
  correo_enviado_en timestamptz,
  emitido_en timestamptz not null default now(),
  usado_en timestamptz
);

alter table public.configuracion_pagos enable row level security;
alter table public.compras enable row level security;
alter table public.boletos enable row level security;

-- No se crean políticas directas para estas tablas. El acceso se realiza por
-- las funciones limitadas de esta migración y por Edge Functions privadas.
revoke all on public.configuracion_pagos, public.compras, public.boletos
  from public, anon, authenticated;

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
    returning cantidad
  )
  select coalesce(sum(cantidad), 0)::integer
    into v_cantidad
  from expiradas;

  if v_cantidad > 0 then
    update public.viajes
       set cupos_disponibles = least(100, cupos_disponibles + v_cantidad),
           actualizado_en = now()
     where id = p_viaje_id;
  end if;
end;
$$;

create or replace function private.crear_reserva(
  p_viaje_id bigint,
  p_nombre_completo text,
  p_correo text,
  p_telefono text,
  p_cantidad smallint,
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
begin
  if p_viaje_id is null
     or nullif(trim(p_nombre_completo), '') is null
     or lower(trim(p_correo)) !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
     or nullif(trim(p_telefono), '') is null
     or p_cantidad is null or p_cantidad not between 1 and 10
     or p_moneda_pago not in ('NIO', 'USD')
     or nullif(trim(p_direccion), '') is null
     or nullif(trim(p_ciudad), '') is null
     or nullif(trim(p_departamento), '') is null
     or nullif(trim(p_codigo_postal), '') is null then
    raise exception 'Completa correctamente los datos del pasajero y facturación.'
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

  select viaje.id,
         viaje.cooperativa_id,
         viaje.precio,
         viaje.moneda,
         viaje.cupos_disponibles,
         viaje.salida,
         viaje.estado,
         cooperativa.estado as estado_cooperativa
    into v_viaje
  from public.viajes as viaje
  join public.cooperativas as cooperativa
    on cooperativa.id = viaje.cooperativa_id
  where viaje.id = p_viaje_id
  for update of viaje;

  if v_viaje.id is null
     or v_viaje.estado <> 'publicado'
     or v_viaje.estado_cooperativa <> 'activa'
     or v_viaje.salida <= now() then
    raise exception 'El viaje ya no está disponible para compra.'
      using errcode = '22023';
  end if;

  if v_viaje.cupos_disponibles < p_cantidad then
    raise exception 'No hay suficientes cupos disponibles.'
      using errcode = '22023';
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

  return query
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
  ) values (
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
  returning id, compras.numero_orden, compras.clave_consulta,
            compras.total_pago, compras.moneda_pago, compras.expira_en;
end;
$$;

create or replace function public.crear_reserva(
  p_viaje_id bigint,
  p_nombre_completo text,
  p_correo text,
  p_telefono text,
  p_cantidad smallint,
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
    p_viaje_id, p_nombre_completo, p_correo, p_telefono, p_cantidad, p_moneda_pago,
    p_direccion, p_ciudad, p_departamento, p_codigo_postal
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

  if v_compra.estado = 'pendiente_pago' then
    update public.compras
       set estado = p_estado,
           actualizado_en = now()
     where id = v_compra.id;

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

create or replace function private.confirmar_pago(
  p_numero_orden text,
  p_monto numeric,
  p_moneda char(3),
  p_referencia text,
  p_autorizacion text,
  p_ambiente text
)
returns table (
  estado text,
  numero_orden text,
  clave_consulta uuid,
  numero_boleto text,
  token_verificacion uuid,
  correo text,
  nombre_completo text,
  cantidad smallint,
  total_pago numeric,
  moneda_pago char(3),
  cooperativa text,
  origen text,
  destino text,
  terminal_origen text,
  terminal_destino text,
  salida timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_compra record;
  v_boleto record;
begin
  select * into v_compra
  from public.compras
  where compras.numero_orden = p_numero_orden
  for update;

  if v_compra.id is null then
    raise exception 'La orden no existe.' using errcode = '22023';
  end if;

  if p_moneda <> v_compra.moneda_pago
     or abs(p_monto - v_compra.total_pago) > 0.009 then
    update public.compras
       set estado = 'revision_manual', actualizado_en = now()
     where id = v_compra.id and estado <> 'pagada';
    raise exception 'El monto o la moneda no coincide con la orden.'
      using errcode = '22023';
  end if;

  if v_compra.estado in ('expirada', 'cancelada', 'rechazada') then
    update public.compras
       set estado = 'revision_manual',
           referencia_pago = left(p_referencia, 200),
           autorizacion_pago = left(p_autorizacion, 100),
           ambiente_pago = left(p_ambiente, 30),
           actualizado_en = now()
     where id = v_compra.id;
  elsif v_compra.estado = 'pendiente_pago' then
    update public.compras
       set estado = 'pagada',
           referencia_pago = left(p_referencia, 200),
           autorizacion_pago = left(p_autorizacion, 100),
           ambiente_pago = left(p_ambiente, 30),
           pagada_en = now(),
           actualizado_en = now()
     where id = v_compra.id;

    insert into public.boletos (compra_id, numero_boleto)
    values (
      v_compra.id,
      'BOL-' || to_char(clock_timestamp(), 'YYYYMMDD') || '-'
        || upper(substr(replace(extensions.gen_random_uuid()::text, '-', ''), 1, 10))
    )
    on conflict (compra_id) do nothing;
  end if;

  select boleto.numero_boleto, boleto.token_verificacion
    into v_boleto
  from public.boletos as boleto
  where boleto.compra_id = v_compra.id;

  return query
  select
    compra.estado,
    compra.numero_orden,
    compra.clave_consulta,
    v_boleto.numero_boleto,
    v_boleto.token_verificacion,
    compra.correo,
    compra.nombre_completo,
    compra.cantidad,
    compra.total_pago,
    compra.moneda_pago,
    cooperativa.nombre_comercial,
    origen.nombre,
    destino.nombre,
    terminal_origen.nombre,
    terminal_destino.nombre,
    viaje.salida
  from public.compras as compra
  join public.viajes as viaje on viaje.id = compra.viaje_id
  join public.cooperativas as cooperativa on cooperativa.id = compra.cooperativa_id
  join public.rutas as ruta on ruta.id = viaje.ruta_id and ruta.cooperativa_id = viaje.cooperativa_id
  join public.terminales as terminal_origen on terminal_origen.id = ruta.terminal_origen_id
  join public.destinos as origen on origen.id = terminal_origen.destino_id
  join public.terminales as terminal_destino on terminal_destino.id = ruta.terminal_destino_id
  join public.destinos as destino on destino.id = terminal_destino.destino_id
  where compra.id = v_compra.id;
end;
$$;

create or replace function public.confirmar_pago(
  p_numero_orden text,
  p_monto numeric,
  p_moneda char(3),
  p_referencia text,
  p_autorizacion text,
  p_ambiente text
)
returns table (
  estado text,
  numero_orden text,
  clave_consulta uuid,
  numero_boleto text,
  token_verificacion uuid,
  correo text,
  nombre_completo text,
  cantidad smallint,
  total_pago numeric,
  moneda_pago char(3),
  cooperativa text,
  origen text,
  destino text,
  terminal_origen text,
  terminal_destino text,
  salida timestamptz
)
language sql
security definer
set search_path = ''
as $$
  select * from private.confirmar_pago(
    p_numero_orden, p_monto, p_moneda, p_referencia, p_autorizacion, p_ambiente
  )
$$;

create or replace function public.obtener_configuracion_pago()
returns table (
  pagos_habilitados boolean,
  tipo_cambio_nio_usd numeric
)
language sql
stable
security definer
set search_path = ''
as $$
  select configuracion.pagos_habilitados, configuracion.tipo_cambio_nio_usd
  from public.configuracion_pagos as configuracion
  where configuracion.id = true
$$;

create or replace function public.obtener_boleto(
  p_numero_orden text,
  p_clave_consulta uuid
)
returns table (
  numero_boleto text,
  token_verificacion uuid,
  estado text,
  nombre_completo text,
  cantidad smallint,
  total_pago numeric,
  moneda_pago char(3),
  cooperativa text,
  origen text,
  destino text,
  terminal_origen text,
  terminal_destino text,
  salida timestamptz,
  emitido_en timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    boleto.numero_boleto,
    boleto.token_verificacion,
    boleto.estado,
    compra.nombre_completo,
    compra.cantidad,
    compra.total_pago,
    compra.moneda_pago,
    cooperativa.nombre_comercial,
    origen.nombre,
    destino.nombre,
    terminal_origen.nombre,
    terminal_destino.nombre,
    viaje.salida,
    boleto.emitido_en
  from public.compras as compra
  join public.boletos as boleto on boleto.compra_id = compra.id
  join public.viajes as viaje on viaje.id = compra.viaje_id
  join public.cooperativas as cooperativa on cooperativa.id = compra.cooperativa_id
  join public.rutas as ruta on ruta.id = viaje.ruta_id and ruta.cooperativa_id = viaje.cooperativa_id
  join public.terminales as terminal_origen on terminal_origen.id = ruta.terminal_origen_id
  join public.destinos as origen on origen.id = terminal_origen.destino_id
  join public.terminales as terminal_destino on terminal_destino.id = ruta.terminal_destino_id
  join public.destinos as destino on destino.id = terminal_destino.destino_id
  where compra.numero_orden = p_numero_orden
    and compra.clave_consulta = p_clave_consulta
    and compra.estado = 'pagada'
$$;

create or replace function public.verificar_boleto(p_token uuid)
returns table (
  numero_boleto text,
  estado text,
  nombre_completo text,
  cantidad smallint,
  cooperativa text,
  origen text,
  destino text,
  terminal_origen text,
  terminal_destino text,
  salida timestamptz,
  emitido_en timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    boleto.numero_boleto,
    boleto.estado,
    compra.nombre_completo,
    compra.cantidad,
    cooperativa.nombre_comercial,
    origen.nombre,
    destino.nombre,
    terminal_origen.nombre,
    terminal_destino.nombre,
    viaje.salida,
    boleto.emitido_en
  from public.boletos as boleto
  join public.compras as compra on compra.id = boleto.compra_id
  join public.viajes as viaje on viaje.id = compra.viaje_id
  join public.cooperativas as cooperativa on cooperativa.id = compra.cooperativa_id
  join public.rutas as ruta on ruta.id = viaje.ruta_id and ruta.cooperativa_id = viaje.cooperativa_id
  join public.terminales as terminal_origen on terminal_origen.id = ruta.terminal_origen_id
  join public.destinos as origen on origen.id = terminal_origen.destino_id
  join public.terminales as terminal_destino on terminal_destino.id = ruta.terminal_destino_id
  join public.destinos as destino on destino.id = terminal_destino.destino_id
  where boleto.token_verificacion = p_token
    and compra.estado = 'pagada'
$$;

create or replace function public.marcar_correo_boleto(
  p_numero_orden text,
  p_estado text,
  p_referencia text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_estado not in ('enviado', 'error') then
    raise exception 'Estado de correo no permitido.' using errcode = '22023';
  end if;

  update public.boletos as boleto
     set correo_estado = p_estado,
         correo_referencia = left(p_referencia, 200),
         correo_enviado_en = case when p_estado = 'enviado' then now() else boleto.correo_enviado_en end
    from public.compras as compra
   where compra.id = boleto.compra_id
     and compra.numero_orden = p_numero_orden;
end;
$$;

revoke execute on function private.liberar_reservas_expiradas(bigint) from public, anon, authenticated;
revoke execute on function private.crear_reserva(bigint, text, text, text, smallint, char, text, text, text, text) from public, anon, authenticated;
revoke execute on function private.cerrar_reserva(text, text) from public, anon, authenticated;
revoke execute on function private.confirmar_pago(text, numeric, char, text, text, text) from public, anon, authenticated;

revoke execute on function public.crear_reserva(bigint, text, text, text, smallint, char, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.cerrar_reserva_pago(text, text) from public, anon, authenticated;
revoke execute on function public.confirmar_pago(text, numeric, char, text, text, text) from public, anon, authenticated;
revoke execute on function public.marcar_correo_boleto(text, text, text) from public, anon, authenticated;
revoke execute on function public.obtener_configuracion_pago() from public, anon, authenticated;
revoke execute on function public.obtener_boleto(text, uuid) from public, anon, authenticated;
revoke execute on function public.verificar_boleto(uuid) from public, anon, authenticated;

grant execute on function private.liberar_reservas_expiradas(bigint) to service_role;
grant execute on function private.crear_reserva(bigint, text, text, text, smallint, char, text, text, text, text) to service_role;
grant execute on function private.cerrar_reserva(text, text) to service_role;
grant execute on function private.confirmar_pago(text, numeric, char, text, text, text) to service_role;
grant execute on function public.crear_reserva(bigint, text, text, text, smallint, char, text, text, text, text) to service_role;
grant execute on function public.cerrar_reserva_pago(text, text) to service_role;
grant execute on function public.confirmar_pago(text, numeric, char, text, text, text) to service_role;
grant execute on function public.marcar_correo_boleto(text, text, text) to service_role;

grant execute on function public.obtener_configuracion_pago() to anon, authenticated, service_role;
grant execute on function public.obtener_boleto(text, uuid) to anon, authenticated, service_role;
grant execute on function public.verificar_boleto(uuid) to anon, authenticated, service_role;
