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

Para completar el alta, una cooperativa debe indicar su RUC y departamento, y
adjuntar fotografías del documento del RUC y del permiso municipal. Los archivos
se almacenan en un bucket privado de Supabase Storage.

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

Para conectar el dominio en Porkbun, crea este registro DNS:

| Tipo | Host | Respuesta |
| --- | --- | --- |
| CNAME | `vamonosya` | `fach1987.github.io` |

Deja el TTL predeterminado. La propagación DNS puede tardar hasta 24 horas.
Cuando el dominio resuelva y GitHub Pages emita el certificado, activa
**Enforce HTTPS** en la configuración de Pages del repositorio.
