# VamonosYa

La Terminal de Nicaragua en tu Celular.

## Desarrollo local

Para usar el buscador con SQL Server, sigue la preparación de la base y ejecuta estos comandos desde la raíz del proyecto en Windows.

```powershell
npm.cmd ci
npm.cmd start
```

Abre <http://127.0.0.1:3000>. El servidor local usa Node.js 22 o posterior, ODBC Driver 18 y autenticación de Windows contra `.\SQLEXPRESS`. GitHub Pages sirve la versión estática. El buscador en el sitio público requiere alojar la API.

## Base de datos

Los scripts de SQL Server y su guía de instalación están en [`database`](./database/README.md). El modelo cubre cooperativas, usuarios, autobuses, destinos, terminales, rutas, horarios y viajes publicados.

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
