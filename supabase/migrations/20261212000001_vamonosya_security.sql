-- Funciones, automatizaciones, permisos y RLS para Supabase.

create or replace function private.actualizar_marca_tiempo()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.actualizado_en := now();
  return new;
end;
$$;

create trigger cooperativas_actualizado_en
before update on public.cooperativas
for each row execute function private.actualizar_marca_tiempo();

create trigger perfiles_cooperativa_actualizado_en
before update on public.perfiles_cooperativa
for each row execute function private.actualizar_marca_tiempo();

create trigger autobuses_actualizado_en
before update on public.autobuses
for each row execute function private.actualizar_marca_tiempo();

create trigger rutas_actualizado_en
before update on public.rutas
for each row execute function private.actualizar_marca_tiempo();

create trigger horarios_actualizado_en
before update on public.horarios
for each row execute function private.actualizar_marca_tiempo();

create trigger viajes_actualizado_en
before update on public.viajes
for each row execute function private.actualizar_marca_tiempo();

create or replace function private.crear_perfil_usuario()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.perfiles_cooperativa (usuario_id, nombre_completo)
  values (
    new.id,
    left(
      coalesce(
        nullif(trim(new.raw_user_meta_data ->> 'nombre_completo'), ''),
        split_part(coalesce(new.email, 'Usuario'), '@', 1)
      ),
      150
    )
  )
  on conflict (usuario_id) do nothing;
  return new;
end;
$$;

create trigger crear_perfil_al_registrarse
after insert on auth.users
for each row execute function private.crear_perfil_usuario();

create or replace function private.cooperativa_actual()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select perfil.cooperativa_id
  from public.perfiles_cooperativa as perfil
  where perfil.usuario_id = (select auth.uid())
    and perfil.activo
$$;

create or replace function private.ruta_pertenece_usuario(p_ruta_id bigint)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.rutas as ruta
    where ruta.id = p_ruta_id
      and ruta.cooperativa_id = (select private.cooperativa_actual())
  )
$$;

create or replace function private.horario_pertenece_usuario(p_horario_id bigint)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.horarios as horario
    where horario.id = p_horario_id
      and horario.cooperativa_id = (select private.cooperativa_actual())
  )
$$;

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
      and cooperativa.estado = 'activa'
      and ruta.activa
  )
$$;

