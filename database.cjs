const azureServer = process.env.VAMONOSYA_AZURE_SQL_SERVER;
const azureMode = Boolean(azureServer);
const sql = azureMode ? require("mssql") : require("mssql/msnodesqlv8");

const config = azureMode
  ? {
      server: azureServer,
      database: process.env.VAMONOSYA_AZURE_SQL_DATABASE || "VamonosYa",
      authentication: { type: "azure-active-directory-msi-app-service" },
      options: { encrypt: true, trustServerCertificate: false },
      connectionTimeout: 45000,
      requestTimeout: 15000,
      pool: { min: 0, max: 4, idleTimeoutMillis: 30000 }
    }
  : {
      connectionString: process.env.VAMONOSYA_SQL ||
        "Driver={ODBC Driver 18 for SQL Server};Server=.\\SQLEXPRESS;Database=VamonosYa;" +
        "Trusted_Connection=Yes;Encrypt=Yes;TrustServerCertificate=Yes;",
      connectionTimeout: 5000,
      requestTimeout: 10000
    };

const pool = new sql.ConnectionPool(config);
pool.on("error", (error) => console.error("SQL Server:", error.code));

async function databaseRequest() {
  await pool.connect();
  return pool.request();
}

module.exports = { azureMode, databaseRequest, sql };
