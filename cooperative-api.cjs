const { createHash, randomBytes, scrypt, timingSafeEqual } = require("node:crypto");
const { promisify } = require("node:util");
const { databaseRequest, sql } = require("./database.cjs");

const deriveKey = promisify(scrypt);
const scryptOptions = { N: 131072, r: 8, p: 1, maxmem: 160 * 1024 * 1024 };
const cookieName = "vamonosya_coop";
const sessionSeconds = 8 * 60 * 60;
const pageSize = 30;
const minute = 60_000;
let authWindowEnds = 0;
let authAttempts = 0;
let authInProgress = 0;

function cleanText(value, max) {
  if (typeof value !== "string") return null;
  const text = value.trim();
  return text && text.length <= max ? text : null;
}

function emailAddress(value) {
  const email = cleanText(value, 254)?.toLowerCase();
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email ?? "") ? email : null;
}

function validPassword(value) {
  return typeof value === "string" && value.length >= 15 && value.length <= 128;
}

async function readJson(request) {
  if (request.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json") {
    return null;
  }
  const chunks = [];
  let size = 0;
  for await (const chunk of request.iterator({ destroyOnReturn: false })) {
    size += chunk.length;
    if (size > 8192) {
      request.resume();
      return null;
    }
    chunks.push(chunk);
  }
  try {
    const payload = JSON.parse(Buffer.concat(chunks).toString("utf8"));
    return payload && typeof payload === "object" && !Array.isArray(payload) ? payload : null;
  } catch {
    return null;
  }
}

function hashToken(token) {
  return createHash("sha256").update(token).digest("hex");
}

function sessionHash(request) {
  const prefix = cookieName + "=";
  const cookie = request.headers.cookie?.split(";").map((part) => part.trim()).find((part) => part.startsWith(prefix));
  const token = cookie?.slice(prefix.length);
  return /^[\da-f]{64}$/.test(token ?? "") ? hashToken(token) : null;
}

function setSessionCookie(response, token, maxAge, secure) {
  response.setHeader("Set-Cookie",
    `${cookieName}=${token}; Path=/api/cooperativas; Max-Age=${maxAge}; HttpOnly; SameSite=Strict${secure ? "; Secure" : ""}`);
}

async function register(body) {
  const email = emailAddress(body.correo);
  const legalName = cleanText(body.razonSocial, 180);
  const commercialName = cleanText(body.nombreComercial, 150);
  const contact = cleanText(body.nombreResponsable, 150);
  const phone = cleanText(body.telefono, 30);
  const taxId = typeof body.ruc === "string" ? body.ruc.trim().toUpperCase() : "";
  if (!email || !legalName || !commercialName || !contact || !phone || taxId.length > 20 || !validPassword(body.contrasena)) {
    return [400, { error: "Completa los campos obligatorios y usa una contraseña de 15 a 128 caracteres." }];
  }

  const salt = randomBytes(16);
  const key = await deriveKey(body.contrasena, salt, 64, scryptOptions);
  try {
    const request = await databaseRequest();
    await request
      .input("Codigo", sql.NVarChar(30), "COOP-" + randomBytes(12).toString("hex"))
      .input("RazonSocial", sql.NVarChar(180), legalName)
      .input("NombreComercial", sql.NVarChar(150), commercialName)
      .input("Ruc", sql.NVarChar(20), taxId || null)
      .input("Telefono", sql.NVarChar(30), phone)
      .input("NombreResponsable", sql.NVarChar(150), contact)
      .input("Correo", sql.NVarChar(254), email)
      .input("PasswordHash", sql.NVarChar(255), `scrypt$${salt.toString("hex")}$${key.toString("hex")}`)
      .execute("dbo.sp_RegistrarCooperativa");
  } catch (error) {
    if (error.number === 50100) return [409, { error: "El correo o RUC ya está registrado." }];
    throw error;
  }
  return [201, { estado: "Pendiente" }];
}

async function login(body, oldHash, response, secure) {
  const email = emailAddress(body.correo);
  if (!email || !validPassword(body.contrasena)) {
    return [401, { error: "El correo o la contraseña no son válidos." }];
  }

  const loginRequest = await databaseRequest();
  const { recordset: [user] } = await loginRequest.input("Correo", sql.NVarChar(254), email).query(`
    SELECT u.UsuarioId, u.PasswordHash
    FROM dbo.UsuariosCooperativa u
    JOIN dbo.Cooperativas c ON c.CooperativaId = u.CooperativaId
    WHERE u.Correo = @Correo AND u.Activo = 1 AND c.Estado IN (N'Pendiente', N'Activa');
  `);
  const stored = /^scrypt\$([\da-f]{32})\$([\da-f]{128})$/.exec(user?.PasswordHash ?? "");
  const salt = stored ? Buffer.from(stored[1], "hex") : Buffer.alloc(16);
  const key = await deriveKey(body.contrasena, salt, 64, scryptOptions);
  if (!stored || !timingSafeEqual(key, Buffer.from(stored[2], "hex"))) {
    return [401, { error: "El correo o la contraseña no son válidos." }];
  }

  const token = randomBytes(32).toString("hex");
  const sessionRequest = await databaseRequest();
  await sessionRequest
    .input("TokenHash", sql.Char(64), hashToken(token))
    .input("OldHash", sql.Char(64), oldHash)
    .input("UsuarioId", sql.Int, user.UsuarioId)
    .input("Duracion", sql.Int, sessionSeconds)
    .query(`
      DELETE dbo.SesionesCooperativa WHERE ExpiraEn <= SYSUTCDATETIME() OR TokenHash = @OldHash;
      INSERT dbo.SesionesCooperativa (TokenHash, UsuarioId, ExpiraEn)
      VALUES (@TokenHash, @UsuarioId, DATEADD(SECOND, @Duracion, SYSUTCDATETIME()));
      UPDATE dbo.UsuariosCooperativa SET UltimoAccesoEn = SYSUTCDATETIME() WHERE UsuarioId = @UsuarioId;
    `);
  setSessionCookie(response, token, sessionSeconds, secure);
  return [200, { autenticado: true }];
}