create or replace function private.registrar_cooperativa(
  p_razon_social text,
  p_nombre_comercial text,
  p_ruc text,
  p_telefono text,
  p_nombre_responsable text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_usuario_id uuid := auth.uid();
  v_correo text;
  v_cooperativa_id uuid;
  v_cooperativa_existente uuid;
begin
  if v_usuario_id is null then
    raise exception 'Debes iniciar sesión para registrar una cooperativa.'
      using errcode = '42501';
  end if;

  if nullif(trim(p_razon_social), '') is null
     or nullif(trim(p_nombre_comercial), '') is null
     or nullif(trim(p_telefono), '') is null
     or nullif(trim(p_nombre_responsable), '') is null then
    raise exception 'Completa los campos obligatorios.'
      using errcode = '22023';
  end if;

  select lower(usuario.email)
    into v_correo
  from auth.users as usuario
  where usuario.id = v_usuario_id;

  if v_correo is null then
    raise exception 'La cuenta autenticada no tiene un correo válido.'
      using errcode = '22023';
  end if;

  insert into public.perfiles_cooperativa (usuario_id, nombre_completo)
  values (v_usuario_id, trim(p_nombre_responsable))
  on conflict (usuario_id) do nothing;

  select perfil.cooperativa_id
    into v_cooperativa_existente
  from public.perfiles_cooperativa as perfil
  where perfil.usuario_id = v_usuario_id
  for update;

  if v_cooperativa_existente is not null then
    raise exception 'La cuenta ya pertenece a una cooperativa.'
      using errcode = '23505';
  end if;

  insert into public.cooperativas (
    codigo,
    razon_social,
    nombre_comercial,
    ruc,
    telefono,
    correo
  )
  values (
    'COOP-' || upper(substr(encode(extensions.gen_random_bytes(8), 'hex'), 1, 16)),
    trim(p_razon_social),
    trim(p_nombre_comercial),
    nullif(upper(trim(p_ruc)), ''),
    trim(p_telefono),
    v_correo
  )
  returning id into v_cooperativa_id;

  update public.perfiles_cooperativa
  set cooperativa_id = v_cooperativa_id,
      nombre_completo = trim(p_nombre_responsable),
      rol = 'administrador'
  where usuario_id = v_usuario_id;

  return v_cooperativa_id;
exception
  when unique_violation then
    raise exception 'El correo o RUC ya está registrado.'
      using errcode = '23505';
end;
$$;

create or replace function public.registrar_cooperativa(
  razon_social text,
  nombre_comercial text,
  ruc text,
  telefono text,
  nombre_responsable text
)
returns uuid
language sql
security invoker
set search_path = ''
as $$
  select private.registrar_cooperativa(
    razon_social,
    nombre_comercial,
    ruc,
    telefono,
    nombre_responsable
  )
$$;

create or replace function private.buscar_viajes(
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
  terminal_origen text,
  terminal_destino text,
  precio numeric,
  moneda char(3),
  cupos_disponibles smallint,
  tipo_servicio text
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
    terminal_origen.nombre,
    terminal_destino.nombre,
    viaje.precio,
    viaje.moneda,
    viaje.cupos_disponibles,
    autobus.tipo_servicio
  from public.viajes as viaje
  join public.cooperativas as cooperativa
    on cooperativa.id = viaje.cooperativa_id
  join public.rutas as ruta
    on ruta.id = viaje.ruta_id
   and ruta.cooperativa_id = viaje.cooperativa_id
  join public.terminales as terminal_origen
    on terminal_origen.id = ruta.terminal_origen_id
  join public.destinos as origen
    on origen.id = terminal_origen.destino_id
  join public.terminales as terminal_destino
    on terminal_destino.id = ruta.terminal_destino_id
  join public.destinos as destino
    on destino.id = terminal_destino.destino_id
  join public.autobuses as autobus
    on autobus.id = viaje.autobus_id
   and autobus.cooperativa_id = viaje.cooperativa_id
  where viaje.estado = 'publicado'
    and cooperativa.estado = 'activa'
    and ruta.activa
    and autobus.estado = 'activo'
    and origen.activo
    and destino.activo
    and terminal_origen.activo
    and terminal_destino.activo
    and origen.id = p_origen_id
    and destino.id = p_destino_id
    and viaje.fecha_servicio = p_fecha
    and viaje.cupos_disponibles >= p_pasajeros
  order by viaje.salida, viaje.precio;
end;
$$;

create or replace function public.buscar_viajes(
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
  terminal_origen text,
  terminal_destino text,
  precio numeric,
  moneda char(3),
  cupos_disponibles smallint,
  tipo_servicio text
)
language sql
stable
security invoker
set search_path = ''
as $$
  select *
  from private.buscar_viajes(origen_id, destino_id, fecha, pasajeros)
$$;

create or replace function private.validar_publicacion_viaje()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_valido boolean;
begin
  if new.estado = 'borrador' then
    new.publicado_en := null;
  elsif new.publicado_en is null then
    new.publicado_en := now();
  end if;

  if new.estado = 'publicado' then
    select exists (
      select 1
      from public.cooperativas as cooperativa
      join public.rutas as ruta
        on ruta.id = new.ruta_id
       and ruta.cooperativa_id = cooperativa.id
      join public.autobuses as autobus
        on autobus.id = new.autobus_id
       and autobus.cooperativa_id = cooperativa.id
      where cooperativa.id = new.cooperativa_id
        and cooperativa.estado = 'activa'
        and ruta.activa
        and autobus.estado = 'activo'
        and new.cupos_disponibles <= autobus.capacidad
    ) into v_valido;

    if not coalesce(v_valido, false) then
      raise exception 'El viaje no cumple los requisitos para publicarse.'
        using errcode = '23514';
    end if;
  end if;

  return new;
end;
$$;

create trigger validar_viaje_antes_de_guardar
before insert or update on public.viajes
for each row execute function private.validar_publicacion_viaje();

create or replace function public.generar_viajes_desde_horario(
  horario_id bigint,
  fecha_desde date,
  fecha_hasta date,
  publicar boolean default false
)
returns setof public.viajes
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_contexto record;
begin
  if fecha_desde is null or fecha_hasta is null or fecha_hasta < fecha_desde
     or fecha_hasta - fecha_desde > 366 then
    raise exception 'El rango debe contener entre 1 y 367 días.'
      using errcode = '22023';
  end if;

  select horario.*,
         ruta.duracion_estimada_minutos as duracion_ruta,
         autobus.capacidad as capacidad_autobus
    into v_contexto
  from public.horarios as horario
  join public.rutas as ruta
    on ruta.id = horario.ruta_id
   and ruta.cooperativa_id = horario.cooperativa_id
  join public.autobuses as autobus
    on autobus.id = horario.autobus_id
   and autobus.cooperativa_id = horario.cooperativa_id
  join public.cooperativas as cooperativa
    on cooperativa.id = horario.cooperativa_id
  where horario.id = horario_id
    and horario.cooperativa_id = (select private.cooperativa_actual())
    and horario.activo
    and ruta.activa
    and autobus.estado = 'activo'
    and (not publicar or cooperativa.estado = 'activa');

  if v_contexto.id is null then
    raise exception 'El horario no existe, está inactivo o no puede publicarse.'
      using errcode = '22023';
  end if;

  return query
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
    v_contexto.cooperativa_id,
    v_contexto.ruta_id,
    v_contexto.autobus_id,
    v_contexto.id,
    serie.fecha::date,
    (serie.fecha::date + v_contexto.hora_salida) at time zone 'America/Managua',
    ((serie.fecha::date + v_contexto.hora_salida) at time zone 'America/Managua')
      + make_interval(mins => v_contexto.duracion_ruta),
    v_contexto.precio,
    v_contexto.moneda,
    v_contexto.capacidad_autobus,
    case when publicar then 'publicado' else 'borrador' end,
    case when publicar then now() else null end
  from generate_series(
    fecha_desde::timestamp,
    fecha_hasta::timestamp,
    interval '1 day'
  ) as serie(fecha)
  join public.horario_dias_semana as dia
    on dia.horario_id = v_contexto.id
   and dia.dia_semana = extract(isodow from serie.fecha)::smallint
  where serie.fecha::date >= v_contexto.vigente_desde
    and (v_contexto.vigente_hasta is null or serie.fecha::date <= v_contexto.vigente_hasta)
  on conflict (horario_id, fecha_servicio) where horario_id is not null
  do nothing
  returning *;
end;
$$;

-- RLS se habilita en todas las tablas expuestas por la API.
alter table public.departamentos enable row level security;
alter table public.destinos enable row level security;
alter table public.terminales enable row level security;
alter table public.cooperativas enable row level security;
alter table public.perfiles_cooperativa enable row level security;
alter table public.autobuses enable row level security;
alter table public.rutas enable row level security;
alter table public.ruta_paradas enable row level security;
alter table public.horarios enable row level security;
alter table public.horario_dias_semana enable row level security;
alter table public.viajes enable row level security;

create policy departamentos_lectura_publica
on public.departamentos for select
to anon, authenticated
using (activo);

create policy destinos_lectura_publica
on public.destinos for select
to anon, authenticated
using (activo);

create policy terminales_lectura_publica
on public.terminales for select
to anon, authenticated
using (
  activo and exists (
    select 1
    from public.destinos as destino
    where destino.id = terminales.destino_id
      and destino.activo
  )
);

create policy cooperativas_lectura_propia
on public.cooperativas for select
to authenticated
using (id = (select private.cooperativa_actual()));

create policy cooperativas_actualizacion_propia
on public.cooperativas for update
to authenticated
using (id = (select private.cooperativa_actual()))
with check (id = (select private.cooperativa_actual()));

create policy perfiles_lectura_misma_cooperativa
on public.perfiles_cooperativa for select
to authenticated
using (
  usuario_id = (select auth.uid())
  or cooperativa_id = (select private.cooperativa_actual())
);

create policy perfiles_actualizacion_personal
on public.perfiles_cooperativa for update
to authenticated
using (usuario_id = (select auth.uid()))
with check (usuario_id = (select auth.uid()));

create policy autobuses_lectura_propia
on public.autobuses for select
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()));

