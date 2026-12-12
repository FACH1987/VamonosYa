const sql = require("mssql");

async function main() {
  const [server, database, clientId] = process.argv.slice(2);
  if (!/^[a-z0-9-]+\.database\.windows\.net$/.test(server ?? "") ||
      database !== "VamonosYa" ||
      !/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i.test(clientId ?? "")) {
    throw new Error("Indica el servidor de Azure SQL, la base VamonosYa y el ID de cliente de la identidad.");
  }

  let token = "";
  for await (const chunk of process.stdin.setEncoding("utf8")) token += chunk;
  if (!token.trim()) throw new Error("Falta el token de administrador de Azure SQL en la entrada estándar.");

  const pool = new sql.ConnectionPool({
    server,
    database,
    authentication: { type: "azure-active-directory-access-token", options: { token: token.trim() } },
    options: { encrypt: true, trustServerCertificate: false },
    connectionTimeout: 45000
  });
  try {
    await pool.connect();
    const result = await pool.request().input("ClientId", sql.UniqueIdentifier, clientId).query(`
      SET XACT_ABORT ON;
      DECLARE @Sid BINARY(16) = CONVERT(BINARY(16), @ClientId);
      DECLARE @ExistingSid VARBINARY(85) =
          (SELECT sid FROM sys.database_principals WHERE name = N'vamonosya-api');

      IF @ExistingSid IS NOT NULL AND @ExistingSid <> @Sid
          THROW 50300, 'Ya existe un usuario vamonosya-api asociado a otra identidad.', 1;

      BEGIN TRANSACTION;
      IF @ExistingSid IS NULL
      BEGIN
          DECLARE @CreateUser NVARCHAR(200) =
              N'CREATE USER [vamonosya-api] WITH SID = ' + CONVERT(VARCHAR(34), @Sid, 1) + ', TYPE = E;';
          EXEC sys.sp_executesql @CreateUser;
      END;

      GRANT SELECT ON OBJECT::dbo.Destinos TO [vamonosya-api];
      GRANT SELECT ON OBJECT::dbo.vw_ViajesPublicados TO [vamonosya-api];
      GRANT SELECT ON OBJECT::dbo.Cooperativas TO [vamonosya-api];
      GRANT SELECT ON OBJECT::dbo.UsuariosCooperativa TO [vamonosya-api];
      GRANT UPDATE ON OBJECT::dbo.UsuariosCooperativa (UltimoAccesoEn) TO [vamonosya-api];
      GRANT SELECT, INSERT, DELETE ON OBJECT::dbo.SesionesCooperativa TO [vamonosya-api];
      GRANT EXECUTE ON OBJECT::dbo.sp_BuscarViajes TO [vamonosya-api];
      GRANT EXECUTE ON OBJECT::dbo.sp_RegistrarCooperativa TO [vamonosya-api];
      COMMIT TRANSACTION;

      SELECT DB_NAME() AS base, name AS usuario, type_desc AS tipo
      FROM sys.database_principals
      WHERE name = N'vamonosya-api';
    `);
    console.log(JSON.stringify(result.recordset[0]));
  } finally {
    await pool.close();
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