async function ownTrips(tokenHash, page) {
  if (!tokenHash) return [401, { error: "Inicia sesión para ver tus viajes." }];
  const sessionRequest = await databaseRequest();
  const session = await sessionRequest.input("TokenHash", sql.Char(64), tokenHash).query(`
    SELECT c.CooperativaId, c.NombreComercial AS nombre, c.Estado AS estado
    FROM dbo.SesionesCooperativa s
    JOIN dbo.UsuariosCooperativa u ON u.UsuarioId = s.UsuarioId
    JOIN dbo.Cooperativas c ON c.CooperativaId = u.CooperativaId
    WHERE s.TokenHash = @TokenHash AND s.ExpiraEn > SYSUTCDATETIME()
      AND u.Activo = 1 AND c.Estado IN (N'Pendiente', N'Activa');
  `);
  const company = session.recordset[0];
  if (!company) return [401, { error: "Inicia sesión para ver tus viajes." }];
  const tripRequest = await databaseRequest();
  const result = await tripRequest
    .input("CooperativaId", sql.Int, company.CooperativaId)
    .input("Offset", sql.Int, (page - 1) * pageSize)
    .input("Quantity", sql.Int, pageSize + 1)
    .query(`
      SELECT FechaHoraSalida AS salida, FechaHoraLlegadaEstimada AS llegada, Ruta AS ruta,
             TerminalOrigen AS terminalOrigen, TerminalDestino AS terminalDestino,
             Precio AS precio, Moneda AS moneda, CuposDisponibles AS cupos
      FROM dbo.vw_ViajesPublicados
      WHERE CooperativaId = @CooperativaId
      ORDER BY FechaHoraSalida DESC, ViajeId DESC
      OFFSET @Offset ROWS FETCH NEXT @Quantity ROWS ONLY;
    `);
  return [200, {
    cooperativa: { nombre: company.nombre, estado: company.estado },
    viajes: result.recordset.slice(0, pageSize),
    hayMas: result.recordset.length > pageSize
  }];
}

async function cooperativeApi({ request, response, url, origins }) {
  const { pathname, searchParams } = url;
  const method = request.method;
  const origin = request.headers.origin;
  if (origin && !origins.has(origin)) return [403, { error: "Origen no permitido." }];

  if (pathname === "/api/cooperativas/mis-viajes" && method === "GET") {
    const page = Number(searchParams.get("pagina") ?? "1");
    if (!Number.isInteger(page) || page < 1 || page > 1_000_000) {
      return [400, { error: "Página inválida." }];
    }
    return ownTrips(sessionHash(request), page);
  }
  const secure = [...origins].some((allowed) => allowed.startsWith("https:"));
  if (pathname === "/api/cooperativas/salir" && method === "POST") {
    const tokenHash = sessionHash(request);
    if (tokenHash) {
      const logoutRequest = await databaseRequest();
      await logoutRequest.input("TokenHash", sql.Char(64), tokenHash)
        .query("DELETE dbo.SesionesCooperativa WHERE TokenHash = @TokenHash;");
    }
    setSessionCookie(response, "", 0, secure);
    return [200, { autenticado: false }];
  }

  const registration = pathname === "/api/cooperativas/registro";
  if (method !== "POST" || (!registration && pathname !== "/api/cooperativas/login")) {
    return [404, { error: "Recurso no encontrado." }];
  }

  const now = Date.now();
  if (now >= authWindowEnds) {
    authWindowEnds = now + minute;
    authAttempts = 0;
  }
  if (authInProgress >= 2 || authAttempts >= 20) {
    return [429, { error: "Demasiados intentos. Vuelve a intentarlo en un minuto." }];
  }
  authAttempts++;
  authInProgress++;
  try {
    const body = await readJson(request);
    if (!body) return [400, { error: "Los datos de la solicitud no son válidos." }];
    return registration
      ? await register(body)
      : await login(body, sessionHash(request), response, secure);
  } finally {
    authInProgress--;
  }
}

module.exports = { cooperativeApi };
