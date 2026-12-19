-- Horarios diarios reutilizables. Cada fecha conserva su propio viaje, asientos,
-- compras y boletos; el horario solamente sirve como plantilla.

alter table public.horarios
  add column if not exists hora_llegada time,
  add column if not exists nombre_conductor text,
  add column if not exists observaciones text,
  add constraint horarios_horas_distintas
    check (hora_llegada is null or hora_llegada <> hora_salida),
  add constraint horarios_nombre_conductor_longitud
    check (nombre_conductor is null or char_length(nombre_conductor) between 2 and 150),
  add constraint horarios_observaciones_longitud
    check (observaciones is null or char_length(observaciones) <= 1000);

create or replace function private.generar_viajes_recurrentes(
  p_fecha_desde date,
  p_fecha_hasta date,
  p_cooperativa_id uuid default null
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_insertados integer;
begin
  if p_fecha_desde is null or p_fecha_hasta is null
     or p_fecha_hasta < p_fecha_desde
     or p_fecha_hasta - p_fecha_desde > 90 then
    raise exception 'El rango de generación debe contener entre 1 y 91 días.'
      using errcode = '22023';
  end if;

  insert into public.viajes (
    cooperativa_id,
    ruta_id,
    autobus_id,
    horario_id,
    fecha_servicio,
    salida,
    llegada_estimada,
    precio,
    moneda,
    cupos_disponibles,
    estado,
    publicado_en,
    nombre_conductor,
    observaciones
  )
  select
    horario.cooperativa_id,
    horario.ruta_id,
    horario.autobus_id,
    horario.id,
    fecha.fecha_servicio,
    (fecha.fecha_servicio + horario.hora_salida) at time zone 'America/Managua',
    case
      when horario.hora_llegada is null then
        ((fecha.fecha_servicio + horario.hora_salida) at time zone 'America/Managua')
          + make_interval(mins => ruta.duracion_estimada_minutos)
      when horario.hora_llegada > horario.hora_salida then
        (fecha.fecha_servicio + horario.hora_llegada) at time zone 'America/Managua'
      else
        ((fecha.fecha_servicio + horario.hora_llegada) at time zone 'America/Managua')
          + interval '1 day'
    end,
    horario.precio,
    horario.moneda,
    autobus.capacidad,
    'publicado',
    now(),
    horario.nombre_conductor,
    horario.observaciones
  from public.horarios as horario
  join public.rutas as ruta
    on ruta.id = horario.ruta_id
   and ruta.cooperativa_id = horario.cooperativa_id
  join public.autobuses as autobus
    on autobus.id = horario.autobus_id
   and autobus.cooperativa_id = horario.cooperativa_id
  join public.cooperativas as cooperativa
    on cooperativa.id = horario.cooperativa_id
  cross join lateral (
    select serie::date as fecha_servicio
    from generate_series(
      p_fecha_desde::timestamp,
      p_fecha_hasta::timestamp,
      interval '1 day'
    ) as serie
  ) as fecha
  join public.horario_dias_semana as dia
    on dia.horario_id = horario.id
   and dia.dia_semana = extract(isodow from fecha.fecha_servicio)::smallint
  where horario.activo
    and ruta.activa
    and autobus.estado = 'activo'
    and private.cooperativa_documentos_vigentes(cooperativa.id)
    and (p_cooperativa_id is null or horario.cooperativa_id = p_cooperativa_id)
    and fecha.fecha_servicio >= horario.vigente_desde
    and (horario.vigente_hasta is null or fecha.fecha_servicio <= horario.vigente_hasta)
  on conflict (horario_id, fecha_servicio) where horario_id is not null
  do nothing;

  get diagnostics v_insertados = row_count;
  return v_insertados;
end;
$$;

revoke execute on function private.generar_viajes_recurrentes(date, date, uuid)
  from public, anon, authenticated;

create or replace function public.guardar_horario_diario(
  p_horario_id bigint,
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
  v_viaje_id bigint;
  v_horario_id bigint;
  v_viaje record;
  v_hoy date := (timezone('America/Managua', now()))::date;
begin
  if v_cooperativa_id is null then
    raise exception 'No se encontró una cooperativa administrable.'
      using errcode = '42501';
  end if;

  -- Reutiliza todas las validaciones de ruta, vehículo, horas y autorización.
  v_viaje_id := public.guardar_viaje(
    p_viaje_id,
    p_terminal_origen_id,
    p_terminal_destino_id,
    p_placa,
    p_capacidad,
    p_nombre_conductor,
    p_fecha_servicio,
    p_hora_salida,
    p_hora_llegada,
    p_precio,
    p_moneda,
    p_observaciones
  );

  select viaje.cooperativa_id, viaje.ruta_id, viaje.autobus_id
    into v_viaje
  from public.viajes as viaje
  where viaje.id = v_viaje_id
    and viaje.cooperativa_id = v_cooperativa_id;

  if p_horario_id is null then
    insert into public.horarios (
      cooperativa_id, ruta_id, autobus_id, hora_salida, hora_llegada,
      vigente_desde, precio, moneda, activo, nombre_conductor, observaciones
    )
    values (
      v_cooperativa_id, v_viaje.ruta_id, v_viaje.autobus_id,
      p_hora_salida, p_hora_llegada, p_fecha_servicio,
      p_precio, p_moneda, true, trim(p_nombre_conductor),
      nullif(trim(p_observaciones), '')
    )
    returning id into v_horario_id;
  else
    update public.horarios as horario
       set ruta_id = v_viaje.ruta_id,
           autobus_id = v_viaje.autobus_id,
           hora_salida = p_hora_salida,
           hora_llegada = p_hora_llegada,
           vigente_desde = least(horario.vigente_desde, p_fecha_servicio),
           precio = p_precio,
           moneda = p_moneda,
           activo = true,
           nombre_conductor = trim(p_nombre_conductor),
           observaciones = nullif(trim(p_observaciones), ''),
           actualizado_en = now()
     where horario.id = p_horario_id
       and horario.cooperativa_id = v_cooperativa_id
    returning horario.id into v_horario_id;

    if v_horario_id is null then
      raise exception 'El horario diario no existe o no pertenece a la cooperativa.'
        using errcode = '22023';
    end if;
  end if;

  insert into public.horario_dias_semana (horario_id, dia_semana)
  select v_horario_id, dia::smallint
  from generate_series(1, 7) as dia
  on conflict (horario_id, dia_semana) do nothing;

  update public.viajes
     set horario_id = v_horario_id
   where id = v_viaje_id;

  -- Los viajes con cualquier compra quedan como fotografías históricas. Solo
  -- se actualizan instancias futuras que todavía no han recibido reservas.
  update public.viajes as viaje
     set ruta_id = v_viaje.ruta_id,
         autobus_id = v_viaje.autobus_id,
         salida = (viaje.fecha_servicio + p_hora_salida) at time zone 'America/Managua',
         llegada_estimada = case
           when p_hora_llegada > p_hora_salida then
             (viaje.fecha_servicio + p_hora_llegada) at time zone 'America/Managua'
           else
             ((viaje.fecha_servicio + p_hora_llegada) at time zone 'America/Managua')
               + interval '1 day'
         end,
         precio = p_precio,
         moneda = p_moneda,
         cupos_disponibles = p_capacidad,
         nombre_conductor = trim(p_nombre_conductor),
         observaciones = nullif(trim(p_observaciones), ''),
         actualizado_en = now()
   where viaje.horario_id = v_horario_id
     and viaje.id <> v_viaje_id
     and viaje.fecha_servicio >= v_hoy
     and viaje.estado = 'publicado'
     and not exists (
       select 1 from public.compras as compra where compra.viaje_id = viaje.id
     );

  perform private.generar_viajes_recurrentes(
    greatest(p_fecha_servicio, v_hoy),
    greatest(p_fecha_servicio, v_hoy) + 60,
    v_cooperativa_id
  );

  return v_horario_id;
end;
$$;

revoke execute on function public.guardar_horario_diario(
  bigint, bigint, bigint, bigint, text, smallint, text, date, time, time,
  numeric, char, text
) from public, anon, authenticated;
grant execute on function public.guardar_horario_diario(
  bigint, bigint, bigint, bigint, text, smallint, text, date, time, time,
  numeric, char, text
) to authenticated;

-- Incluye el horario en la respuesta para que el portal sepa si está editando
-- un viaje individual o toda la serie diaria.
drop function public.listar_viajes_cooperativa(integer);

create function public.listar_viajes_cooperativa(p_limite integer default 200)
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
  order by viaje.salida
  limit p_limite;
end;
$$;

revoke execute on function public.listar_viajes_cooperativa(integer)
  from public, anon, authenticated;
grant execute on function public.listar_viajes_cooperativa(integer) to authenticated;

-- Convierte los viajes publicados recientemente en horarios diarios. Esto
-- conserva los registros que ya crearon las cooperativas y evita pedirles que
-- los capturen otra vez al estrenar la funcionalidad.
do $$
declare
  v_hoy date := (timezone('America/Managua', now()))::date;
  v_viaje record;
  v_horario_id bigint;
begin
  for v_viaje in
    select distinct on (
      viaje.cooperativa_id,
      viaje.ruta_id,
      viaje.autobus_id,
      (timezone('America/Managua', viaje.salida))::time
    )
      viaje.id,
      viaje.cooperativa_id,
      viaje.ruta_id,
      viaje.autobus_id,
      viaje.fecha_servicio,
      (timezone('America/Managua', viaje.salida))::time as hora_salida,
      (timezone('America/Managua', viaje.llegada_estimada))::time as hora_llegada,
      viaje.precio,
      viaje.moneda,
      viaje.nombre_conductor,
      viaje.observaciones
    from public.viajes as viaje
    where viaje.horario_id is null
      and viaje.estado = 'publicado'
      and viaje.fecha_servicio >= v_hoy - 7
    order by
      viaje.cooperativa_id,
      viaje.ruta_id,
      viaje.autobus_id,
      (timezone('America/Managua', viaje.salida))::time,
      viaje.fecha_servicio desc,
      viaje.id desc
  loop
    insert into public.horarios (
      cooperativa_id, ruta_id, autobus_id, hora_salida, hora_llegada,
      vigente_desde, precio, moneda, activo, nombre_conductor, observaciones
    )
    values (
      v_viaje.cooperativa_id,
      v_viaje.ruta_id,
      v_viaje.autobus_id,
      v_viaje.hora_salida,
      v_viaje.hora_llegada,
      v_viaje.fecha_servicio,
      v_viaje.precio,
      v_viaje.moneda,
      true,
      v_viaje.nombre_conductor,
      v_viaje.observaciones
    )
    returning id into v_horario_id;

    insert into public.horario_dias_semana (horario_id, dia_semana)
    select v_horario_id, dia::smallint
    from generate_series(1, 7) as dia;

    update public.viajes
       set horario_id = v_horario_id,
           actualizado_en = now()
     where id = v_viaje.id;
  end loop;

  perform private.generar_viajes_recurrentes(v_hoy, v_hoy + 60, null);
end;
$$;

-- Mantiene siempre sesenta días futuros. La tarea corre de madrugada; el
-- ON CONFLICT impide duplicar un viaje si vuelve a ejecutarse.
create extension if not exists pg_cron with schema pg_catalog;

do $$
declare
  v_job_id bigint;
begin
  select jobid into v_job_id
  from cron.job
  where jobname = 'vamonosya-generar-viajes-diarios';

  if v_job_id is not null then
    perform cron.unschedule(v_job_id);
  end if;

  perform cron.schedule(
    'vamonosya-generar-viajes-diarios',
    '5 6 * * *',
    $job$
      select private.generar_viajes_recurrentes(
        (timezone('America/Managua', now()))::date,
        (timezone('America/Managua', now()))::date + 60,
        null
      );
    $job$
  );
end;
$$;
