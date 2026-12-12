-- Acceso público a todos los viajes y credenciales username/password
-- para cooperativas. Supabase Auth conserva internamente email/password;
-- el email de autenticación se deriva de un username normalizado.

alter table public.perfiles_cooperativa
  add column username text;

alter table public.perfiles_cooperativa
  add constraint perfiles_cooperativa_username_formato
  check (
    username is null
    or username ~ '^[a-z0-9][a-z0-9_-]{2,29}$'
  );

create unique index perfiles_cooperativa_username_unico
  on public.perfiles_cooperativa (lower(username))
  where username is not null;

create or replace function private.crear_perfil_usuario()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.perfiles_cooperativa (
    usuario_id,
    nombre_completo,
    username
  )
  values (
    new.id,
    left(
      coalesce(
        nullif(trim(new.raw_user_meta_data ->> 'nombre_completo'), ''),
        'Usuario'
      ),
      150
    ),
    nullif(lower(trim(new.raw_user_meta_data ->> 'username')), '')
  )
  on conflict (usuario_id) do nothing;
  return new;
end;
$$;

drop function if exists public.registrar_cooperativa(text, text, text, text, text);
drop function if exists private.registrar_cooperativa(text, text, text, text, text);

create or replace function private.registrar_cooperativa(
  p_username text,
  p_correo_contacto text,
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
  v_username text := lower(trim(p_username));
  v_correo_contacto text := lower(trim(p_correo_contacto));
  v_correo_auth text;
  v_correo_auth_esperado text;
  v_cooperativa_id uuid;
  v_cooperativa_existente uuid;
  v_username_existente text;
begin
  if v_usuario_id is null then
    raise exception 'Debes iniciar sesión para registrar una cooperativa.'
      using errcode = '42501';
  end if;

  if v_username !~ '^[a-z0-9][a-z0-9_-]{2,29}$' then
    raise exception 'El usuario debe tener entre 3 y 30 caracteres: letras minúsculas, números, guion o guion bajo.'
      using errcode = '22023';
  end if;

  if v_correo_contacto !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' then
    raise exception 'Indica un correo de contacto válido.'
      using errcode = '22023';
  end if;

  if nullif(trim(p_razon_social), '') is null
     or nullif(trim(p_nombre_comercial), '') is null
     or nullif(trim(p_telefono), '') is null
     or nullif(trim(p_nombre_responsable), '') is null then
    raise exception 'Completa los campos obligatorios.'
      using errcode = '22023';
  end if;

  v_correo_auth_esperado := v_username || '@cuentas.vamonosya.gueguensedigital.com';
  select lower(usuario.email)
    into v_correo_auth
  from auth.users as usuario
  where usuario.id = v_usuario_id;

  if v_correo_auth is distinct from v_correo_auth_esperado then
    raise exception 'La cuenta autenticada no corresponde al username indicado.'
      using errcode = '42501';
  end if;

  insert into public.perfiles_cooperativa (
    usuario_id,
    nombre_completo,
    username
  )
  values (
    v_usuario_id,
    trim(p_nombre_responsable),
    v_username
  )
  on conflict (usuario_id) do nothing;

  select perfil.cooperativa_id, perfil.username
    into v_cooperativa_existente, v_username_existente
  from public.perfiles_cooperativa as perfil
  where perfil.usuario_id = v_usuario_id
  for update;

  if v_cooperativa_existente is not null then
    raise exception 'La cuenta ya pertenece a una cooperativa.'
      using errcode = '23505';
  end if;

  if v_username_existente is not null and v_username_existente <> v_username then
    raise exception 'La cuenta autenticada pertenece a otro username.'
      using errcode = '42501';
  end if;

  update public.perfiles_cooperativa
  set username = v_username,
      nombre_completo = trim(p_nombre_responsable),
      rol = 'administrador'
  where usuario_id = v_usuario_id;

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
    v_correo_contacto
  )
  returning id into v_cooperativa_id;

  update public.perfiles_cooperativa
  set cooperativa_id = v_cooperativa_id
  where usuario_id = v_usuario_id;

  return v_cooperativa_id;
exception
  when unique_violation then
    raise exception 'El username, correo de contacto o RUC ya está registrado.'
      using errcode = '23505';
end;
$$;

create or replace function public.registrar_cooperativa(
  username text,
  correo_contacto text,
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
    username,
    correo_contacto,
    razon_social,
    nombre_comercial,
    ruc,
    telefono,
    nombre_responsable
  )
$$;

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
  tipo_servicio text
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
    and viaje.fecha_servicio >= p_fecha_desde
    and viaje.salida >= now()
  order by viaje.salida, cooperativa.nombre_comercial
  limit p_limite;
end;
$$;

create or replace function public.listar_viajes(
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
  tipo_servicio text
)
language sql
stable
security invoker
set search_path = ''
as $$
  select * from private.listar_viajes(fecha_desde, limite)
$$;

revoke execute on function private.registrar_cooperativa(text, text, text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.registrar_cooperativa(text, text, text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function private.listar_viajes(date, integer)
  from public, anon, authenticated;
revoke execute on function public.listar_viajes(date, integer)
  from public, anon, authenticated;

grant execute on function private.registrar_cooperativa(text, text, text, text, text, text, text)
  to authenticated;
grant execute on function public.registrar_cooperativa(text, text, text, text, text, text, text)
  to authenticated;
grant execute on function private.listar_viajes(date, integer)
  to anon, authenticated;
grant execute on function public.listar_viajes(date, integer)
  to anon, authenticated;
