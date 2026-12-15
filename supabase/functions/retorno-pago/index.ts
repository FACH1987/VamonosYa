import {
  escapeHtml,
  jsonHeaders,
  rpc,
  tilopayRequest,
} from "../_shared/payments.ts";

type PaymentResult = {
  id_tilopay: number | string;
  orderNumber: string;
  amount: string;
  currency: "NIO" | "USD";
  code: string;
  response: string;
  auth: string;
  environment: string;
};

type Ticket = {
  estado: string;
  numero_orden: string;
  clave_consulta: string;
  numero_boleto: string;
  token_verificacion: string;
  correo: string;
  nombre_completo: string;
  cantidad: number;
  total_pago: number | string;
  moneda_pago: string;
  cooperativa: string;
  origen: string;
  destino: string;
  terminal_origen: string;
  terminal_destino: string;
  salida: string;
  asientos: number[];
};

async function requestData(request: Request): Promise<Record<string, unknown>> {
  const url = new URL(request.url);
  const query = Object.fromEntries(url.searchParams.entries());
  if (request.method === "GET") return query;
  const contentType = request.headers.get("content-type") ?? "";
  if (contentType.includes("application/json")) return { ...query, ...await request.json() };
  const form = await request.formData();
  return { ...query, ...Object.fromEntries(form.entries()) };
}

async function sendTicketEmail(ticket: Ticket): Promise<void> {
  const apiKey = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("TICKET_EMAIL_FROM");
  const siteUrl = (Deno.env.get("SITE_URL") ?? "").replace(/\/$/, "");
  if (!apiKey || !from || !siteUrl) {
    await rpc("marcar_correo_boleto", {
      p_numero_orden: ticket.numero_orden,
      p_estado: "error",
      p_referencia: "Proveedor de correo no configurado",
    });
    return;
  }

  const ticketUrl = `${siteUrl}/?ticket=${encodeURIComponent(ticket.token_verificacion)}`;
  const departure = new Intl.DateTimeFormat("es-NI", {
    timeZone: "America/Managua",
    dateStyle: "full",
    timeStyle: "short",
  }).format(new Date(ticket.salida));
  const total = new Intl.NumberFormat("es-NI", {
    style: "currency",
    currency: ticket.moneda_pago,
  }).format(Number(ticket.total_pago));
  const html = `
    <div style="font-family:Arial,sans-serif;max-width:620px;margin:auto;color:#101b38">
      <h1 style="color:#174be8">Tu boleto de VamonosYa</h1>
      <p>Hola ${escapeHtml(ticket.nombre_completo)}, tu pago fue confirmado.</p>
      <div style="border:1px solid #dbe4ff;border-radius:14px;padding:20px">
        <p><strong>Boleto:</strong> ${escapeHtml(ticket.numero_boleto)}</p>
        <p><strong>Cooperativa:</strong> ${escapeHtml(ticket.cooperativa)}</p>
        <p><strong>Ruta:</strong> ${escapeHtml(ticket.origen)} → ${escapeHtml(ticket.destino)}</p>
        <p><strong>Terminales:</strong> ${escapeHtml(ticket.terminal_origen)} → ${escapeHtml(ticket.terminal_destino)}</p>
        <p><strong>Salida:</strong> ${escapeHtml(departure)}</p>
        <p><strong>Pasajeros:</strong> ${escapeHtml(ticket.cantidad)}</p>
        <p><strong>Asientos:</strong> ${escapeHtml(ticket.asientos.join(", ") || "No asignados")}</p>
        <p><strong>Total pagado:</strong> ${escapeHtml(total)}</p>
      </div>
      <p style="margin:28px 0"><a href="${ticketUrl}" style="background:#174be8;color:white;padding:13px 20px;border-radius:9px;text-decoration:none;font-weight:bold">Ver, verificar y descargar boleto</a></p>
      <p style="color:#667085;font-size:13px">Presenta el código QR del boleto al abordar.</p>
    </div>`;

  const response = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: {
      ...jsonHeaders,
      "Authorization": `Bearer ${apiKey}`,
      "Idempotency-Key": `ticket/${ticket.numero_orden}`,
    },
    body: JSON.stringify({
      from,
      to: [ticket.correo],
      subject: `Tu boleto VamonosYa ${ticket.numero_boleto}`,
      html,
    }),
  });
  const result = await response.json().catch(() => ({}));
  await rpc("marcar_correo_boleto", {
    p_numero_orden: ticket.numero_orden,
    p_estado: response.ok ? "enviado" : "error",
    p_referencia: response.ok ? String(result.id ?? "enviado") : String(result.message ?? "Error de correo"),
  });
}

Deno.serve(async (request) => {
  const siteUrl = (Deno.env.get("SITE_URL") ?? "").replace(/\/$/, "");
  const isBrowser = request.method === "GET";
  try {
    const input = await requestData(request);
    const orderNumber = String(input.order ?? input.orderNumber ?? "").trim();
    if (!orderNumber) throw new Error("La respuesta no contiene un número de orden.");
    const apiKey = Deno.env.get("TILOPAY_API_KEY");
    if (!apiKey) throw new Error("Tilopay todavía no está configurado.");

    const consultation = await tilopayRequest<{ response?: PaymentResult[] }>("/api/v1/consult", {
      key: apiKey,
      orderNumber,
      merchantId: Deno.env.get("TILOPAY_MERCHANT_ID") ?? "",
    });
    const payment = consultation.response?.find((entry) => entry.orderNumber === orderNumber);
    if (!payment) throw new Error("Tilopay todavía no confirma la transacción.");

    if (String(payment.code) !== "1") {
      await rpc("cerrar_reserva_pago", { p_numero_orden: orderNumber, p_estado: "rechazada" });
      if (isBrowser) return Response.redirect(`${siteUrl}/?pago=rechazado&orden=${encodeURIComponent(orderNumber)}`, 303);
      return new Response(JSON.stringify({ ok: true, estado: "rechazada" }), { headers: jsonHeaders });
    }

    const tickets = await rpc<Ticket[]>("confirmar_pago", {
      p_numero_orden: orderNumber,
      p_monto: Number(payment.amount),
      p_moneda: payment.currency,
      p_referencia: String(payment.id_tilopay),
      p_autorizacion: payment.auth ?? "",
      p_ambiente: payment.environment ?? "",
    });
    const ticket = tickets[0];
    if (!ticket) throw new Error("No se pudo emitir el boleto.");
    if (ticket.estado === "pagada" && ticket.numero_boleto) {
      const seats = await rpc<{ asientos: number[] }[]>("obtener_asientos_boleto", {
        p_numero_orden: orderNumber,
        p_clave_consulta: ticket.clave_consulta,
      });
      ticket.asientos = seats[0]?.asientos ?? [];
      try {
        await sendTicketEmail(ticket);
      } catch (emailError) {
        console.error("No se pudo enviar el boleto por correo:", emailError);
      }
    }

    if (isBrowser) {
      const status = ticket.estado === "pagada" ? "exito" : "revision";
      return Response.redirect(`${siteUrl}/?pago=${status}&orden=${encodeURIComponent(orderNumber)}`, 303);
    }
    return new Response(JSON.stringify({ ok: true, estado: ticket.estado }), { headers: jsonHeaders });
  } catch (error) {
    if (isBrowser && siteUrl) {
      return Response.redirect(`${siteUrl}/?pago=pendiente`, 303);
    }
    return new Response(JSON.stringify({ error: error instanceof Error ? error.message : "No se pudo confirmar el pago." }), {
      status: 400,
      headers: jsonHeaders,
    });
  }
});
