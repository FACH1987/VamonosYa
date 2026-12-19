import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
};

type Reservation = {
  compra_id: string;
  numero_orden: string;
  estado: string;
  nombre_completo: string;
  correo: string;
  total: number | string;
  moneda: string;
  expira_en: string;
  salida: string;
  cooperativa: string;
  origen: string;
  destino: string;
  asientos: number[];
};

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), { status, headers: corsHeaders });
}

function escapeHtml(value: unknown): string {
  return String(value ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#039;");
}

function adminKey(): string {
  const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (secretKeys) {
    const parsed = JSON.parse(secretKeys) as Record<string, string>;
    if (parsed.default) return parsed.default;
  }
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!legacy) throw new Error("Supabase no proporcionó una clave administrativa.");
  return legacy;
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return json({ error: "Método no permitido." }, 405);

  let purchaseId = "";
  try {
    const input = await request.json();
    const orderNumber = String(input.numero_orden ?? "").trim();
    const consultationKey = String(input.clave_consulta ?? "").trim();
    const imageBase64 = String(input.imagen_base64 ?? "").trim();
    if (!/^RES-[A-Z0-9-]{8,64}$/i.test(orderNumber)
      || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(consultationKey)) {
      return json({ error: "Los datos de la reserva no son válidos." }, 400);
    }
    if (!imageBase64.startsWith("iVBORw0KGgo")
      || !/^[A-Za-z0-9+/]+={0,2}$/.test(imageBase64)
      || imageBase64.length > 4_000_000) {
      return json({ error: "La imagen del comprobante no es válida o es demasiado grande." }, 400);
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    if (!supabaseUrl) throw new Error("Supabase no proporcionó la URL del proyecto.");
    const supabase = createClient(supabaseUrl, adminKey(), {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data, error } = await supabase.rpc("obtener_reserva_presencial", {
      p_numero_orden: orderNumber,
      p_clave_consulta: consultationKey,
    });
    if (error || !data?.[0]) return json({ error: "La reserva no existe o el enlace no es válido." }, 404);
    const reservation = data[0] as Reservation;
    purchaseId = reservation.compra_id;

    const { data: delivery, error: deliveryError } = await supabase
      .from("compras")
      .select("reserva_correo_estado,reserva_correo_intento_en")
      .eq("id", purchaseId)
      .single();
    if (deliveryError) throw deliveryError;
    if (delivery.reserva_correo_estado === "enviado") {
      return json({ ok: true, estado: "enviado", ya_enviado: true });
    }
    if (delivery.reserva_correo_estado === "enviando") {
      const attemptedAt = new Date(delivery.reserva_correo_intento_en ?? 0).getTime();
      if (Date.now() - attemptedAt < 10 * 60 * 1000) {
        return json({ ok: true, estado: "enviando" }, 202);
      }
    }

    const previousState = delivery.reserva_correo_estado;
    const { data: claimed, error: claimError } = await supabase
      .from("compras")
      .update({
        reserva_correo_estado: "enviando",
        reserva_correo_intento_en: new Date().toISOString(),
        reserva_correo_error: null,
      })
      .eq("id", purchaseId)
      .eq("reserva_correo_estado", previousState)
      .select("id");
    if (claimError) throw claimError;
    if (!claimed?.length) return json({ ok: true, estado: "enviando" }, 202);

    const resendKey = Deno.env.get("RESEND_API_KEY");
    const from = Deno.env.get("RESERVATION_EMAIL_FROM") ?? Deno.env.get("TICKET_EMAIL_FROM");
    const siteUrl = (Deno.env.get("SITE_URL") ?? "").replace(/\/$/, "");
    if (!resendKey || !from || !siteUrl) {
      throw new Error("Configura RESEND_API_KEY, RESERVATION_EMAIL_FROM y SITE_URL.");
    }

    const reservationUrl = `${siteUrl}/?reserva=${encodeURIComponent(orderNumber)}&clave=${encodeURIComponent(consultationKey)}`;
    const departure = new Intl.DateTimeFormat("es-NI", {
      timeZone: "America/Managua", dateStyle: "full", timeStyle: "short",
    }).format(new Date(reservation.salida));
    const expires = new Intl.DateTimeFormat("es-NI", {
      timeZone: "America/Managua", dateStyle: "full", timeStyle: "short",
    }).format(new Date(reservation.expira_en));
    const total = new Intl.NumberFormat("es-NI", {
      style: "currency", currency: reservation.moneda.trim(),
    }).format(Number(reservation.total));
    const html = `
      <div style="font-family:Arial,sans-serif;max-width:620px;margin:auto;color:#101b38">
        <h1 style="color:#174be8">Tu reserva de VamonosYa</h1>
        <p>Hola ${escapeHtml(reservation.nombre_completo)}, tus asientos están reservados.</p>
        <p style="background:#fff4d6;color:#7a5000;padding:14px;border-radius:10px"><strong>Reserva sin pagar. Debes pagar presencialmente antes del ${escapeHtml(expires)}.</strong></p>
        <div style="border:1px solid #dbe4ff;border-radius:14px;padding:20px">
          <p><strong>Reserva:</strong> ${escapeHtml(orderNumber)}</p>
          <p><strong>Cooperativa:</strong> ${escapeHtml(reservation.cooperativa)}</p>
          <p><strong>Ruta:</strong> ${escapeHtml(reservation.origen)} → ${escapeHtml(reservation.destino)}</p>
          <p><strong>Salida:</strong> ${escapeHtml(departure)}</p>
          <p><strong>Asientos:</strong> ${escapeHtml(reservation.asientos.join(", "))}</p>
          <p><strong>Total presencial:</strong> ${escapeHtml(total)}</p>
        </div>
        <p style="margin:28px 0"><a href="${escapeHtml(reservationUrl)}" style="background:#174be8;color:white;padding:13px 20px;border-radius:9px;text-decoration:none;font-weight:bold">Abrir o cancelar reserva</a></p>
        <p style="color:#667085;font-size:13px">El comprobante completo con su código QR está adjunto como imagen PNG.</p>
      </div>`;

    const emailResponse = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${resendKey}`,
        "Content-Type": "application/json",
        "Idempotency-Key": `reservation/${orderNumber}`,
      },
      body: JSON.stringify({
        from,
        to: [reservation.correo],
        subject: `Tu reserva VamonosYa ${orderNumber}`,
        html,
        attachments: [{ filename: `${orderNumber}.png`, content: imageBase64 }],
      }),
    });
    const emailResult = await emailResponse.json().catch(() => ({}));
    if (!emailResponse.ok) {
      const providerMessage = String(emailResult.message ?? "El proveedor de correo rechazó el envío.");
      console.error("Resend rechazó el envío:", providerMessage);
      if (/api key is invalid/i.test(providerMessage)) {
        throw new Error("El servicio de correo no tiene una clave válida de Resend.");
      }
      if (/domain.*not verified|verify.*domain/i.test(providerMessage)) {
        throw new Error("El dominio del correo remitente todavía no está verificado en Resend.");
      }
      throw new Error(providerMessage);
    }

    await supabase.from("compras").update({
      reserva_correo_estado: "enviado",
      reserva_correo_enviado_en: new Date().toISOString(),
      reserva_correo_referencia: String(emailResult.id ?? "enviado"),
      reserva_correo_error: null,
    }).eq("id", purchaseId);
    return json({ ok: true, estado: "enviado" });
  } catch (error) {
    const message = error instanceof Error ? error.message : "No se pudo enviar el comprobante.";
    if (purchaseId) {
      try {
        const supabaseUrl = Deno.env.get("SUPABASE_URL");
        if (supabaseUrl) {
          const supabase = createClient(supabaseUrl, adminKey());
          await supabase.from("compras").update({
            reserva_correo_estado: "error",
            reserva_correo_error: message.slice(0, 500),
          }).eq("id", purchaseId);
        }
      } catch (updateError) {
        console.error("No se pudo registrar el error de correo:", updateError);
      }
    }
    console.error("No se pudo enviar la reserva:", message);
    return json({ error: message }, 502);
  }
});
