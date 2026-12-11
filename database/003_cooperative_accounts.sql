USE [VamonosYa];
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF OBJECT_ID(N'dbo.SesionesCooperativa', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.SesionesCooperativa (
        TokenHash CHAR(64) NOT NULL CONSTRAINT PK_SesionesCooperativa PRIMARY KEY,
        UsuarioId INT NOT NULL CONSTRAINT FK_SesionesCooperativa_Usuarios
            REFERENCES dbo.UsuariosCooperativa(UsuarioId),
        ExpiraEn DATETIME2(0) NOT NULL
    );
    CREATE INDEX IX_SesionesCooperativa_ExpiraEn ON dbo.SesionesCooperativa(ExpiraEn);
END;
GO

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
        VALUES (CONVERT(INT, SCOPE_IDENTITY()), @NombreResponsable, @Correo, @PasswordHash, N'Administrador');

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        IF ERROR_NUMBER() IN (2601, 2627)
            THROW 50100, 'El correo o RUC ya esta registrado.', 1;
        THROW;
    END CATCH;
END;
GO
