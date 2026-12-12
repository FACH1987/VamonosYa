-- VamonosYa - esquema base para Supabase/PostgreSQL.
-- Las credenciales y sesiones pertenecen a Supabase Auth (auth.users).

create extension if not exists pgcrypto with schema extensions;

create schema if not exists private;
revoke all on schema private from public;

create table public.departamentos (
  id smallint primary key,
  nombre text not null unique check (char_length(nombre) between 1 and 80),
  activo boolean not null default true
);

create table public.destinos (
  id bigint generated always as identity primary key,
  departamento_id smallint not null references public.departamentos (id),
  nombre text not null check (char_length(nombre) between 1 and 100),
  municipio text not null check (char_length(municipio) between 1 and 100),
  descripcion text check (descripcion is null or char_length(descripcion) <= 500),
  latitud numeric(9, 6) check (latitud is null or latitud between -90 and 90),
  longitud numeric(9, 6) check (longitud is null or longitud between -180 and 180),
  imagen_url text check (imagen_url is null or char_length(imagen_url) <= 500),
  activo boolean not null default true,
  creado_en timestamptz not null default now(),
  unique (departamento_id, nombre)
);

create table public.terminales (
  id bigint generated always as identity primary key,
  destino_id bigint not null references public.destinos (id),
  nombre text not null check (char_length(nombre) between 1 and 150),
  direccion text check (direccion is null or char_length(direccion) <= 300),
  latitud numeric(9, 6) check (latitud is null or latitud between -90 and 90),
  longitud numeric(9, 6) check (longitud is null or longitud between -180 and 180),
  activo boolean not null default true,
  unique (destino_id, nombre)
);

create table public.cooperativas (
  id uuid primary key default extensions.gen_random_uuid(),
  codigo text not null unique check (char_length(codigo) between 1 and 30),
  razon_social text not null check (char_length(razon_social) between 1 and 180),
  nombre_comercial text not null check (char_length(nombre_comercial) between 1 and 150),
  ruc text check (ruc is null or char_length(ruc) between 1 and 20),
  numero_registro_mti text check (numero_registro_mti is null or char_length(numero_registro_mti) <= 50),
  telefono text not null check (char_length(telefono) between 1 and 30),
  correo text not null unique check (char_length(correo) between 3 and 254),
  direccion text check (direccion is null or char_length(direccion) <= 300),
  logo_url text check (logo_url is null or char_length(logo_url) <= 500),
  estado text not null default 'pendiente'
    check (estado in ('pendiente', 'activa', 'suspendida', 'rechazada')),
  motivo_revision text check (motivo_revision is null or char_length(motivo_revision) <= 500),
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  aprobado_en timestamptz
);

create unique index cooperativas_ruc_unico
  on public.cooperativas (ruc)
  where ruc is not null;

create table public.perfiles_cooperativa (
  usuario_id uuid primary key references auth.users (id) on delete cascade,
  cooperativa_id uuid references public.cooperativas (id) on delete set null,
  nombre_completo text not null default 'Usuario'
    check (char_length(nombre_completo) between 1 and 150),
  telefono text check (telefono is null or char_length(telefono) <= 30),
  rol text not null default 'operador' check (rol in ('administrador', 'operador')),
  activo boolean not null default true,
  ultimo_acceso_en timestamptz,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);

create index perfiles_cooperativa_cooperativa_id_idx
  on public.perfiles_cooperativa (cooperativa_id);

create table public.autobuses (
  id bigint generated always as identity primary key,
  cooperativa_id uuid not null references public.cooperativas (id),
  numero_unidad text not null check (char_length(numero_unidad) between 1 and 30),
  placa text not null check (char_length(placa) between 1 and 20),
  marca text check (marca is null or char_length(marca) <= 60),
  modelo text check (modelo is null or char_length(modelo) <= 60),
  anio smallint check (anio is null or anio between 1950 and 2100),
  capacidad smallint not null check (capacidad between 1 and 100),
  tipo_servicio text not null default 'ordinario'
    check (tipo_servicio in ('ordinario', 'expreso', 'interlocal', 'lujo')),
  estado text not null default 'activo'
    check (estado in ('activo', 'mantenimiento', 'inactivo')),
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  unique (cooperativa_id, numero_unidad),
  unique (cooperativa_id, placa),
  unique (id, cooperativa_id)
);

create table public.rutas (
  id bigint generated always as identity primary key,
  cooperativa_id uuid not null references public.cooperativas (id),
  codigo text not null check (char_length(codigo) between 1 and 30),
  nombre text not null check (char_length(nombre) between 1 and 180),
  terminal_origen_id bigint not null references public.terminales (id),
  terminal_destino_id bigint not null references public.terminales (id),
  duracion_estimada_minutos smallint not null check (duracion_estimada_minutos > 0),
  distancia_km numeric(7, 2) check (distancia_km is null or distancia_km > 0),
  descripcion text check (descripcion is null or char_length(descripcion) <= 500),
  activa boolean not null default true,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  unique (cooperativa_id, codigo),
  unique (id, cooperativa_id),
  check (terminal_origen_id <> terminal_destino_id)
);

create table public.ruta_paradas (
  id bigint generated always as identity primary key,
  ruta_id bigint not null references public.rutas (id) on delete cascade,
  terminal_id bigint not null references public.terminales (id),
  orden smallint not null check (orden > 0),
  minutos_desde_origen smallint not null check (minutos_desde_origen >= 0),
  permite_abordar boolean not null default true,
  permite_descender boolean not null default true,
  unique (ruta_id, orden),
  unique (ruta_id, terminal_id)
);

