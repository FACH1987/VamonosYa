# Base de datos de VamonosYa

Modelo inicial de SQL Server para registrar cooperativas y administrar usuarios, flota, destinos, terminales, rutas, horarios recurrentes y viajes publicados.

## Instalación

Requiere SQL Server 2019 o posterior y SQL Server Management Studio o `sqlcmd`. Ejecuta, en orden:

1. `001_create_database.sql`: crea la base `VamonosYa`, las tablas, relaciones, índices, la vista pública y los procedimientos.
2. `002_seed_demo.sql`: carga destinos nicaragüenses y una cooperativa ficticia con viajes para los próximos 14 días. Úsalo en desarrollo.
3. `003_cooperative_accounts.sql`: instala el registro de cuentas y la tabla de sesiones. Puedes aplicar este script directamente a una base `VamonosYa` existente.

Ejemplo para SQL Server Express con autenticación de Windows:

```powershell
sqlcmd -S ".\SQLEXPRESS" -E -C -b -f 65001 -i ".\database\001_create_database.sql"
sqlcmd -S ".\SQLEXPRESS" -E -C -b -f 65001 -i ".\database\002_seed_demo.sql"
sqlcmd -S ".\SQLEXPRESS" -E -C -b -f 65001 -i ".\database\003_cooperative_accounts.sql"
```

La opción `-C` confía en el certificado que presenta la instancia local. En servidores remotos usa un certificado de confianza.

## Modelo

```text
Cooperativas ─┬─ UsuariosCooperativa
              ├─ Autobuses
              └─ Rutas ── RutaParadas ── Terminales ── Destinos
                   │
                   └─ Horarios ── HorarioDiasSemana
                         │
                         └─ Viajes
```

- `HorarioDiasSemana` usa `1 = lunes` y `7 = domingo`.
- `Horarios` contiene la programación recurrente; `Viajes` contiene cada salida fechada.
- Solo los viajes con estado `Publicado` de cooperativas activas aparecen en `vw_ViajesPublicados`.
- Los horarios operativos usan la zona de Nicaragua (`Central America Standard Time`); la auditoría usa UTC.
- `ROWVERSION` permitirá que la futura API detecte ediciones simultáneas.

## Uso

```sql
-- Catálogo para los selectores de origen y destino
SELECT DestinoId, Nombre FROM dbo.Destinos WHERE Activo=1 ORDER BY Nombre;

-- Consulta usada por el buscador
EXEC dbo.sp_BuscarViajes @OrigenId=1, @DestinoId=2,
     @Fecha='2026-12-15', @Pasajeros=2;

-- Crear salidas concretas a partir de una programación semanal
EXEC dbo.sp_GenerarViajesDesdeHorario @HorarioId=1,
     @FechaDesde='2026-12-15', @FechaHasta='2026-12-31', @Publicar=0;

-- Publicar un viaje en borrador
EXEC dbo.sp_PublicarViaje @ViajeId=1, @CooperativaId=1;
```

## Seguridad e integración

El botón **Cooperativas** abre el registro y el panel de viajes publicados. Cada registro crea una cooperativa pendiente y su primer administrador. Una persona con acceso administrativo a SQL Server puede revisar el registro y cambiar su estado a `Activa`. El panel usa la cuenta autenticada de la app para identificar al propietario de los viajes.

La API guarda un hash scrypt en `PasswordHash` y guarda solo el hash de cada sesión. La cookie de sesión dura ocho horas. Si alojas la API detrás de HTTPS, configura `VAMONOSYA_ORIGIN` con el origen público y conserva ese encabezado `Host` en el proxy para que la cookie se emita con el atributo `Secure`.

En producción usa una cuenta SQL con permisos mínimos, no `sa`, y guarda la cadena de conexión en variables de entorno o un gestor de secretos. Nunca debe aparecer en `script.js` ni en GitHub Pages.