create policy autobuses_insercion_propia
on public.autobuses for insert
to authenticated
with check (cooperativa_id = (select private.cooperativa_actual()));

create policy autobuses_actualizacion_propia
on public.autobuses for update
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()))
with check (cooperativa_id = (select private.cooperativa_actual()));

create policy autobuses_eliminacion_propia
on public.autobuses for delete
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()));

create policy rutas_lectura_propia
on public.rutas for select
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()));

create policy rutas_insercion_propia
on public.rutas for insert
to authenticated
with check (cooperativa_id = (select private.cooperativa_actual()));

create policy rutas_actualizacion_propia
on public.rutas for update
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()))
with check (cooperativa_id = (select private.cooperativa_actual()));

create policy rutas_eliminacion_propia
on public.rutas for delete
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()));

create policy ruta_paradas_lectura_propia
on public.ruta_paradas for select
to authenticated
using ((select private.ruta_pertenece_usuario(ruta_id)));

create policy ruta_paradas_insercion_propia
on public.ruta_paradas for insert
to authenticated
with check ((select private.ruta_pertenece_usuario(ruta_id)));

create policy ruta_paradas_actualizacion_propia
on public.ruta_paradas for update
to authenticated
using ((select private.ruta_pertenece_usuario(ruta_id)))
with check ((select private.ruta_pertenece_usuario(ruta_id)));