create table public.horarios (
  id bigint generated always as identity primary key,
  cooperativa_id uuid not null references public.cooperativas (id),
  ruta_id bigint not null,
  autobus_id bigint not null,
  hora_salida time not null,
  vigente_desde date not null,
  vigente_hasta date,
  precio numeric(10, 2) not null check (precio >= 0),
  moneda char(3) not null default 'NIO' check (moneda in ('NIO', 'USD')),
  activo boolean not null default true,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  unique (id, cooperativa_id, ruta_id, autobus_id),
  foreign key (ruta_id, cooperativa_id)
    references public.rutas (id, cooperativa_id),
  foreign key (autobus_id, cooperativa_id)
    references public.autobuses (id, cooperativa_id),
  check (vigente_hasta is null or vigente_hasta >= vigente_desde)
);

create table public.horario_dias_semana (
  horario_id bigint not null references public.horarios (id) on delete cascade,
  dia_semana smallint not null check (dia_semana between 1 and 7),
  primary key (horario_id, dia_semana)
);

create table public.viajes (
  id bigint generated always as identity primary key,
  cooperativa_id uuid not null references public.cooperativas (id),
  ruta_id bigint not null,
  autobus_id bigint not null,
  horario_id bigint,
  fecha_servicio date not null,
  salida timestamptz not null,
  llegada_estimada timestamptz not null,
  precio numeric(10, 2) not null check (precio >= 0),
  moneda char(3) not null default 'NIO' check (moneda in ('NIO', 'USD')),
  cupos_disponibles smallint not null check (cupos_disponibles between 0 and 100),
  estado text not null default 'borrador'
    check (estado in ('borrador', 'publicado', 'en_ruta', 'finalizado', 'cancelado')),
  publicado_en timestamptz,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  foreign key (ruta_id, cooperativa_id)
    references public.rutas (id, cooperativa_id),
  foreign key (autobus_id, cooperativa_id)
    references public.autobuses (id, cooperativa_id),
  foreign key (horario_id, cooperativa_id, ruta_id, autobus_id)
    references public.horarios (id, cooperativa_id, ruta_id, autobus_id),
  check (llegada_estimada > salida),
  check (
    (estado = 'borrador' and publicado_en is null)
    or (estado <> 'borrador' and publicado_en is not null)
  )
);

create unique index viajes_horario_fecha_unico
  on public.viajes (horario_id, fecha_servicio)
  where horario_id is not null;

create index destinos_nombre_activo_idx
  on public.destinos (nombre, activo);
create index terminales_destino_activo_idx
  on public.terminales (destino_id, activo);
create index rutas_terminales_activa_idx
  on public.rutas (terminal_origen_id, terminal_destino_id, activa);
create index viajes_busqueda_idx
  on public.viajes (fecha_servicio, estado, ruta_id, salida);
create index viajes_cooperativa_fecha_idx
  on public.viajes (cooperativa_id, fecha_servicio, estado);

-- Catálogo base de Nicaragua. Forma parte de la migración para estar también
-- disponible en proyectos remotos donde no se ejecutan datos de demostración.
insert into public.departamentos (id, nombre) values
  (1, 'Boaco'),
  (2, 'Carazo'),
  (3, 'Chinandega'),
  (4, 'Chontales'),
  (5, 'Estelí'),
  (6, 'Granada'),
  (7, 'Jinotega'),
  (8, 'León'),
  (9, 'Madriz'),
  (10, 'Managua'),
  (11, 'Masaya'),
  (12, 'Matagalpa'),
  (13, 'Nueva Segovia'),
  (14, 'Río San Juan'),
  (15, 'Rivas'),
  (16, 'Región Autónoma de la Costa Caribe Norte'),
  (17, 'Región Autónoma de la Costa Caribe Sur');

insert into public.destinos
  (departamento_id, nombre, municipio, latitud, longitud, imagen_url)
values
  (10, 'Managua', 'Managua', 12.114993, -86.236174, null),
  (8, 'León', 'León', 12.435557, -86.879436, null),
  (6, 'Granada', 'Granada', 11.929880, -85.956020, './assets/destinos/granada.jpg'),
  (11, 'Masaya', 'Masaya', 11.974440, -86.094170, null),
  (12, 'Matagalpa', 'Matagalpa', 12.925590, -85.917470, null),
  (5, 'Estelí', 'Estelí', 13.091850, -86.353840, null),
  (15, 'San Juan del Sur', 'San Juan del Sur', 11.252920, -85.870490, './assets/destinos/san-juan-del-sur.jpg'),
  (15, 'Rivas', 'Rivas', 11.437160, -85.826320, null),
  (15, 'Ometepe', 'Altagracia', 11.538000, -85.622000, './assets/destinos/ometepe.jpg'),
  (3, 'Chinandega', 'Chinandega', 12.629370, -87.131050, null),
  (9, 'Somoto', 'Somoto', 13.480820, -86.582080, null),
  (17, 'Bluefields', 'Bluefields', 12.013660, -83.763530, null);

insert into public.terminales (destino_id, nombre, direccion)
select id, 'Terminal de ' || nombre, 'Dirección pendiente de confirmar'
from public.destinos;
