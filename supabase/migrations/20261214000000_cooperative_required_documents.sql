-- Documentos obligatorios para registrar una cooperativa.
-- Los archivos se almacenan en un bucket privado, dentro de una carpeta
-- cuyo nombre coincide con el UUID del usuario autenticado.

alter table public.cooperativas
  add column departamento_id smallint references public.departamentos (id),
  add column documento_ruc_path text,
  add column permiso_alcaldia_path text;

alter table public.cooperativas
  add constraint cooperativas_documento_ruc_path_longitud
    check (documento_ruc_path is null or char_length(documento_ruc_path) <= 500),
  add constraint cooperativas_permiso_alcaldia_path_longitud
    check (permiso_alcaldia_path is null or char_length(permiso_alcaldia_path) <= 500);

insert into storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
values (
  'cooperative-documents',
  'cooperative-documents',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create policy documentos_cooperativa_insertar_propios
on storage.objects for insert
to authenticated
with check (
  bucket_id = 'cooperative-documents'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

create policy documentos_cooperativa_leer_propios
on storage.objects for select
to authenticated
using (
  bucket_id = 'cooperative-documents'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

create policy documentos_cooperativa_actualizar_propios
on storage.objects for update
to authenticated
using (
  bucket_id = 'cooperative-documents'
  and (storage.foldername(name))[1] = (select auth.uid())::text
)
with check (
  bucket_id = 'cooperative-documents'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

create policy documentos_cooperativa_eliminar_propios
on storage.objects for delete
to authenticated
using (
  bucket_id = 'cooperative-documents'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

drop function if exists public.registrar_cooperativa(text, text, text, text, text);
drop function if exists private.registrar_cooperativa(text, text, text, text, text);

create or replace function private.registrar_cooperativa(
  p_departamento_id smallint,
  p_razon_social text,
  p_nombre_comercial text,
  p_ruc text,
  p_telefono text,
  p_nombre_responsable text,
  p_documento_ruc_path text,
  p_permiso_alcaldia_path text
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
  v_prefijo_path text;
begin
  if v_usuario_id is null then
    raise exception 'Debes iniciar sesión para registrar una cooperativa.'
      using errcode = '42501';
  end if;

  if p_departamento_id is null
     or nullif(trim(p_razon_social), '') is null
     or nullif(trim(p_nombre_comercial), '') is null
     or nullif(trim(p_ruc), '') is null
     or nullif(trim(p_telefono), '') is null
     or nullif(trim(p_nombre_responsable), '') is null
     or nullif(trim(p_documento_ruc_path), '') is null
     or nullif(trim(p_permiso_alcaldia_path), '') is null then
    raise exception 'Completa los datos y documentos obligatorios.'
      using errcode = '22023';
  end if;

  if not exists (
    select 1
    from public.departamentos as departamento
    where departamento.id = p_departamento_id
  ) then
    raise exception 'El departamento seleccionado no es válido.'
      using errcode = '22023';
  end if;

  v_prefijo_path := v_usuario_id::text || '/';
  if left(p_documento_ruc_path, char_length(v_prefijo_path)) <> v_prefijo_path
     or left(p_permiso_alcaldia_path, char_length(v_prefijo_path)) <> v_prefijo_path then
    raise exception 'Las rutas de los documentos no pertenecen a la cuenta autenticada.'
      using errcode = '42501';
  end if;

  if not exists (
    select 1 from storage.objects
    where bucket_id = 'cooperative-documents'
      and name = p_documento_ruc_path
  ) or not exists (
    select 1 from storage.objects
    where bucket_id = 'cooperative-documents'
      and name = p_permiso_alcaldia_path
  ) then
    raise exception 'Debes cargar ambos documentos antes de registrar la cooperativa.'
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
    correo,
    departamento_id,
    documento_ruc_path,
    permiso_alcaldia_path
  )
  values (
    'COOP-' || upper(substr(encode(extensions.gen_random_bytes(8), 'hex'), 1, 16)),
    trim(p_razon_social),
    trim(p_nombre_comercial),
    upper(trim(p_ruc)),
    trim(p_telefono),
    v_correo,
    p_departamento_id,
    trim(p_documento_ruc_path),
    trim(p_permiso_alcaldia_path)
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
  departamento_id smallint,
  razon_social text,
  nombre_comercial text,
  ruc text,
  telefono text,
  nombre_responsable text,
  documento_ruc_path text,
  permiso_alcaldia_path text
)
returns uuid
language sql
security invoker
set search_path = ''
as $$
  select private.registrar_cooperativa(
    departamento_id,
    razon_social,
    nombre_comercial,
    ruc,
    telefono,
    nombre_responsable,
    documento_ruc_path,
    permiso_alcaldia_path
  )
$$;

revoke execute on function private.registrar_cooperativa(smallint, text, text, text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.registrar_cooperativa(smallint, text, text, text, text, text, text, text)
  from public, anon, authenticated;

grant execute on function private.registrar_cooperativa(smallint, text, text, text, text, text, text, text)
  to authenticated;
grant execute on function public.registrar_cooperativa(smallint, text, text, text, text, text, text, text)
  to authenticated;
