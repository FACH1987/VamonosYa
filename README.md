# VamonosYa

La Terminal de Nicaragua en tu Celular.

## Desarrollo local

Abre `index.html` en un navegador para probar la aplicación.

## Publicación

El sitio se publica en GitHub Pages automáticamente al subir cambios a la rama
`main`. El flujo de publicación solo incluye `index.html`, `styles.css` y
`script.js`.

Dominio configurado: <https://vamonosya.gueguensedigital.com>

Para conectar el dominio en Porkbun, crea este registro DNS:

| Tipo | Host | Respuesta |
| --- | --- | --- |
| CNAME | `vamonosya` | `fach1987.github.io` |

Deja el TTL predeterminado. La propagación DNS puede tardar hasta 24 horas.
Cuando el dominio resuelva y GitHub Pages emita el certificado, activa
**Enforce HTTPS** en la configuración de Pages del repositorio.
