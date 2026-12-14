export const jsonHeaders = {
  "Content-Type": "application/json; charset=utf-8",
};

export function corsHeaders(request: Request): Record<string, string> {
  const origin = request.headers.get("origin") ?? "";
  const siteUrl = (Deno.env.get("SITE_URL") ?? "").replace(/\/$/, "");
  const localOrigin = /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin);
  const allowedOrigin = origin === siteUrl || localOrigin ? origin : siteUrl;
  return {
    "Access-Control-Allow-Origin": allowedOrigin || "null",
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

export function assertAllowedOrigin(request: Request): void {
  const origin = request.headers.get("origin");
  if (!origin) throw new Error("Origen no autorizado.");
  const siteUrl = (Deno.env.get("SITE_URL") ?? "").replace(/\/$/, "");
  const isLocal = /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin);
  if (origin !== siteUrl && !isLocal) {
    throw new Error("Origen no autorizado.");
  }
}

export function assertPublishableKey(request: Request): void {
  const receivedKey = request.headers.get("apikey") ?? "";
  const configuredKeys = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  let publishableKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  if (configuredKeys) {
    try {
      publishableKey = JSON.parse(configuredKeys).default ?? publishableKey;
    } catch {
      throw new Error("Las claves públicas de Supabase no están configuradas.");
    }
  }
  if (!publishableKey || receivedKey !== publishableKey) {
    throw new Error("Solicitud no autorizada.");
  }
}

export async function rpc<T>(name: string, body: Record<string, unknown>): Promise<T> {
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const legacyServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  let serviceKey = legacyServiceKey;
  const configuredSecretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (configuredSecretKeys) {
    try {
      serviceKey = JSON.parse(configuredSecretKeys).default ?? serviceKey;
    } catch {
      throw new Error("Las claves privadas de Supabase no están configuradas.");
    }
  }
  if (!supabaseUrl || !serviceKey) throw new Error("Supabase no está configurado.");

  const headers: Record<string, string> = {
    ...jsonHeaders,
    "apikey": serviceKey,
  };
  if (legacyServiceKey && serviceKey === legacyServiceKey) {
    headers.Authorization = `Bearer ${legacyServiceKey}`;
  }
  const response = await fetch(`${supabaseUrl}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers,
    body: JSON.stringify(body),
  });
  const payload = await response.json().catch(() => null);
  if (!response.ok) {
    throw new Error(payload?.message ?? `Error al ejecutar ${name}.`);
  }
  return payload as T;
}

export async function tilopayToken(): Promise<string> {
  const apiuser = Deno.env.get("TILOPAY_API_USER");
  const password = Deno.env.get("TILOPAY_API_PASSWORD");
  if (!apiuser || !password) throw new Error("Tilopay todavía no está configurado.");

  const response = await fetch("https://app.tilopay.com/api/v1/login", {
    method: "POST",
    headers: jsonHeaders,
    body: JSON.stringify({ apiuser, password }),
  });
  const payload = await response.json().catch(() => null);
  if (!response.ok || !payload?.access_token) {
    throw new Error(payload?.message ?? "No se pudo autenticar con Tilopay.");
  }
  return payload.access_token;
}

export async function tilopayRequest<T>(path: string, body: Record<string, unknown>): Promise<T> {
  const token = await tilopayToken();
  const response = await fetch(`https://app.tilopay.com${path}`, {
    method: "POST",
    headers: {
      ...jsonHeaders,
      "Authorization": `bearer ${token}`,
    },
    body: JSON.stringify(body),
  });
  const payload = await response.json().catch(() => null);
  if (!response.ok) {
    throw new Error(payload?.message ?? "Tilopay rechazó la solicitud.");
  }
  return payload as T;
}

export function splitName(fullName: string): { firstName: string; lastName: string } {
  const parts = fullName.trim().split(/\s+/);
  if (parts.length === 1) return { firstName: parts[0], lastName: parts[0] };
  return {
    firstName: parts.slice(0, -1).join(" "),
    lastName: parts.at(-1) ?? parts[0],
  };
}

export function escapeHtml(value: unknown): string {
  return String(value ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#039;");
}
