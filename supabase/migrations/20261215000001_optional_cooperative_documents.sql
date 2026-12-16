alter table public.cooperativas
  drop constraint if exists cooperativas_vigencia_ruc_coherente,
  add constraint cooperativas_documentos_completos
    check (
      (documento_ruc_path is null and permiso_alcaldia_path is null)
      or (documento_ruc_path is not null and permiso_alcaldia_path is not null)
    ),
  add constraint cooperativas_vigencia_ruc_coherente
    check (
      (documento_ruc_path is null and permiso_alcaldia_path is null)
      or (ruc_sin_vencimiento and vigencia_ruc_hasta is null)
      or (not ruc_sin_vencimiento and vigencia_ruc_hasta is not null)
    );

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
      and (
        (
          cooperativa.documento_ruc_path is null
          and cooperativa.permiso_alcaldia_path is null
        )
        or (
          (cooperativa.ruc_sin_vencimiento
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
      )
  )
$$;

revoke execute on function private.cooperativa_documentos_vigentes(uuid)
  from public, anon, authenticated;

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
  v_documento_ruc_path text := nullif(trim(p_documento_ruc_path), '');
  v_permiso_alcaldia_path text := nullif(trim(p_permiso_alcaldia_path), '');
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
     or ((v_documento_ruc_path is null) <> (v_permiso_alcaldia_path is null)) then
    raise exception 'Completa los datos de la cooperativa y adjunta los dos documentos o ninguno.'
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

  if v_documento_ruc_path is not null then
    v_prefijo_path := v_usuario_id::text || '/';
    if left(v_documento_ruc_path, char_length(v_prefijo_path)) <> v_prefijo_path
       or left(v_permiso_alcaldia_path, char_length(v_prefijo_path)) <> v_prefijo_path then
      raise exception 'Las rutas de los documentos no pertenecen a la cuenta autenticada.'
        using errcode = '42501';
    end if;

    if not exists (
      select 1 from storage.objects
      where bucket_id = 'cooperative-documents'
        and name = v_documento_ruc_path
    ) or not exists (
      select 1 from storage.objects
      where bucket_id = 'cooperative-documents'
        and name = v_permiso_alcaldia_path
    ) then
      raise exception 'Debes cargar ambos documentos antes de registrarlos.'
        using errcode = '22023';
    end if;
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
    v_documento_ruc_path,
    v_permiso_alcaldia_path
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
  v_tiene_documentos boolean;
  v_tiene_permiso boolean;
  v_hoy date := (timezone('America/Managua', now()))::date;
begin
  v_tiene_documentos := nullif(trim(p_documento_ruc_path), '') is not null;
  v_tiene_permiso := nullif(trim(p_permiso_alcaldia_path), '') is not null;

  if p_ruc_sin_vencimiento is null or v_tiene_documentos <> v_tiene_permiso then
    raise exception 'Adjunta los dos documentos o ninguno.'
      using errcode = '22023';
  end if;

  if v_tiene_documentos then
    if (p_ruc_sin_vencimiento and p_vigencia_ruc_hasta is not null)
       or (not p_ruc_sin_vencimiento and p_vigencia_ruc_hasta is null)
       or p_vigencia_permiso_alcaldia_hasta is null then
      raise exception 'Indica correctamente la vigencia del RUC y del permiso de la Alcaldía.'
        using errcode = '22023';
    end if;
  elsif p_vigencia_ruc_hasta is not null or p_vigencia_permiso_alcaldia_hasta is not null then
    raise exception 'Las vigencias se completan cuando adjuntas ambos documentos.'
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
           when not v_tiene_documentos
             or ((p_ruc_sin_vencimiento or p_vigencia_ruc_hasta >= v_hoy)
                 and p_vigencia_permiso_alcaldia_hasta >= v_hoy)
             then 'activa'
           else 'pendiente'
         end,
         aprobado_en = case
           when not v_tiene_documentos
             or ((p_ruc_sin_vencimiento or p_vigencia_ruc_hasta >= v_hoy)
                 and p_vigencia_permiso_alcaldia_hasta >= v_hoy)
             then now()
           else null
         end,
         actualizado_en = now()
   where cooperativa.id = v_cooperativa_id
  returning cooperativa.estado into v_estado;

  return query select v_cooperativa_id, v_estado;
end;
$$;

revoke execute on function public.registrar_cooperativa_verificada(
  smallint, text, text, text, text, text, text, text, boolean, date, date
) from public, anon, authenticated;
grant execute on function public.registrar_cooperativa_verificada(
  smallint, text, text, text, text, text, text, text, boolean, date, date
) to authenticated;
