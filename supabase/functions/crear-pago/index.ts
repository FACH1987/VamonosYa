import {
  assertAllowedOrigin,
  assertPublishableKey,
  corsHeaders,
  jsonHeaders,
  rpc,
  splitName,
  tilopayRequest,
} from "../_shared/payments.ts";

type Reservation = {
  compra_id: string;
  numero_orden: string;
  clave_consulta: string;
  total_pago: number | string;
  moneda_pago: "NIO" | "USD";
  expira_en: string;
};

Deno.serve(async (request) => {
  const cors = corsHeaders(request);
  if (request.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (request.method !== "POST") {
    return new Response(JSON.stringify({ error: "Método no permitido." }), {
      status: 405,
      headers: { ...jsonHeaders, ...cors },
    });
  }

  let reservation: Reservation | undefined;
  try {
    assertAllowedOrigin(request);
    assertPublishableKey(request);
    const input = await request.json();
    const quantity = Number(input.cantidad);
    const seats = Array.isArray(input.asientos)
      ? input.asientos.map(Number)
      : [];
    const fullName = String(input.nombre_completo ?? "").trim();
    const phone = String(input.telefono ?? "").trim();
    const email = String(input.correo ?? "").trim().toLowerCase();
    const currency = String(input.moneda_pago ?? "").toUpperCase();
    const billingPostalCode = "00000";
    if (!Number.isInteger(quantity) || quantity < 1 || quantity > 10) {
      throw new Error("La cantidad de pasajeros no es válida.");
    }
    if (
      seats.length !== quantity
      || seats.some((seat) => !Number.isInteger(seat) || seat < 1 || seat > 100)
      || new Set(seats).size !== quantity
    ) {
      throw new Error("Selecciona un asiento diferente por cada pasajero.");
    }
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      throw new Error("El correo electrónico no es válido.");
    }
    if (!/^\+[1-9]\d{7,14}$/.test(phone)) {
      throw new Error("El teléfono debe incluir el código de país.");
    }
    if (!['NIO', 'USD'].includes(currency)) throw new Error("Selecciona una moneda válida.");

    const reservations = await rpc<Reservation[]>("crear_reserva", {
      p_viaje_id: Number(input.viaje_id),
      p_nombre_completo: fullName,
      p_correo: email,
      p_telefono: phone,
      p_cantidad: quantity,
      p_asientos: seats,
      p_moneda_pago: currency,
      p_direccion: String(input.direccion ?? "").trim(),
      p_ciudad: String(input.ciudad ?? "").trim(),
      p_departamento: String(input.departamento ?? "").trim(),
      p_codigo_postal: billingPostalCode,
    });
    reservation = reservations[0];
    if (!reservation) throw new Error("No se pudo crear la reserva.");

    const siteUrl = (Deno.env.get("SITE_URL") ?? "").replace(/\/$/, "");
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const callbackUrl = `${supabaseUrl}/functions/v1/retorno-pago`;
    const apiKey = Deno.env.get("TILOPAY_API_KEY");
    if (!siteUrl || !apiKey) throw new Error("El cobro todavía no está configurado.");

    const { firstName, lastName } = splitName(fullName);
    const amount = Number(reservation.total_pago).toFixed(2);
    const checkout = await tilopayRequest<{ type: string; url?: string; message?: string }>(
      "/api/v1/processPayment",
      {
        redirect: callbackUrl,
        webhook: callbackUrl,
        key: apiKey,
        amount,
        currency: reservation.moneda_pago,
        orderNumber: reservation.numero_orden,
        capture: "1",
        billToFirstName: firstName,
        billToLastName: lastName,
        billToAddress: String(input.direccion ?? "").trim(),
        billToAddress2: String(input.ciudad ?? "").trim(),
        billToCity: String(input.ciudad ?? "").trim(),
        billToState: String(input.departamento ?? "").trim(),
        billToZipPostCode: billingPostalCode,
        billToCountry: "NI",
        billToTelephone: phone,
        billToEmail: email,
        subscription: "0",
        platform: "VamonosYa",
        returnData: btoa(JSON.stringify({ order: reservation.numero_orden })),
        token_version: "v2",
      },
    );
    if (checkout.type !== "100" || !checkout.url) {
      throw new Error(checkout.message ?? "Tilopay no generó el formulario de pago.");
    }

    return new Response(JSON.stringify({
      checkout_url: checkout.url,
      numero_orden: reservation.numero_orden,
      clave_consulta: reservation.clave_consulta,
      expira_en: reservation.expira_en,
    }), { headers: { ...jsonHeaders, ...cors } });
  } catch (error) {
    if (reservation?.numero_orden) {
      try {
        await rpc("cerrar_reserva_pago", {
          p_numero_orden: reservation.numero_orden,
          p_estado: "cancelada",
        });
      } catch (cleanupError) {
        console.error("No se pudo liberar la reserva después del error de pago:", cleanupError);
      }
    }
    return new Response(JSON.stringify({ error: error instanceof Error ? error.message : "No se pudo iniciar el pago." }), {
      status: 400,
      headers: { ...jsonHeaders, ...cors },
    });
  }
});