create policy ruta_paradas_eliminacion_propia
on public.ruta_paradas for delete
to authenticated
using ((select private.ruta_pertenece_usuario(ruta_id)));

create policy horarios_lectura_propia
on public.horarios for select
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()));

create policy horarios_insercion_propia
on public.horarios for insert
to authenticated
with check (cooperativa_id = (select private.cooperativa_actual()));

create policy horarios_actualizacion_propia
on public.horarios for update
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()))
with check (cooperativa_id = (select private.cooperativa_actual()));

create policy horarios_eliminacion_propia
on public.horarios for delete
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()));

create policy horario_dias_lectura_propia
on public.horario_dias_semana for select
to authenticated
using ((select private.horario_pertenece_usuario(horario_id)));

create policy horario_dias_insercion_propia
on public.horario_dias_semana for insert
to authenticated
with check ((select private.horario_pertenece_usuario(horario_id)));

create policy horario_dias_eliminacion_propia
on public.horario_dias_semana for delete
to authenticated
using ((select private.horario_pertenece_usuario(horario_id)));

create policy viajes_lectura_publica
on public.viajes for select
to anon, authenticated
using (
  estado = 'publicado'
  and (select private.viaje_es_publico(cooperativa_id, ruta_id))
);

create policy viajes_lectura_propia
on public.viajes for select
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()));

create policy viajes_insercion_propia
on public.viajes for insert
to authenticated
with check (cooperativa_id = (select private.cooperativa_actual()));

create policy viajes_actualizacion_propia
on public.viajes for update
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()))
with check (cooperativa_id = (select private.cooperativa_actual()));

create policy viajes_eliminacion_propia
on public.viajes for delete
to authenticated
using (cooperativa_id = (select private.cooperativa_actual()));

-- Los permisos complementan RLS; no se concede acceso directo a tablas
-- administrativas para usuarios anónimos.
revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
revoke all on all functions in schema public from public, anon, authenticated;
revoke all on all functions in schema private from public, anon, authenticated;

grant usage on schema public to anon, authenticated;
grant usage on schema private to anon, authenticated;

grant select on public.departamentos, public.destinos, public.terminales
  to anon, authenticated;
grant select on public.viajes to anon, authenticated;

grant select on public.cooperativas, public.perfiles_cooperativa,
  public.autobuses, public.rutas, public.ruta_paradas, public.horarios,
  public.horario_dias_semana, public.viajes
  to authenticated;

grant update (
  razon_social,
  nombre_comercial,
  ruc,
  numero_registro_mti,
  telefono,
  direccion,
  logo_url
) on public.cooperativas to authenticated;

grant update (nombre_completo, telefono)
  on public.perfiles_cooperativa to authenticated;

grant insert, update, delete on public.autobuses, public.rutas,
  public.ruta_paradas, public.horarios, public.horario_dias_semana,
  public.viajes
  to authenticated;

grant usage, select on all sequences in schema public to authenticated;

grant execute on function private.cooperativa_actual() to authenticated;
grant execute on function private.ruta_pertenece_usuario(bigint) to authenticated;
grant execute on function private.horario_pertenece_usuario(bigint) to authenticated;
grant execute on function private.viaje_es_publico(uuid, bigint) to anon, authenticated;
grant execute on function private.registrar_cooperativa(text, text, text, text, text)
  to authenticated;
grant execute on function private.buscar_viajes(bigint, bigint, date, smallint)
  to anon, authenticated;

grant execute on function public.registrar_cooperativa(text, text, text, text, text)
  to authenticated;
grant execute on function public.buscar_viajes(bigint, bigint, date, smallint)
  to anon, authenticated;
grant execute on function public.generar_viajes_desde_horario(bigint, date, date, boolean)
  to authenticated;
