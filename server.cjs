const { createServer } = require("node:http");
const { readFile } = require("node:fs/promises");
const { join } = require("node:path");
const { cooperativeApi } = require("./cooperative-api.cjs");
const { azureMode, databaseRequest, sql } = require("./database.cjs");

const host = azureMode ? "0.0.0.0" : "127.0.0.1";
const port = Number(azureMode ? process.env.PORT || 8080 : process.env.VAMONOSYA_PORT || 3000);
const configuredOrigin = process.env.VAMONOSYA_ORIGIN ||
  (azureMode && process.env.WEBSITE_HOSTNAME ? `https://${process.env.WEBSITE_HOSTNAME}` : null);
if (azureMode && (!configuredOrigin || new URL(configuredOrigin).protocol !== "https:")) {
  throw new Error("Azure requiere un origen HTTPS para VamonosYa.");
}
const origins = new Set(configuredOrigin
  ? [new URL(configuredOrigin).origin]
  : [`http://${host}:${port}`, `http://localhost:${port}`]);
const allowedHosts = new Set([...origins].map((origin) => new URL(origin).host));

const contentTypes = {
  html: "text/html; charset=utf-8",
  css: "text/css; charset=utf-8",
  js: "text/javascript; charset=utf-8",
  webmanifest: "application/manifest+json",
  svg: "image/svg+xml",
  png: "image/png",
  jpg: "image/jpeg"
};
const appFiles = new Set(["index.html", "script.js", "cooperative.js", "styles.css", "sw.js", "manifest.webmanifest"]);

function sendJson(response, status, body) {
  response.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store"
  });
  response.end(JSON.stringify(body));
}

function positiveInteger(value, max) {
  const number = /^[1-9]\d*$/.test(value ?? "") ? Number(value) : NaN;
  return number <= max ? number : null;
}

function serviceDate(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value ?? "") || value.startsWith("0000")) return null;
  const date = new Date(value + "T00:00:00Z");
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === value ? date : null;
}

async function searchTrips(params, response) {
  const origin = positiveInteger(params.get("origenId"), 2147483647);
  const destination = positiveInteger(params.get("destinoId"), 2147483647);
  const passengers = positiveInteger(params.get("pasajeros") ?? "1", 100);
  const date = serviceDate(params.get("fecha"));
  if (!origin || !destination || origin === destination || !passengers || !date) {
    return sendJson(response, 400, { error: "Revisa el origen, el destino, la fecha y los pasajeros." });
  }

  const request = await databaseRequest();
  const result = await request
    .input("OrigenId", sql.Int, origin)
    .input("DestinoId", sql.Int, destination)
    .input("Fecha", sql.Date, date)
    .input("Pasajeros", sql.TinyInt, passengers)
    .execute("dbo.sp_BuscarViajes");

  sendJson(response, 200, result.recordset.map((trip) => ({
    id: String(trip.ViajeId),
    cooperativa: trip.Cooperativa,
    salida: trip.FechaHoraSalida,
    llegada: trip.FechaHoraLlegadaEstimada,
    terminalOrigen: trip.TerminalOrigen,
    terminalDestino: trip.TerminalDestino,
    precio: trip.Precio,
    moneda: trip.Moneda,
    cupos: trip.CuposDisponibles
  })));
}

const server = createServer({ requestTimeout: 15000, headersTimeout: 10000 }, async (request, response) => {
  try {
    if (!allowedHosts.has(request.headers.host?.toLowerCase())) {
      return sendJson(response, 403, { error: "Servidor no permitido." });
    }
    const url = new URL(request.url, "http://localhost");
    const { pathname, searchParams } = url;
    if (pathname.startsWith("/api/cooperativas/")) {
      const [status, data] = await cooperativeApi({ request, response, url, origins });
      return sendJson(response, status, data);
    }
    if (request.method !== "GET") {
      response.setHeader("Allow", "GET");
      return sendJson(response, 405, { error: "Método no permitido." });
    }
    if (pathname === "/api/destinos") {
      const catalogRequest = await databaseRequest();
      const result = await catalogRequest.query(
        "SELECT DestinoId AS id, Nombre AS nombre FROM dbo.Destinos WHERE Activo = 1 ORDER BY Nombre, DestinoId"
      );
      return sendJson(response, 200, result.recordset);
    }
    if (pathname === "/api/viajes") return await searchTrips(searchParams, response);

    const file = pathname === "/" ? "index.html" : pathname.slice(1);
    if (!appFiles.has(file) && !/^(icons\/[\w-]+\.(svg|png)|assets\/destinos\/[\w-]+\.jpg)$/.test(file)) {
      return sendJson(response, 404, { error: "Recurso no encontrado." });
    }
    const content = await readFile(join(__dirname, file));
    response.writeHead(200, { "Content-Type": contentTypes[file.split(".").pop()] });
    response.end(content);
  } catch (error) {
    if (error.code === "ENOENT") return sendJson(response, 404, { error: "Recurso no encontrado." });
    console.error("Error al atender la solicitud:", error.code || error.name);
    sendJson(response, 500, { error: "No se pudo completar la solicitud." });
  }
});

server.listen(port, host, () => console.log(`VamonosYa disponible en ${[...origins][0]}`));
