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
- `migrations/20261215000000_cooperative_trip_seats.sql`: vigencias declaradas,
  autorización automática por fechas, administración de viajes y asignación
  exclusiva de asientos.
- `migrations/20261215000001_optional_cooperative_documents.sql`: permite el alta
  sin documentos y conserva la validación conjunta cuando se adjuntan después.
- `migrations/20261217000000_daily_trip_schedules.sql`: permite registrar un
  horario diario una sola vez. Cada fecha se materializa como un viaje
  independiente y una tarea automática mantiene 60 días futuros sin mezclar
  asientos, compras ni boletos.
- `migrations/20261217000001_daily_trip_visibility.sql`: limita la cartelera
  general a la fecha actual y muestra cada horario diario una sola vez en el
  portal de la cooperativa.
- `migrations/20261217000002_next_daily_trip.sql`: mantiene una sola salida por
  horario en la cartelera; cuando la salida de hoy ya pasó, muestra
  automáticamente la siguiente disponible.
- `migrations/20261218000000_in_person_reservations.sql`: reemplaza el cobro en
  línea por reservas con pago presencial, vencimiento automático, cancelación
  segura y acciones auditadas para operadores.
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
cooperativa. El alta exige un RUC y el departamento correspondiente. Las imágenes
del documento del RUC y del permiso de la Alcaldía son opcionales y pueden
agregarse después. Si se adjuntan, deben cargarse ambas; cada archivo puede ser
JPG, PNG o WebP de hasta 5 MB y queda en el bucket privado
`cooperative-documents`.

Cuando adjunta documentos, la cooperativa declara la fecha de vencimiento de
cada uno o indica que el RUC no vence. La autorización se mantiene cuando esas
fechas son vigentes; las consultas y compras dejan de ofrecer viajes si un
documento cargado vence, y la cooperativa debe actualizar las fechas y volver a
cargar ambos archivos. Esta comprobación valida las fechas declaradas y que los
archivos sigan almacenados: no usa OCR ni certifica que las imágenes sean
auténticas. Una cooperativa sin documentos adjuntos puede publicar viajes y
completar su expediente posteriormente.

Con la cooperativa activa, el panel permite publicar, editar y cancelar viajes,
indicando terminales de origen y destino, fecha y horarios, placa, capacidad,
conductor, precio y observaciones. La hora de llegada anterior a la salida se
interpreta como del día siguiente. Un viaje con ventas, reservas activas o pagos
en revisión no se puede editar ni cancelar. La cancelación conserva el historial.

La capacidad define los asientos numerados del 1 hasta esa cantidad. Cada
pasajero selecciona un asiento antes de iniciar el pago; la base de datos bloquea
la asignación de un asiento mientras exista una reserva activa o un boleto
pagado. Los asientos se liberan al rechazar o cancelar el pago, y se consideran
libres al vencer la reserva. Los números también aparecen en el boleto digital
y el correo.

Mantén también en **Authentication → URL Configuration**:

- Site URL: `https://vamonosya.gueguensedigital.com`
- Redirect URL permitida: `https://vamonosya.gueguensedigital.com/**`

Funciones RPC disponibles:

- `buscar_viajes(origen_id, destino_id, fecha, pasajeros)`: consulta pública.
- `listar_viajes(fecha_desde, limite)`: lista pública de viajes futuros de
  todas las cooperativas activas.
- `listar_asientos_disponibles(p_viaje_id)`: consulta los asientos libres.
- `registrar_cooperativa_verificada(...)`: registra y activa la cooperativa sin
  documentos, o valida las vigencias cuando se adjuntan durante el alta.
- `actualizar_documentos_cooperativa(...)`: renueva los archivos y fechas
  declaradas de una cooperativa existente.
- `guardar_viaje(...)`, `eliminar_viaje(...)` y
  `listar_viajes_cooperativa(...)`: administración autenticada de viajes.
- `generar_viajes_desde_horario(...)`: genera viajes de la cooperativa del
  usuario autenticado.

La autorización automática descrita aquí no reemplaza la revisión de
autenticidad documental que pueda requerir la operación legal de la cooperativa.
RLS y las funciones RPC limitan la administración a la cuenta autenticada de
cada cooperativa.

## Reservas y pago presencial

`crear_reserva_presencial(...)` bloquea atómicamente los asientos y genera un
comprobante consultable mediante número de reserva y clave aleatoria. Solo se
aceptan reservas hasta 30 minutos antes de la salida y una tarea programada
libera las que no fueron pagadas. Cada correo o teléfono puede mantener como
máximo tres reservas activas.

El pasajero puede cancelar una reserva sin pagar desde su enlace. En el portal
privado, `listar_reservas_cooperativa(...)` y
`gestionar_reserva_presencial(...)` permiten confirmar el pago recibido,
cancelar y marcar el abordaje. Las acciones guardan el usuario, nombre y fecha
del operador. La integración con Tilopay y sus Edge Functions fue retirada.
Si las funciones antiguas continúan desplegadas en el proyecto remoto,
elimínalas desde **Supabase Dashboard > Edge Functions** (`crear-pago` y
`retorno-pago`). La migración también revoca sus permisos de base de datos para
que no puedan crear cobros nuevos.

## Entrega del comprobante de reserva

Después de crear una reserva, la aplicación genera el comprobante completo como
PNG, incluido su código QR. Intenta enviarlo automáticamente al correo que dio
el pasajero. Los botones del comprobante permiten reintentar el correo,
descargar la imagen o abrir la hoja de compartir del teléfono para enviarla por
WhatsApp, Mensajes, correo u otra aplicación instalada.

Aplica `20261218000001_reservation_receipt_delivery.sql` y configura los secretos
de la función (el dominio del remitente debe estar verificado en Resend):

```powershell
supabase secrets set RESEND_API_KEY="re_..." RESERVATION_EMAIL_FROM="VamonosYa <reservas@tu-dominio.com>" SITE_URL="https://vamonosya.gueguensedigital.com"
supabase functions deploy enviar-reserva --no-verify-jwt
```

`enviar-reserva` comprueba el número y la clave privada de la reserva, obtiene
el destinatario desde la base de datos y evita envíos duplicados. La clave de
Resend y la clave administrativa de Supabase nunca se exponen al navegador.
El envío automático a un número por SMS o WhatsApp requiere contratar un
proveedor de mensajería; la hoja nativa de compartir no necesita ese proveedor.
