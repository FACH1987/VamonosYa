# Base de datos Supabase

Esta carpeta contiene el esquema PostgreSQL de VamonosYa, las políticas RLS y
datos demostrativos para desarrollo. La autenticación se delega a Supabase Auth;
no se almacenan contraseñas ni sesiones en tablas propias.

## Contenido

- `migrations/20261212000000_vamonosya_schema.sql`: tablas, relaciones, índices
  y el catálogo inicial de destinos.
- `migrations/20261212000001_vamonosya_security.sql`: automatizaciones,
  funciones RPC, permisos y políticas RLS por cooperativa.
- `migrations/20261212000002_public_trips_username_auth.sql`: consulta pública
  global de viajes y primera versión del acceso de cooperativas.
- `migrations/20261212000003_cooperative_email_auth.sql`: acceso definitivo de
  cooperativas mediante correo y contraseña.
- `migrations/20261214000000_cooperative_required_documents.sql`: RUC,
  departamento y documentos municipales obligatorios en Storage privado.
- `seed.sql`: cooperativa y viajes ficticios para los próximos 14 días. Se usa
  únicamente en desarrollo.

## Desarrollo local

Requiere Supabase CLI 3.4 o posterior y Docker Desktop. Desde la raíz:

```powershell
supabase start
supabase db reset
```

`db reset` reconstruye la base local, aplica todas las migraciones y ejecuta
`seed.sql`. Es destructivo solamente para la base local de desarrollo.

## Publicar el esquema

1. Crea un proyecto en Supabase y copia el **Project ID** de su URL.
2. Inicia sesión y enlaza el repositorio:

   ```powershell
   supabase login
   supabase link --project-ref <PROJECT_ID>
   ```

3. Revisa y aplica solo las migraciones:

   ```powershell
   supabase db push --dry-run --remote
   supabase db push --remote
   ```

No uses `--include-seed` en producción: los registros de `seed.sql` son
ficticios. El catálogo de departamentos y destinos sí forma parte de la
migración y se publica normalmente.

## Acceso desde la aplicación

La interfaz puede usar la URL del proyecto y su **publishable key**. Esa clave
está diseñada para clientes públicos y queda limitada por RLS. Nunca publiques
una secret key ni la antigua `service_role` key.

El proyecto alojado está configurado en `supabase-config.js`. Los pasajeros no
necesitan una cuenta: pueden consultar todos los viajes futuros publicados por
cooperativas activas.

Las cooperativas se registran mediante Supabase Auth con su correo y contraseña.
La confirmación de correo permanece activada: después de registrarse, deben abrir
el enlace recibido y luego iniciar sesión para completar el alta de la
cooperativa. El alta exige un RUC, el departamento correspondiente, una imagen
del documento del RUC y una imagen del permiso de la Alcaldía. Cada archivo puede
ser JPG, PNG o WebP de hasta 5 MB y queda en el bucket privado
`cooperative-documents`.

Mantén también en **Authentication → URL Configuration**:

- Site URL: `https://vamonosya.gueguensedigital.com`
- Redirect URL permitida: `https://vamonosya.gueguensedigital.com/**`

Funciones RPC disponibles:

- `buscar_viajes(origen_id, destino_id, fecha, pasajeros)`: consulta pública.
- `listar_viajes(fecha_desde, limite)`: lista pública de viajes futuros de
  todas las cooperativas activas.
- `registrar_cooperativa(...)`: crea una cooperativa pendiente para el usuario
  autenticado por correo.
- `generar_viajes_desde_horario(...)`: genera viajes de la cooperativa del
  usuario autenticado.

La aprobación de cooperativas (`estado = 'activa'`) es administrativa y debe
realizarse desde un entorno seguro, por ejemplo Supabase Studio o un backend con
secret key. RLS impide que una cooperativa apruebe su propia cuenta.
