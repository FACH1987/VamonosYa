# VamonosYa

La Terminal de Nicaragua en tu Celular.

## Desarrollo local

Abre `index.html` en un navegador para probar la aplicación. El proyecto es un sitio
estático y no requiere instalar dependencias ni configurar un servidor.

## Base de datos

El esquema de Supabase/PostgreSQL está versionado en [`supabase`](./supabase/README.md).
Incluye el catálogo de destinos, cooperativas, flota, rutas, horarios, viajes,
Supabase Auth y políticas RLS para aislar los datos de cada cooperativa.

Los pasajeros tienen acceso libre, sin registro, a la búsqueda y al listado de
todos los viajes publicados por cooperativas activas. Solamente las cooperativas
se registran e inician sesión mediante su correo y una contraseña.

La compra de boletos usa una reserva atómica de cupos durante 15 minutos. El
pasajero indica nombre, correo, teléfono con código de país, cantidad y moneda
NIO o USD. La tarjeta se captura únicamente en la página alojada de Tilopay; la
aplicación nunca recibe ni almacena el número de tarjeta. El boleto se emite
solamente después de consultar y confirmar la transacción desde una Edge
Function. Incluye QR verificable, descarga PNG, impresión/PDF y enlace para
compartir. El envío por correo se realiza con Resend; Twilio y WhatsApp no forman
parte de esta integración.

Para completar el alta, una cooperativa debe indicar su RUC y departamento. Las
fotografías del documento del RUC y del permiso municipal son opcionales durante
el registro y pueden agregarse después; si se adjuntan, deben cargarse ambas con
sus vigencias. Los archivos se almacenan en un bucket privado de Supabase Storage.

El portal de operadores admite varias sesiones de cooperativas en un mismo
navegador. Cada cooperativa conserva una cuenta y un correo independientes, y el
selector de cooperativa activa cambia el cliente autenticado sin cerrar las demás
sesiones. El acceso exclusivo para operadores está en `operadores.html`; la vista
pública de pasajeros no muestra controles de cooperativas.

La interfaz usa `supabase-config.js` con la URL del proyecto y su publishable key.
Esta clave es pública por diseño; el acceso real está limitado por las políticas
RLS. Nunca agregues una secret key o la clave `service_role` al repositorio.

## Instalar la app

En un navegador compatible, usa el botón **Instalar app**. En iPhone o iPad,
abre la página en Safari y selecciona **Compartir > Añadir a pantalla de inicio**.
La instalación requiere conexión HTTPS.

## Publicación

El sitio se publica en GitHub Pages automáticamente al subir cambios a la rama
`main`. El flujo de publicación incluye los archivos de la app, el manifiesto PWA,
el service worker y los iconos de instalación.

Dominio configurado: <https://vamonosya.gueguensedigital.com>

Portal privado para cooperativas:
<https://vamonosya.gueguensedigital.com/operadores.html>

Para conectar el dominio en Porkbun, crea este registro DNS:

| Tipo | Host | Respuesta |
| --- | --- | --- |
| CNAME | `vamonosya` | `fach1987.github.io` |

Deja el TTL predeterminado. La propagación DNS puede tardar hasta 24 horas.
Cuando el dominio resuelva y GitHub Pages emita el certificado, activa
**Enforce HTTPS** en la configuración de Pages del repositorio.
