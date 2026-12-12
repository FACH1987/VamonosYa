/* Inicializa una base nueva VamonosYa que ya existe en Azure SQL Database.
   Esquema de 001 y 003. Catálogo de departamentos y destinos de 002.
   Ejecutar el archivo completo en SSMS con la conexión de Azure activa. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

IF COALESCE(CONVERT(INT, SERVERPROPERTY('EngineEdition')), 0) <> 5 OR DB_NAME() <> N'VamonosYa'
    THROW 50200, 'Conecta a la base VamonosYa en Azure SQL Database.', 1;

IF @@TRANCOUNT <> 0
    THROW 50201, 'Abre una ventana de consulta con una nueva conexion.', 1;

IF EXISTS (SELECT 1 FROM sys.objects WHERE is_ms_shipped = 0 AND type IN ('U', 'P', 'V'))
    THROW 50202, 'La base contiene objetos de usuario. Revisa el esquema antes de instalarlo.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.Departamentos (
    DepartamentoId TINYINT NOT NULL CONSTRAINT PK_Departamentos PRIMARY KEY,
    Nombre NVARCHAR(80) NOT NULL CONSTRAINT UQ_Departamentos_Nombre UNIQUE,
    Activo BIT NOT NULL CONSTRAINT DF_Departamentos_Activo DEFAULT (1)
);
    ';

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.Destinos (
    DestinoId INT IDENTITY NOT NULL CONSTRAINT PK_Destinos PRIMARY KEY,
    DepartamentoId TINYINT NOT NULL,
    Nombre NVARCHAR(100) NOT NULL,
    Municipio NVARCHAR(100) NOT NULL,
    Descripcion NVARCHAR(500) NULL,
    Latitud DECIMAL(9,6) NULL,
    Longitud DECIMAL(9,6) NULL,
    ImagenUrl NVARCHAR(500) NULL,
    Activo BIT NOT NULL CONSTRAINT DF_Destinos_Activo DEFAULT (1),
    CreadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Destinos_CreadoEn DEFAULT SYSUTCDATETIME(),
    CONSTRAINT FK_Destinos_Departamentos FOREIGN KEY (DepartamentoId) REFERENCES dbo.Departamentos,
    CONSTRAINT UQ_Destinos_Departamento_Nombre UNIQUE (DepartamentoId, Nombre),
    CONSTRAINT CK_Destinos_Latitud CHECK (Latitud IS NULL OR Latitud BETWEEN -90 AND 90),
    CONSTRAINT CK_Destinos_Longitud CHECK (Longitud IS NULL OR Longitud BETWEEN -180 AND 180)
);
    ';

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.Terminales (
    TerminalId INT IDENTITY NOT NULL CONSTRAINT PK_Terminales PRIMARY KEY,
    DestinoId INT NOT NULL,
    Nombre NVARCHAR(150) NOT NULL,
    Direccion NVARCHAR(300) NULL,
    Latitud DECIMAL(9,6) NULL,
    Longitud DECIMAL(9,6) NULL,
    Activo BIT NOT NULL CONSTRAINT DF_Terminales_Activo DEFAULT (1),
    CONSTRAINT FK_Terminales_Destinos FOREIGN KEY (DestinoId) REFERENCES dbo.Destinos,
    CONSTRAINT UQ_Terminales_Destino_Nombre UNIQUE (DestinoId, Nombre),
    CONSTRAINT CK_Terminales_Latitud CHECK (Latitud IS NULL OR Latitud BETWEEN -90 AND 90),
    CONSTRAINT CK_Terminales_Longitud CHECK (Longitud IS NULL OR Longitud BETWEEN -180 AND 180)
);
    ';

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.Cooperativas (
    CooperativaId INT IDENTITY NOT NULL CONSTRAINT PK_Cooperativas PRIMARY KEY,
    Codigo NVARCHAR(30) NOT NULL CONSTRAINT UQ_Cooperativas_Codigo UNIQUE,
    RazonSocial NVARCHAR(180) NOT NULL,
    NombreComercial NVARCHAR(150) NOT NULL,
    Ruc NVARCHAR(20) NULL,
    NumeroRegistroMTI NVARCHAR(50) NULL,
    Telefono NVARCHAR(30) NOT NULL,
    Correo NVARCHAR(254) NOT NULL CONSTRAINT UQ_Cooperativas_Correo UNIQUE,
    Direccion NVARCHAR(300) NULL,
    LogoUrl NVARCHAR(500) NULL,
    Estado NVARCHAR(20) NOT NULL CONSTRAINT DF_Cooperativas_Estado DEFAULT N''Pendiente'',
    MotivoRevision NVARCHAR(500) NULL,
    CreadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Cooperativas_CreadoEn DEFAULT SYSUTCDATETIME(),
    ActualizadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Cooperativas_ActualizadoEn DEFAULT SYSUTCDATETIME(),
    AprobadoEn DATETIME2(0) NULL,
    VersionFila ROWVERSION NOT NULL,
    CONSTRAINT CK_Cooperativas_Estado CHECK (Estado IN (N''Pendiente'',N''Activa'',N''Suspendida'',N''Rechazada''))
);
    ';

    EXEC sys.sp_executesql N'
CREATE UNIQUE INDEX UX_Cooperativas_Ruc ON dbo.Cooperativas(Ruc) WHERE Ruc IS NOT NULL;
    ';

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.UsuariosCooperativa (
    UsuarioId INT IDENTITY NOT NULL CONSTRAINT PK_UsuariosCooperativa PRIMARY KEY,
    CooperativaId INT NOT NULL,
    NombreCompleto NVARCHAR(150) NOT NULL,
    Correo NVARCHAR(254) NOT NULL CONSTRAINT UQ_UsuariosCooperativa_Correo UNIQUE,
    Telefono NVARCHAR(30) NULL,
    PasswordHash NVARCHAR(255) NOT NULL,
    Rol NVARCHAR(20) NOT NULL CONSTRAINT DF_UsuariosCooperativa_Rol DEFAULT N''Operador'',
    Activo BIT NOT NULL CONSTRAINT DF_UsuariosCooperativa_Activo DEFAULT (1),
    UltimoAccesoEn DATETIME2(0) NULL,
    CreadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_UsuariosCooperativa_CreadoEn DEFAULT SYSUTCDATETIME(),
    ActualizadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_UsuariosCooperativa_ActualizadoEn DEFAULT SYSUTCDATETIME(),
    VersionFila ROWVERSION NOT NULL,
    CONSTRAINT FK_UsuariosCooperativa_Cooperativas FOREIGN KEY (CooperativaId) REFERENCES dbo.Cooperativas,
    CONSTRAINT CK_UsuariosCooperativa_Rol CHECK (Rol IN (N''Administrador'',N''Operador''))
);
    ';

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.Autobuses (
    AutobusId INT IDENTITY NOT NULL CONSTRAINT PK_Autobuses PRIMARY KEY,
    CooperativaId INT NOT NULL,
    NumeroUnidad NVARCHAR(30) NOT NULL,
    Placa NVARCHAR(20) NOT NULL,
    Marca NVARCHAR(60) NULL,
    Modelo NVARCHAR(60) NULL,
    Anio SMALLINT NULL,
    Capacidad TINYINT NOT NULL,
    TipoServicio NVARCHAR(20) NOT NULL CONSTRAINT DF_Autobuses_Tipo DEFAULT N''Ordinario'',
    Estado NVARCHAR(20) NOT NULL CONSTRAINT DF_Autobuses_Estado DEFAULT N''Activo'',
    CreadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Autobuses_CreadoEn DEFAULT SYSUTCDATETIME(),
    ActualizadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Autobuses_ActualizadoEn DEFAULT SYSUTCDATETIME(),
    VersionFila ROWVERSION NOT NULL,
    CONSTRAINT FK_Autobuses_Cooperativas FOREIGN KEY (CooperativaId) REFERENCES dbo.Cooperativas,
    CONSTRAINT UQ_Autobuses_Cooperativa_Unidad UNIQUE (CooperativaId, NumeroUnidad),
    CONSTRAINT UQ_Autobuses_Cooperativa_Placa UNIQUE (CooperativaId, Placa),
    CONSTRAINT UQ_Autobuses_Id_Cooperativa UNIQUE (AutobusId, CooperativaId),
    CONSTRAINT CK_Autobuses_Capacidad CHECK (Capacidad BETWEEN 1 AND 100),
    CONSTRAINT CK_Autobuses_Anio CHECK (Anio IS NULL OR Anio BETWEEN 1950 AND 2100),
    CONSTRAINT CK_Autobuses_Tipo CHECK (TipoServicio IN (N''Ordinario'',N''Expreso'',N''Interlocal'',N''Lujo'')),
    CONSTRAINT CK_Autobuses_Estado CHECK (Estado IN (N''Activo'',N''Mantenimiento'',N''Inactivo''))
);
    ';

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.Rutas (
    RutaId INT IDENTITY NOT NULL CONSTRAINT PK_Rutas PRIMARY KEY,
    CooperativaId INT NOT NULL,
    Codigo NVARCHAR(30) NOT NULL,
    Nombre NVARCHAR(180) NOT NULL,
    TerminalOrigenId INT NOT NULL,
    TerminalDestinoId INT NOT NULL,
    DuracionEstimadaMinutos SMALLINT NOT NULL,
    DistanciaKm DECIMAL(7,2) NULL,
    Descripcion NVARCHAR(500) NULL,
    Activa BIT NOT NULL CONSTRAINT DF_Rutas_Activa DEFAULT (1),
    CreadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Rutas_CreadoEn DEFAULT SYSUTCDATETIME(),
    ActualizadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Rutas_ActualizadoEn DEFAULT SYSUTCDATETIME(),
    VersionFila ROWVERSION NOT NULL,
    CONSTRAINT FK_Rutas_Cooperativas FOREIGN KEY (CooperativaId) REFERENCES dbo.Cooperativas,
    CONSTRAINT FK_Rutas_Origen FOREIGN KEY (TerminalOrigenId) REFERENCES dbo.Terminales,
    CONSTRAINT FK_Rutas_Destino FOREIGN KEY (TerminalDestinoId) REFERENCES dbo.Terminales,
    CONSTRAINT UQ_Rutas_Cooperativa_Codigo UNIQUE (CooperativaId, Codigo),
    CONSTRAINT UQ_Rutas_Id_Cooperativa UNIQUE (RutaId, CooperativaId),
    CONSTRAINT CK_Rutas_Terminales CHECK (TerminalOrigenId <> TerminalDestinoId),
    CONSTRAINT CK_Rutas_Duracion CHECK (DuracionEstimadaMinutos > 0),
    CONSTRAINT CK_Rutas_Distancia CHECK (DistanciaKm IS NULL OR DistanciaKm > 0)
);
    ';

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.RutaParadas (
    RutaParadaId INT IDENTITY NOT NULL CONSTRAINT PK_RutaParadas PRIMARY KEY,
    RutaId INT NOT NULL,
    TerminalId INT NOT NULL,
    Orden SMALLINT NOT NULL,
    MinutosDesdeOrigen SMALLINT NOT NULL,
    PermiteAbordar BIT NOT NULL CONSTRAINT DF_RutaParadas_Abordar DEFAULT (1),
    PermiteDescender BIT NOT NULL CONSTRAINT DF_RutaParadas_Descender DEFAULT (1),
    CONSTRAINT FK_RutaParadas_Rutas FOREIGN KEY (RutaId) REFERENCES dbo.Rutas,
    CONSTRAINT FK_RutaParadas_Terminales FOREIGN KEY (TerminalId) REFERENCES dbo.Terminales,
    CONSTRAINT UQ_RutaParadas_Orden UNIQUE (RutaId, Orden),
    CONSTRAINT UQ_RutaParadas_Terminal UNIQUE (RutaId, TerminalId),
    CONSTRAINT CK_RutaParadas_Orden CHECK (Orden > 0),
    CONSTRAINT CK_RutaParadas_Minutos CHECK (MinutosDesdeOrigen >= 0)
);
    ';

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.Horarios (
    HorarioId INT IDENTITY NOT NULL CONSTRAINT PK_Horarios PRIMARY KEY,
    CooperativaId INT NOT NULL,
    RutaId INT NOT NULL,
    AutobusId INT NOT NULL,
    HoraSalida TIME(0) NOT NULL,
    VigenteDesde DATE NOT NULL,
    VigenteHasta DATE NULL,
    Precio DECIMAL(10,2) NOT NULL,
    Moneda CHAR(3) NOT NULL CONSTRAINT DF_Horarios_Moneda DEFAULT ''NIO'',
    Activo BIT NOT NULL CONSTRAINT DF_Horarios_Activo DEFAULT (1),
    CreadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Horarios_CreadoEn DEFAULT SYSUTCDATETIME(),
    ActualizadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Horarios_ActualizadoEn DEFAULT SYSUTCDATETIME(),
    VersionFila ROWVERSION NOT NULL,
    CONSTRAINT FK_Horarios_Rutas FOREIGN KEY (RutaId, CooperativaId) REFERENCES dbo.Rutas(RutaId, CooperativaId),
    CONSTRAINT FK_Horarios_Autobuses FOREIGN KEY (AutobusId, CooperativaId) REFERENCES dbo.Autobuses(AutobusId, CooperativaId),
    CONSTRAINT UQ_Horarios_Contexto UNIQUE (HorarioId, CooperativaId, RutaId, AutobusId),
    CONSTRAINT CK_Horarios_Vigencia CHECK (VigenteHasta IS NULL OR VigenteHasta >= VigenteDesde),
    CONSTRAINT CK_Horarios_Precio CHECK (Precio >= 0),
    CONSTRAINT CK_Horarios_Moneda CHECK (Moneda IN (''NIO'',''USD''))
);
    ';

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.HorarioDiasSemana (
    HorarioId INT NOT NULL,
    DiaSemana TINYINT NOT NULL,
    CONSTRAINT PK_HorarioDiasSemana PRIMARY KEY (HorarioId, DiaSemana),
    CONSTRAINT FK_HorarioDiasSemana_Horarios FOREIGN KEY (HorarioId) REFERENCES dbo.Horarios ON DELETE CASCADE,
    CONSTRAINT CK_HorarioDiasSemana_Dia CHECK (DiaSemana BETWEEN 1 AND 7)
);
    ';

    EXEC sys.sp_executesql N'
CREATE TABLE dbo.Viajes (
    ViajeId BIGINT IDENTITY NOT NULL CONSTRAINT PK_Viajes PRIMARY KEY,
    CooperativaId INT NOT NULL,
    RutaId INT NOT NULL,
    AutobusId INT NOT NULL,
    HorarioId INT NULL,
    FechaServicio DATE NOT NULL,
    FechaHoraSalida DATETIMEOFFSET(0) NOT NULL,
    FechaHoraLlegadaEstimada DATETIMEOFFSET(0) NOT NULL,
    Precio DECIMAL(10,2) NOT NULL,
    Moneda CHAR(3) NOT NULL CONSTRAINT DF_Viajes_Moneda DEFAULT ''NIO'',
    CuposDisponibles TINYINT NOT NULL,
    Estado NVARCHAR(20) NOT NULL CONSTRAINT DF_Viajes_Estado DEFAULT N''Borrador'',
    PublicadoEn DATETIME2(0) NULL,
    CreadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Viajes_CreadoEn DEFAULT SYSUTCDATETIME(),
    ActualizadoEn DATETIME2(0) NOT NULL CONSTRAINT DF_Viajes_ActualizadoEn DEFAULT SYSUTCDATETIME(),
    VersionFila ROWVERSION NOT NULL,
    CONSTRAINT FK_Viajes_Cooperativas FOREIGN KEY (CooperativaId) REFERENCES dbo.Cooperativas,
    CONSTRAINT FK_Viajes_Rutas FOREIGN KEY (RutaId, CooperativaId) REFERENCES dbo.Rutas(RutaId, CooperativaId),
    CONSTRAINT FK_Viajes_Autobuses FOREIGN KEY (AutobusId, CooperativaId) REFERENCES dbo.Autobuses(AutobusId, CooperativaId),
    CONSTRAINT FK_Viajes_Horarios FOREIGN KEY (HorarioId, CooperativaId, RutaId, AutobusId)
        REFERENCES dbo.Horarios(HorarioId, CooperativaId, RutaId, AutobusId),
    CONSTRAINT CK_Viajes_Fechas CHECK (FechaHoraLlegadaEstimada > FechaHoraSalida),
    CONSTRAINT CK_Viajes_Precio CHECK (Precio >= 0),
    CONSTRAINT CK_Viajes_Cupos CHECK (CuposDisponibles BETWEEN 0 AND 100),
    CONSTRAINT CK_Viajes_Moneda CHECK (Moneda IN (''NIO'',''USD'')),
    CONSTRAINT CK_Viajes_Estado CHECK (Estado IN (N''Borrador'',N''Publicado'',N''EnRuta'',N''Finalizado'',N''Cancelado'')),
    CONSTRAINT CK_Viajes_Publicacion CHECK (
       (Estado = N''Borrador'' AND PublicadoEn IS NULL) OR
       (Estado <> N''Borrador'' AND PublicadoEn IS NOT NULL)
    )
);
    ';

    EXEC sys.sp_executesql N'
CREATE UNIQUE INDEX UX_Viajes_Horario_Fecha ON dbo.Viajes(HorarioId, FechaServicio) WHERE HorarioId IS NOT NULL;
CREATE INDEX IX_Destinos_Nombre_Activo ON dbo.Destinos(Nombre, Activo) INCLUDE (DestinoId, Municipio);
CREATE INDEX IX_Terminales_Destino_Activo ON dbo.Terminales(DestinoId, Activo) INCLUDE (TerminalId, Nombre);
CREATE INDEX IX_Rutas_Terminales_Activa ON dbo.Rutas(TerminalOrigenId, TerminalDestinoId, Activa)
    INCLUDE (RutaId, CooperativaId, Nombre, DuracionEstimadaMinutos);
CREATE INDEX IX_Viajes_Busqueda ON dbo.Viajes(FechaServicio, Estado, RutaId)
    INCLUDE (CooperativaId, FechaHoraSalida, FechaHoraLlegadaEstimada, Precio, Moneda, CuposDisponibles);
CREATE INDEX IX_Viajes_Cooperativa_Fecha ON dbo.Viajes(CooperativaId, FechaServicio, Estado)
    INCLUDE (RutaId, AutobusId, FechaHoraSalida, CuposDisponibles);
    ';

    EXEC sys.sp_executesql N'
CREATE OR ALTER VIEW dbo.vw_ViajesPublicados AS
SELECT v.ViajeId, v.FechaServicio, v.FechaHoraSalida, v.FechaHoraLlegadaEstimada,
       v.Precio, v.Moneda, v.CuposDisponibles,
       c.CooperativaId, c.NombreComercial AS Cooperativa,
       r.RutaId, r.Nombre AS Ruta,
       ori.DestinoId AS OrigenId, ori.Nombre AS Origen, tor.Nombre AS TerminalOrigen,
       des.DestinoId, des.Nombre AS Destino, tde.Nombre AS TerminalDestino,
       a.AutobusId, a.NumeroUnidad, a.TipoServicio
FROM dbo.Viajes v
JOIN dbo.Cooperativas c ON c.CooperativaId = v.CooperativaId
JOIN dbo.Rutas r ON r.RutaId = v.RutaId
JOIN dbo.Terminales tor ON tor.TerminalId = r.TerminalOrigenId
JOIN dbo.Destinos ori ON ori.DestinoId = tor.DestinoId
JOIN dbo.Terminales tde ON tde.TerminalId = r.TerminalDestinoId
JOIN dbo.Destinos des ON des.DestinoId = tde.DestinoId
JOIN dbo.Autobuses a ON a.AutobusId = v.AutobusId
WHERE v.Estado = N''Publicado'' AND c.Estado = N''Activa'' AND r.Activa = 1
  AND ori.Activo = 1 AND des.Activo = 1;
    ';

    EXEC sys.sp_executesql N'
CREATE OR ALTER PROCEDURE dbo.sp_BuscarViajes
    @OrigenId INT, @DestinoId INT, @Fecha DATE, @Pasajeros TINYINT = 1
AS
BEGIN
    SET NOCOUNT ON;
    IF @OrigenId = @DestinoId THROW 50001, ''El origen y el destino deben ser diferentes.'', 1;
    IF @Pasajeros NOT BETWEEN 1 AND 100 THROW 50002, ''Pasajeros debe estar entre 1 y 100.'', 1;
    SELECT * FROM dbo.vw_ViajesPublicados
    WHERE OrigenId=@OrigenId AND DestinoId=@DestinoId AND FechaServicio=@Fecha
      AND CuposDisponibles>=@Pasajeros
    ORDER BY FechaHoraSalida, Precio;
END;
    ';

    EXEC sys.sp_executesql N'
CREATE OR ALTER PROCEDURE dbo.sp_PublicarViaje @ViajeId BIGINT, @CooperativaId INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON; BEGIN TRANSACTION;
    IF NOT EXISTS (
        SELECT 1 FROM dbo.Viajes v WITH (UPDLOCK,HOLDLOCK)
        JOIN dbo.Cooperativas c ON c.CooperativaId=v.CooperativaId
        JOIN dbo.Rutas r ON r.RutaId=v.RutaId
        JOIN dbo.Autobuses a ON a.AutobusId=v.AutobusId
        WHERE v.ViajeId=@ViajeId AND v.CooperativaId=@CooperativaId
          AND v.Estado=N''Borrador'' AND c.Estado=N''Activa'' AND r.Activa=1
          AND a.Estado=N''Activo'' AND v.CuposDisponibles<=a.Capacidad
    ) BEGIN
        ROLLBACK;
        THROW 50003, ''El viaje no existe o no cumple los requisitos para publicarse.'', 1;
    END;
    UPDATE dbo.Viajes SET Estado=N''Publicado'', PublicadoEn=SYSUTCDATETIME(),
        ActualizadoEn=SYSUTCDATETIME() WHERE ViajeId=@ViajeId;
    COMMIT;
    SELECT ViajeId, Estado, PublicadoEn FROM dbo.Viajes WHERE ViajeId=@ViajeId;
END;
    ';

    EXEC sys.sp_executesql N'
CREATE OR ALTER PROCEDURE dbo.sp_GenerarViajesDesdeHorario
    @HorarioId INT, @FechaDesde DATE, @FechaHasta DATE, @Publicar BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @FechaHasta < @FechaDesde THROW 50004, ''Rango de fechas invalido.'', 1;
    IF DATEDIFF(DAY,@FechaDesde,@FechaHasta)>366 THROW 50005, ''Maximo 367 dias por ejecucion.'', 1;
    DECLARE @Coop INT,@Ruta INT,@Bus INT,@Hora TIME(0),@Inicio DATE,@Fin DATE,
            @Precio DECIMAL(10,2),@Moneda CHAR(3),@Duracion SMALLINT,@Capacidad TINYINT;
    SELECT @Coop=h.CooperativaId,@Ruta=h.RutaId,@Bus=h.AutobusId,@Hora=h.HoraSalida,
           @Inicio=h.VigenteDesde,@Fin=h.VigenteHasta,@Precio=h.Precio,@Moneda=h.Moneda,
           @Duracion=r.DuracionEstimadaMinutos,@Capacidad=a.Capacidad
    FROM dbo.Horarios h JOIN dbo.Cooperativas c ON c.CooperativaId=h.CooperativaId
    JOIN dbo.Rutas r ON r.RutaId=h.RutaId JOIN dbo.Autobuses a ON a.AutobusId=h.AutobusId
    WHERE h.HorarioId=@HorarioId AND h.Activo=1 AND c.Estado=N''Activa''
      AND r.Activa=1 AND a.Estado=N''Activo'';
    IF @Coop IS NULL THROW 50006, ''Horario inexistente o inactivo.'', 1;

    DECLARE @Creados TABLE (ViajeId BIGINT);
    ;WITH Fechas AS (
        SELECT @FechaDesde Fecha UNION ALL SELECT DATEADD(DAY,1,Fecha) FROM Fechas WHERE Fecha<@FechaHasta
    ), Valid as (
        SELECT f.Fecha, CAST(CONCAT(CONVERT(CHAR(10),f.Fecha,23),''T'',CONVERT(CHAR(8),@Hora,108)) AS DATETIME2(0))
               AT TIME ZONE ''Central America Standard Time'' Salida
        FROM Fechas f WHERE f.Fecha>=@Inicio AND (@Fin IS NULL OR f.Fecha<=@Fin)
          AND EXISTS (SELECT 1 FROM dbo.HorarioDiasSemana d WHERE d.HorarioId=@HorarioId
              AND d.DiaSemana=(DATEDIFF(DAY,CONVERT(DATE,''19000101'',112),f.Fecha)%7)+1)
    )
    INSERT dbo.Viajes(CooperativaId,RutaId,AutobusId,HorarioId,FechaServicio,
        FechaHoraSalida,FechaHoraLlegadaEstimada,Precio,Moneda,CuposDisponibles,Estado,PublicadoEn)
    OUTPUT inserted.ViajeId INTO @Creados
    SELECT @Coop,@Ruta,@Bus,@HorarioId,v.Fecha,v.Salida,DATEADD(MINUTE,@Duracion,v.Salida),
           @Precio,@Moneda,@Capacidad,CASE WHEN @Publicar=1 THEN N''Publicado'' ELSE N''Borrador'' END,
           CASE WHEN @Publicar=1 THEN SYSUTCDATETIME() ELSE NULL END
    FROM Valid v WHERE NOT EXISTS (SELECT 1 FROM dbo.Viajes x WITH (UPDLOCK,HOLDLOCK)
        WHERE x.HorarioId=@HorarioId AND x.FechaServicio=v.Fecha)
    OPTION (MAXRECURSION 367);
    SELECT v.* FROM dbo.Viajes v JOIN @Creados c ON c.ViajeId=v.ViajeId ORDER BY v.FechaHoraSalida;
END;
    ';

    EXEC sys.sp_executesql N'
IF OBJECT_ID(N''dbo.SesionesCooperativa'', N''U'') IS NULL
BEGIN
    CREATE TABLE dbo.SesionesCooperativa (
        TokenHash CHAR(64) NOT NULL CONSTRAINT PK_SesionesCooperativa PRIMARY KEY,
        UsuarioId INT NOT NULL CONSTRAINT FK_SesionesCooperativa_Usuarios
            REFERENCES dbo.UsuariosCooperativa(UsuarioId),
        ExpiraEn DATETIME2(0) NOT NULL
    );
    CREATE INDEX IX_SesionesCooperativa_ExpiraEn ON dbo.SesionesCooperativa(ExpiraEn);
END;
    ';

    EXEC sys.sp_executesql N'
CREATE OR ALTER PROCEDURE dbo.sp_RegistrarCooperativa
    @Codigo NVARCHAR(30),
    @RazonSocial NVARCHAR(180),
    @NombreComercial NVARCHAR(150),
    @Ruc NVARCHAR(20),
    @Telefono NVARCHAR(30),
    @NombreResponsable NVARCHAR(150),
    @Correo NVARCHAR(254),
    @PasswordHash NVARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET ARITHABORT ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET NUMERIC_ROUNDABORT OFF;

    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT dbo.Cooperativas (Codigo, RazonSocial, NombreComercial, Ruc, Telefono, Correo)
        VALUES (@Codigo, @RazonSocial, @NombreComercial, @Ruc, @Telefono, @Correo);

        INSERT dbo.UsuariosCooperativa (CooperativaId, NombreCompleto, Correo, PasswordHash, Rol)
        VALUES (CONVERT(INT, SCOPE_IDENTITY()), @NombreResponsable, @Correo, @PasswordHash, N''Administrador'');

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        IF ERROR_NUMBER() IN (2601, 2627)
            THROW 50100, ''El correo o RUC ya esta registrado.'', 1;
        THROW;
    END CATCH;
END;
    ';

    EXEC sys.sp_executesql N'
INSERT dbo.Departamentos(DepartamentoId,Nombre)
SELECT v.Id,v.Nombre FROM (VALUES
 (1,N''Boaco''),(2,N''Carazo''),(3,N''Chinandega''),(4,N''Chontales''),(5,N''Estelí''),
 (6,N''Granada''),(7,N''Jinotega''),(8,N''León''),(9,N''Madriz''),(10,N''Managua''),
 (11,N''Masaya''),(12,N''Matagalpa''),(13,N''Nueva Segovia''),(14,N''Río San Juan''),
 (15,N''Rivas''),(16,N''Región Autónoma de la Costa Caribe Norte''),
 (17,N''Región Autónoma de la Costa Caribe Sur'')) v(Id,Nombre)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Departamentos d WHERE d.DepartamentoId=v.Id OR d.Nombre=v.Nombre);

INSERT dbo.Destinos(DepartamentoId,Nombre,Municipio,Latitud,Longitud,ImagenUrl)
SELECT v.Dep,v.Nombre,v.Municipio,v.Lat,v.Lon,v.Imagen FROM (VALUES
 (10,N''Managua'',N''Managua'',CAST(12.114993 AS DECIMAL(9,6)),CAST(-86.236174 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (8,N''León'',N''León'',CAST(12.435557 AS DECIMAL(9,6)),CAST(-86.879436 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (6,N''Granada'',N''Granada'',CAST(11.929880 AS DECIMAL(9,6)),CAST(-85.956020 AS DECIMAL(9,6)),N''./assets/destinos/granada.jpg''),
 (11,N''Masaya'',N''Masaya'',CAST(11.974440 AS DECIMAL(9,6)),CAST(-86.094170 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (12,N''Matagalpa'',N''Matagalpa'',CAST(12.925590 AS DECIMAL(9,6)),CAST(-85.917470 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (5,N''Estelí'',N''Estelí'',CAST(13.091850 AS DECIMAL(9,6)),CAST(-86.353840 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (15,N''San Juan del Sur'',N''San Juan del Sur'',CAST(11.252920 AS DECIMAL(9,6)),CAST(-85.870490 AS DECIMAL(9,6)),N''./assets/destinos/san-juan-del-sur.jpg''),
 (15,N''Rivas'',N''Rivas'',CAST(11.437160 AS DECIMAL(9,6)),CAST(-85.826320 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (15,N''Ometepe'',N''Altagracia'',CAST(11.538000 AS DECIMAL(9,6)),CAST(-85.622000 AS DECIMAL(9,6)),N''./assets/destinos/ometepe.jpg''),
 (3,N''Chinandega'',N''Chinandega'',CAST(12.629370 AS DECIMAL(9,6)),CAST(-87.131050 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (9,N''Somoto'',N''Somoto'',CAST(13.480820 AS DECIMAL(9,6)),CAST(-86.582080 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500))),
 (17,N''Bluefields'',N''Bluefields'',CAST(12.013660 AS DECIMAL(9,6)),CAST(-83.763530 AS DECIMAL(9,6)),CAST(NULL AS NVARCHAR(500)))
) v(Dep,Nombre,Municipio,Lat,Lon,Imagen)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Destinos d WHERE d.DepartamentoId=v.Dep AND d.Nombre=v.Nombre);
    ';

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

EXEC sys.sp_executesql N'
    SELECT DB_NAME() AS Base,
           (SELECT COUNT(*) FROM sys.tables WHERE schema_id = SCHEMA_ID(N''dbo'')) AS Tablas,
           (SELECT COUNT(*) FROM sys.procedures WHERE schema_id = SCHEMA_ID(N''dbo'')) AS Procedimientos,
           (SELECT COUNT(*) FROM dbo.Departamentos) AS Departamentos,
           (SELECT COUNT(*) FROM dbo.Destinos) AS Destinos,
           (SELECT COUNT(*) FROM dbo.Cooperativas) AS Cooperativas,
           (SELECT COUNT(*) FROM dbo.Viajes) AS Viajes;
';
