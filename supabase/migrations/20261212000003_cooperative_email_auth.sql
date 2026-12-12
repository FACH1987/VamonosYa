-- Restaura el acceso de cooperativas mediante correo y contraseña.
-- La consulta pública global de viajes creada en la migración anterior se conserva.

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
        'Usuario'
      ),
      150
    )
  )
  on conflict (usuario_id) do nothing;
  return new;
end;
$$;

drop function if exists public.registrar_cooperativa(text, text, text, text, text, text, text);
drop function if exists private.registrar_cooperativa(text, text, text, text, text, text, text);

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

revoke execute on function private.registrar_cooperativa(text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.registrar_cooperativa(text, text, text, text, text)
  from public, anon, authenticated;

grant execute on function private.registrar_cooperativa(text, text, text, text, text)
  to authenticated;
grant execute on function public.registrar_cooperativa(text, text, text, text, text)
  to authenticated;
