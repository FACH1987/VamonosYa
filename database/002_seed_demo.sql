/* Catalogos iniciales y datos ficticios para desarrollo.
   Ejecutar despues de 001_create_database.sql. */
USE [VamonosYa];
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
GO
BEGIN TRANSACTION;

INSERT dbo.Departamentos(DepartamentoId,Nombre)
SELECT v.Id,v.Nombre FROM (VALUES
 (1,N'Boaco'),(2,N'Carazo'),(3,N'Chinandega'),(4,N'Chontales'),(5,N'Estelí'),
 (6,N'Granada'),(7,N'Jinotega'),(8,N'León'),(9,N'Madriz'),(10,N'Managua'),
 (11,N'Masaya'),(12,N'Matagalpa'),(13,N'Nueva Segovia'),(14,N'Río San Juan'),
 (15,N'Rivas'),(16,N'Región Autónoma de la Costa Caribe Norte'),
 (17,N'Región Autónoma de la Costa Caribe Sur')) v(Id,Nombre)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Departamentos d WHERE d.DepartamentoId=v.Id OR d.Nombre=v.Nombre);

INSERT dbo.Destinos(DepartamentoId,Nombre,Municipio,Latitud,Longitud,ImagenUrl)
SELECT v.Dep,v.Nombre,v.Municipio,v.Lat,v.Lon,v.Imagen FROM (VALUES
 (10,N'Managua',N'Managua',CAST(12.114993 AS DECIMAL(9,6)),CAST(-86.236174 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (8,N'León',N'León',CAST(12.435557 AS DECIMAL(9,6)),CAST(-86.879436 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (6,N'Granada',N'Granada',CAST(11.929880 AS DECIMAL(9,6)),CAST(-85.956020 AS DECIMAL(9,6)),N'./assets/destinos/granada.jpg'),
 (11,N'Masaya',N'Masaya',CAST(11.974440 AS DECIMAL(9,6)),CAST(-86.094170 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (12,N'Matagalpa',N'Matagalpa',CAST(12.925590 AS DECIMAL(9,6)),CAST(-85.917470 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (5,N'Estelí',N'Estelí',CAST(13.091850 AS DECIMAL(9,6)),CAST(-86.353840 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (15,N'San Juan del Sur',N'San Juan del Sur',CAST(11.252920 AS DECIMAL(9,6)),CAST(-85.870490 AS DECIMAL(9,6)),N'./assets/destinos/san-juan-del-sur.jpg'),
 (15,N'Rivas',N'Rivas',CAST(11.437160 AS DECIMAL(9,6)),CAST(-85.826320 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (15,N'Ometepe',N'Altagracia',CAST(11.538000 AS DECIMAL(9,6)),CAST(-85.622000 AS DECIMAL(9,6)),N'./assets/destinos/ometepe.jpg'),
 (3,N'Chinandega',N'Chinandega',CAST(12.629370 AS DECIMAL(9,6)),CAST(-87.131050 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (9,N'Somoto',N'Somoto',CAST(13.480820 AS DECIMAL(9,6)),CAST(-86.582080 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (17,N'Bluefields',N'Bluefields',CAST(12.013660 AS DECIMAL(9,6)),CAST(-83.763530 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500)))
) v(Dep,Nombre,Municipio,Lat,Lon,Imagen)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Destinos d WHERE d.DepartamentoId=v.Dep AND d.Nombre=v.Nombre);

INSERT dbo.Terminales(DestinoId,Nombre,Direccion)
SELECT d.DestinoId,CONCAT(N'Terminal de ',d.Nombre),N'Dirección pendiente de confirmar'
FROM dbo.Destinos d
WHERE NOT EXISTS (SELECT 1 FROM dbo.Terminales t WHERE t.DestinoId=d.DestinoId
 AND t.Nombre=CONCAT(N'Terminal de ',d.Nombre));

IF NOT EXISTS (SELECT 1 FROM dbo.Cooperativas WHERE Codigo=N'DEMO-001')
 INSERT dbo.Cooperativas(Codigo,RazonSocial,NombreComercial,Telefono,Correo,Direccion,Estado,AprobadoEn)
 VALUES(N'DEMO-001',N'Cooperativa Demostrativa de Transporte R.L.',N'Transporte Demo',
 N'+505 2222-0000',N'demo@vamonosya.local',N'Managua, Nicaragua',N'Activa',SYSUTCDATETIME());

DECLARE @Coop INT=(SELECT CooperativaId FROM dbo.Cooperativas WHERE Codigo=N'DEMO-001');
INSERT dbo.Autobuses(CooperativaId,NumeroUnidad,Placa,Marca,Modelo,Anio,Capacidad,TipoServicio)
SELECT @Coop,v.Unidad,v.Placa,v.Marca,v.Modelo,v.Anio,v.Capacidad,v.Tipo FROM (VALUES
 (N'DEMO-01',N'DEMO-001',N'Yutong',N'ZK6107',CAST(2022 AS SMALLINT),CAST(50 AS TINYINT),N'Expreso'),
 (N'DEMO-02',N'DEMO-002',N'King Long',N'XMQ',CAST(2021 AS SMALLINT),CAST(45 AS TINYINT),N'Interlocal'),
 (N'DEMO-03',N'DEMO-003',N'Yutong',N'ZK6107',CAST(2023 AS SMALLINT),CAST(50 AS TINYINT),N'Expreso')
) v(Unidad,Placa,Marca,Modelo,Anio,Capacidad,Tipo)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Autobuses a WHERE a.CooperativaId=@Coop AND a.NumeroUnidad=v.Unidad);

DECLARE @Mga INT=(SELECT TOP(1)t.TerminalId FROM dbo.Terminales t JOIN dbo.Destinos d
 ON d.DestinoId=t.DestinoId WHERE d.Nombre=N'Managua' ORDER BY t.TerminalId);
INSERT dbo.Rutas(CooperativaId,Codigo,Nombre,TerminalOrigenId,TerminalDestinoId,DuracionEstimadaMinutos,DistanciaKm)
SELECT @Coop,v.Codigo,v.Ruta,@Mga,t.TerminalId,v.Duracion,v.Km FROM (VALUES
 (N'DEMO-MGA-LEO',N'Managua - León',N'León',CAST(105 AS SMALLINT),CAST(93 AS DECIMAL(7,2))),
 (N'DEMO-MGA-GRA',N'Managua - Granada',N'Granada',CAST(75 AS SMALLINT),CAST(46 AS DECIMAL(7,2))),
 (N'DEMO-MGA-SJDS',N'Managua - San Juan del Sur',N'San Juan del Sur',CAST(150 AS SMALLINT),CAST(140 AS DECIMAL(7,2)))
) v(Codigo,Ruta,Destino,Duracion,Km)
JOIN dbo.Destinos d ON d.Nombre=v.Destino JOIN dbo.Terminales t ON t.DestinoId=d.DestinoId
WHERE NOT EXISTS (SELECT 1 FROM dbo.Rutas r WHERE r.CooperativaId=@Coop AND r.Codigo=v.Codigo);

INSERT dbo.RutaParadas(RutaId,TerminalId,Orden,MinutosDesdeOrigen)
SELECT r.RutaId,r.TerminalOrigenId,1,0 FROM dbo.Rutas r WHERE r.CooperativaId=@Coop AND r.Codigo LIKE N'DEMO-%'
AND NOT EXISTS(SELECT 1 FROM dbo.RutaParadas p WHERE p.RutaId=r.RutaId AND p.TerminalId=r.TerminalOrigenId);
INSERT dbo.RutaParadas(RutaId,TerminalId,Orden,MinutosDesdeOrigen)
SELECT r.RutaId,r.TerminalDestinoId,2,r.DuracionEstimadaMinutos FROM dbo.Rutas r
WHERE r.CooperativaId=@Coop AND r.Codigo LIKE N'DEMO-%'
AND NOT EXISTS(SELECT 1 FROM dbo.RutaParadas p WHERE p.RutaId=r.RutaId AND p.TerminalId=r.TerminalDestinoId);

DECLARE @VigenteDesde DATE=CONVERT(DATE,'20260101',112);
INSERT dbo.Horarios(CooperativaId,RutaId,AutobusId,HoraSalida,VigenteDesde,Precio,Moneda)
SELECT @Coop,r.RutaId,a.AutobusId,v.Hora,@VigenteDesde,v.Precio,'NIO' FROM (VALUES
 (N'DEMO-MGA-LEO',N'DEMO-01',CAST('06:30' AS TIME(0)),CAST(80 AS DECIMAL(10,2))),
 (N'DEMO-MGA-GRA',N'DEMO-02',CAST('07:00' AS TIME(0)),CAST(50 AS DECIMAL(10,2))),
 (N'DEMO-MGA-SJDS',N'DEMO-03',CAST('05:30' AS TIME(0)),CAST(120 AS DECIMAL(10,2)))
) v(Ruta,Unidad,Hora,Precio)
JOIN dbo.Rutas r ON r.CooperativaId=@Coop AND r.Codigo=v.Ruta
JOIN dbo.Autobuses a ON a.CooperativaId=@Coop AND a.NumeroUnidad=v.Unidad
WHERE NOT EXISTS(SELECT 1 FROM dbo.Horarios h WHERE h.RutaId=r.RutaId AND h.AutobusId=a.AutobusId
 AND h.HoraSalida=v.Hora AND h.VigenteDesde=@VigenteDesde);

INSERT dbo.HorarioDiasSemana(HorarioId,DiaSemana)
SELECT h.HorarioId,d.Dia FROM dbo.Horarios h CROSS JOIN (VALUES(1),(2),(3),(4),(5),(6),(7)) d(Dia)
JOIN dbo.Rutas r ON r.RutaId=h.RutaId WHERE h.CooperativaId=@Coop AND r.Codigo LIKE N'DEMO-%'
AND NOT EXISTS(SELECT 1 FROM dbo.HorarioDiasSemana x WHERE x.HorarioId=h.HorarioId AND x.DiaSemana=d.Dia);
COMMIT;
GO

DECLARE @Hoy DATE=CONVERT(DATE,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'Central America Standard Time'),@Horario INT;
DECLARE @Hasta DATE=DATEADD(DAY,13,@Hoy);
DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT h.HorarioId FROM dbo.Horarios h
JOIN dbo.Cooperativas co ON co.CooperativaId=h.CooperativaId
JOIN dbo.Rutas r ON r.RutaId=h.RutaId WHERE co.Codigo=N'DEMO-001' AND r.Codigo LIKE N'DEMO-%';
OPEN c; FETCH NEXT FROM c INTO @Horario;
WHILE @@FETCH_STATUS=0 BEGIN
 EXEC dbo.sp_GenerarViajesDesdeHorario @Horario,@Hoy,@Hasta,1;
 FETCH NEXT FROM c INTO @Horario;
END
CLOSE c; DEALLOCATE c;
GO
PRINT N'Catalogos y datos demostrativos cargados correctamente.';
GO
