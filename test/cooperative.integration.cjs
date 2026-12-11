const assert = require("node:assert/strict");
const { randomBytes } = require("node:crypto");
const { test } = require("node:test");
const sql = require("mssql/msnodesqlv8");

test("cada cooperativa ve únicamente sus viajes publicados", async () => {
  const origin = `http://127.0.0.1:${process.env.VAMONOSYA_PORT || 3000}`;
  const pool = await new sql.ConnectionPool({
    connectionString: process.env.VAMONOSYA_SQL ||
      "Driver={ODBC Driver 18 for SQL Server};Server=.\\SQLEXPRESS;Database=VamonosYa;" +
      "Trusted_Connection=Yes;Encrypt=Yes;TrustServerCertificate=Yes;"
  }).connect();
  const suffix = randomBytes(8).toString("hex");
  const emailA = `fixture-a-${suffix}@example.invalid`;
  const emailB = `fixture-b-${suffix}@example.invalid`;
  const password = randomBytes(24).toString("hex");
  const misViajes = "mis-viajes";

  async function api(path, { data, cookie } = {}) {
    const headers = new Headers();
    if (cookie) headers.set("Cookie", cookie);
    if (data) headers.set("Content-Type", "application/json");
    const response = await fetch(`${origin}/api/cooperativas/${path}`, {
      method: data ? "POST" : "GET", headers, body: data && JSON.stringify(data)
    });
    return { status: response.status, body: await response.json(), cookie: response.headers.get("Set-Cookie") };
  }

  function fixture(name, correo) {
    return {
      razonSocial: `Cooperativa de prueba ${name} ${suffix}`,
      nombreComercial: `Prueba ${name} ${suffix}`,
      telefono: "0000-0000",
      nombreResponsable: "Persona ficticia",
      correo,
      contrasena: password
    };
  }

  function fixtureQuery() {
    return pool.request()
      .input("EmailA", sql.NVarChar(254), emailA)
      .input("EmailB", sql.NVarChar(254), emailB);
  }

  try {
    assert.equal((await api(misViajes)).status, 401);
    for (const [name, email] of [["A", emailA], ["B", emailB]]) {
      const created = await api("registro", { data: fixture(name, email) });
      assert.deepEqual([created.status, created.body.estado], [201, "Pendiente"], JSON.stringify(created.body));
    }
    assert.equal((await api("registro", { data: fixture("A", emailA) })).status, 409);
    assert.equal((await api("login", { data: { correo: emailA, contrasena: "una contraseña inválida" } })).status, 401);

    const loginA = await api("login", { data: { correo: emailA, contrasena: password } });
    const loginB = await api("login", { data: { correo: emailB, contrasena: password } });
    assert.equal(loginA.status, 200, JSON.stringify(loginA.body));
    assert.equal(loginB.status, 200, JSON.stringify(loginB.body));
    assert.match(loginA.cookie, /HttpOnly; SameSite=Strict/);
    const cookieA = loginA.cookie.split(";")[0];
    const cookieB = loginB.cookie.split(";")[0];
    const pending = await api(misViajes, { cookie: cookieA });
    assert.equal(pending.body.cooperativa.estado, "Pendiente");
    assert.deepEqual(pending.body.viajes, []);

    const { recordset: companies } = await fixtureQuery().query(`
      SET XACT_ABORT ON;
      BEGIN TRANSACTION;
      DECLARE @Origin INT, @Destination INT;
      SELECT TOP (1) @Origin = TerminalOrigenId, @Destination = TerminalDestinoId
      FROM dbo.Rutas ORDER BY RutaId;
      IF @Destination IS NULL THROW 50199, 'La prueba requiere una ruta de referencia.', 1;

      UPDATE dbo.Cooperativas SET Estado = N'Activa' WHERE Correo IN (@EmailA, @EmailB);
      INSERT dbo.Autobuses (CooperativaId, NumeroUnidad, Placa, Capacidad)
      SELECT CooperativaId, N'Prueba', N'PRUEBA', 10 FROM dbo.Cooperativas WHERE Correo IN (@EmailA, @EmailB);
      INSERT dbo.Rutas (CooperativaId, Codigo, Nombre, TerminalOrigenId, TerminalDestinoId, DuracionEstimadaMinutos)
      SELECT CooperativaId, N'PRUEBA', NombreComercial, @Origin, @Destination, 60
      FROM dbo.Cooperativas WHERE Correo IN (@EmailA, @EmailB);
      INSERT dbo.Viajes (
        CooperativaId, RutaId, AutobusId, FechaServicio, FechaHoraSalida, FechaHoraLlegadaEstimada,
        Precio, CuposDisponibles, Estado, PublicadoEn
      )
      SELECT c.CooperativaId, r.RutaId, a.AutobusId, '20261220', '2026-12-20T07:00:00-06:00',
             '2026-12-20T08:00:00-06:00', v.Precio, 10, v.Estado, v.PublicadoEn
      FROM dbo.Cooperativas c
      JOIN dbo.Rutas r ON r.CooperativaId = c.CooperativaId
      JOIN dbo.Autobuses a ON a.CooperativaId = c.CooperativaId
      CROSS APPLY (VALUES
        (7, N'Publicado', SYSUTCDATETIME()), (13, N'Borrador', NULL)
      ) v(Precio, Estado, PublicadoEn)
      WHERE c.Correo IN (@EmailA, @EmailB);
      COMMIT TRANSACTION;
      SELECT CooperativaId, Correo FROM dbo.Cooperativas WHERE Correo IN (@EmailA, @EmailB);
    `);
    for (const [name, cookie, other] of [["A", cookieA, emailB], ["B", cookieB, emailA]]) {
      const otherId = companies.find(({ Correo }) => Correo === other).CooperativaId;
      const result = await api(`${misViajes}?cooperativaId=${otherId}`, { cookie });
      assert.equal(result.status, 200);
      assert.equal(result.body.cooperativa.nombre, `Prueba ${name} ${suffix}`);
      assert.deepEqual(result.body.viajes.map(({ ruta, precio }) => [ruta, precio]), [[`Prueba ${name} ${suffix}`, 7]]);
    }
    const loggedOut = await api("salir", { cookie: cookieA, data: {} });
    assert.equal(loggedOut.status, 200);
    assert.equal((await api(misViajes, { cookie: cookieA })).status, 401);
  } finally {
    try {
      await fixtureQuery().query(`
        SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        DECLARE @Fixtures TABLE (CooperativaId INT PRIMARY KEY);
        INSERT @Fixtures SELECT CooperativaId FROM dbo.Cooperativas WHERE Correo IN (@EmailA, @EmailB);
        DELETE FROM dbo.Viajes WHERE CooperativaId IN (SELECT CooperativaId FROM @Fixtures);
        DELETE FROM dbo.Rutas WHERE CooperativaId IN (SELECT CooperativaId FROM @Fixtures);
        DELETE FROM dbo.Autobuses WHERE CooperativaId IN (SELECT CooperativaId FROM @Fixtures);
        DELETE s FROM dbo.SesionesCooperativa s
        JOIN dbo.UsuariosCooperativa u ON u.UsuarioId = s.UsuarioId
        WHERE u.CooperativaId IN (SELECT CooperativaId FROM @Fixtures);
        DELETE FROM dbo.UsuariosCooperativa WHERE CooperativaId IN (SELECT CooperativaId FROM @Fixtures);
        DELETE FROM dbo.Cooperativas WHERE CooperativaId IN (SELECT CooperativaId FROM @Fixtures);
        COMMIT TRANSACTION;
      `);
    } finally {
      await pool.close();
    }
  }
});
