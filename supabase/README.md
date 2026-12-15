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
- `migrations/20261214000001_ticket_sales.sql`: reservas atómicas, pagos,
  boletos QR, verificación pública y estados de entrega por correo.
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

## Pagos y correo de boletos

Las Edge Functions `crear-pago` y `retorno-pago` integran la Hosted Payment Page
de Tilopay. `retorno-pago` vuelve a consultar la transacción en el servidor antes
de emitir el boleto; nunca confía solamente en los parámetros del navegador o
del webhook. Si se configura Resend, intenta enviar el boleto por correo. El
boleto también ofrece enlaces prellenados para compartirlo por SMS o WhatsApp;
el pasajero debe elegir el destinatario y confirmar el envío en su aplicación.

La integración actual usa una sola cuenta/comercio de Tilopay configurada en
Supabase. No enruta ni liquida automáticamente el pago a la cuenta de la
cooperativa que opera el viaje. No habilites pagos hasta que Tilopay confirme y
se configure un modelo de liquidación directa por cooperativa.

Configura los secretos directamente en Supabase, nunca en GitHub ni en archivos
del sitio:

```powershell
supabase secrets set SITE_URL=https://vamonosya.gueguensedigital.com
supabase secrets set TILOPAY_API_USER=... TILOPAY_API_PASSWORD=... TILOPAY_API_KEY=...
supabase secrets set TILOPAY_MERCHANT_ID=...
supabase secrets set RESEND_API_KEY=... TICKET_EMAIL_FROM="VamonosYa <boletos@tudominio.com>"
```

Despliega las funciones. La función de retorno acepta solicitudes directas de
Tilopay, por lo que se publica sin verificación JWT; ella no confía en esos datos
y confirma siempre mediante `/api/v1/consult`.

```powershell
supabase functions deploy crear-pago --no-verify-jwt
supabase functions deploy retorno-pago --no-verify-jwt
```

La migración deja `pagos_habilitados = false`. Después de configurar Tilopay y
probar una tarjeta del entorno TEST, habilita el checkout desde SQL Editor:

```sql
update public.configuracion_pagos
set pagos_habilitados = true,
    actualizado_en = now()
where id = true;
```

El tipo de cambio se guarda como una instantánea en cada compra. Actualiza
`tipo_cambio_nio_usd` cuando cambie el tipo oficial aplicable, antes de habilitar
ventas con la nueva tasa.
