-- Datos exclusivamente demostrativos para desarrollo local.
-- Supabase ejecuta este archivo después de las migraciones con `db reset`.

do $$
declare
  v_cooperativa uuid := '00000000-0000-4000-8000-000000000001';
  v_terminal_managua bigint;
  v_terminal_leon bigint;
  v_terminal_granada bigint;
  v_terminal_sjds bigint;
  v_bus_leon bigint;
  v_bus_granada bigint;
  v_bus_sjds bigint;
  v_ruta_leon bigint;
  v_ruta_granada bigint;
  v_ruta_sjds bigint;
  v_horario_leon bigint;
  v_horario_granada bigint;
  v_horario_sjds bigint;
  v_hoy date := (now() at time zone 'America/Managua')::date;
begin
  insert into public.cooperativas (
    id,
    codigo,
    razon_social,
    nombre_comercial,
    telefono,
    correo,
    direccion,
    estado,
    aprobado_en
  ) values (
    v_cooperativa,
    'DEMO-001',
    'Cooperativa Demostrativa de Transporte R.L.',
    'Transporte Demo',
    '+505 2222-0000',
    'demo@vamonosya.local',
    'Managua, Nicaragua',
    'activa',
    now()
  );

  select terminal.id into v_terminal_managua
  from public.terminales as terminal
  join public.destinos as destino on destino.id = terminal.destino_id
  where destino.nombre = 'Managua'
  order by terminal.id
  limit 1;

  select terminal.id into v_terminal_leon
  from public.terminales as terminal
  join public.destinos as destino on destino.id = terminal.destino_id
  where destino.nombre = 'León'
  order by terminal.id
  limit 1;

  select terminal.id into v_terminal_granada
  from public.terminales as terminal
  join public.destinos as destino on destino.id = terminal.destino_id
  where destino.nombre = 'Granada'
  order by terminal.id
  limit 1;

  select terminal.id into v_terminal_sjds
  from public.terminales as terminal
  join public.destinos as destino on destino.id = terminal.destino_id
  where destino.nombre = 'San Juan del Sur'
  order by terminal.id
  limit 1;

  insert into public.autobuses (
    cooperativa_id, numero_unidad, placa, marca, modelo, anio,
    capacidad, tipo_servicio
  ) values (
    v_cooperativa, 'DEMO-01', 'DEMO-001', 'Yutong', 'ZK6107', 2022,
    50, 'expreso'
  ) returning id into v_bus_leon;

  insert into public.autobuses (
    cooperativa_id, numero_unidad, placa, marca, modelo, anio,
    capacidad, tipo_servicio
  ) values (
    v_cooperativa, 'DEMO-02', 'DEMO-002', 'King Long', 'XMQ', 2021,
    45, 'interlocal'
  ) returning id into v_bus_granada;

  insert into public.autobuses (
    cooperativa_id, numero_unidad, placa, marca, modelo, anio,
    capacidad, tipo_servicio
  ) values (
    v_cooperativa, 'DEMO-03', 'DEMO-003', 'Yutong', 'ZK6107', 2023,
    50, 'expreso'
  ) returning id into v_bus_sjds;

  insert into public.rutas (
    cooperativa_id, codigo, nombre, terminal_origen_id,
    terminal_destino_id, duracion_estimada_minutos, distancia_km
  ) values (
    v_cooperativa, 'DEMO-MGA-LEO', 'Managua - León', v_terminal_managua,
    v_terminal_leon, 105, 93
  ) returning id into v_ruta_leon;

  insert into public.rutas (
    cooperativa_id, codigo, nombre, terminal_origen_id,
    terminal_destino_id, duracion_estimada_minutos, distancia_km
  ) values (
    v_cooperativa, 'DEMO-MGA-GRA', 'Managua - Granada', v_terminal_managua,
    v_terminal_granada, 75, 46
  ) returning id into v_ruta_granada;

  insert into public.rutas (
    cooperativa_id, codigo, nombre, terminal_origen_id,
    terminal_destino_id, duracion_estimada_minutos, distancia_km
  ) values (
    v_cooperativa, 'DEMO-MGA-SJDS', 'Managua - San Juan del Sur', v_terminal_managua,
    v_terminal_sjds, 150, 140
  ) returning id into v_ruta_sjds;

  insert into public.ruta_paradas
    (ruta_id, terminal_id, orden, minutos_desde_origen)
  values
    (v_ruta_leon, v_terminal_managua, 1, 0),
    (v_ruta_leon, v_terminal_leon, 2, 105),
    (v_ruta_granada, v_terminal_managua, 1, 0),
    (v_ruta_granada, v_terminal_granada, 2, 75),
    (v_ruta_sjds, v_terminal_managua, 1, 0),
    (v_ruta_sjds, v_terminal_sjds, 2, 150);

  insert into public.horarios (
    cooperativa_id, ruta_id, autobus_id, hora_salida,
    vigente_desde, precio, moneda
  ) values (
    v_cooperativa, v_ruta_leon, v_bus_leon, '06:30', v_hoy, 80, 'NIO'
  ) returning id into v_horario_leon;

  insert into public.horarios (
    cooperativa_id, ruta_id, autobus_id, hora_salida,
    vigente_desde, precio, moneda
  ) values (
    v_cooperativa, v_ruta_granada, v_bus_granada, '07:00', v_hoy, 50, 'NIO'
  ) returning id into v_horario_granada;

  insert into public.horarios (
    cooperativa_id, ruta_id, autobus_id, hora_salida,
    vigente_desde, precio, moneda
  ) values (
    v_cooperativa, v_ruta_sjds, v_bus_sjds, '05:30', v_hoy, 120, 'NIO'
  ) returning id into v_horario_sjds;

  insert into public.horario_dias_semana (horario_id, dia_semana)
  select horarios.horario_id, dias.dia
  from unnest(array[v_horario_leon, v_horario_granada, v_horario_sjds])
    as horarios(horario_id)
  cross join generate_series(1, 7) as dias(dia);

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
    publicado_en
  )
  select
    horario.cooperativa_id,
    horario.ruta_id,
    horario.autobus_id,
    horario.id,
    fecha.dia::date,
    (fecha.dia::date + horario.hora_salida) at time zone 'America/Managua',
    ((fecha.dia::date + horario.hora_salida) at time zone 'America/Managua')
      + make_interval(mins => ruta.duracion_estimada_minutos),
    horario.precio,
    horario.moneda,
    autobus.capacidad,
    'publicado',
    now()
  from public.horarios as horario
  join public.rutas as ruta on ruta.id = horario.ruta_id
  join public.autobuses as autobus on autobus.id = horario.autobus_id
  cross join generate_series(
    v_hoy::timestamp,
    (v_hoy + 13)::timestamp,
    interval '1 day'
  ) as fecha(dia)
  where horario.cooperativa_id = v_cooperativa;
end;
$$;
