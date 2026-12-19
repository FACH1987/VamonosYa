-- La cartelera pública muestra solamente los viajes del día solicitado. Los
-- viajes futuros generados por un horario recurrente permanecen en la base para
-- búsquedas por fecha, pero no se repiten en la lista principal.

create or replace function private.listar_viajes(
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
    and viaje.fecha_servicio = p_fecha_desde
    and viaje.salida > now()
  order by viaje.salida, cooperativa.nombre_comercial
  limit p_limite;
end;
$$;

-- En el portal de la cooperativa cada horario diario aparece una sola vez: se
-- presenta su próxima instancia, no las sesenta fechas que mantiene el sistema.
create or replace function public.listar_viajes_cooperativa(p_limite integer default 200)
returns table (
  id bigint,
  horario_id bigint,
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
    viaje.horario_id,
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
    and (
      viaje.horario_id is null
      or viaje.id = (
        select siguiente.id
        from public.viajes as siguiente
        where siguiente.horario_id = viaje.horario_id
          and siguiente.estado = 'publicado'
          and siguiente.salida > now()
        order by siguiente.salida
        limit 1
      )
    )
  order by viaje.salida
  limit p_limite;
end;
$$;
