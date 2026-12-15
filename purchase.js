const purchaseDialog = document.querySelector("#purchaseDialog");
const purchaseForm = document.querySelector("#purchaseForm");
const purchaseStatus = document.querySelector("#purchaseStatus");
const purchaseSummary = document.querySelector("#purchaseTripSummary");
const purchaseTotal = document.querySelector("#purchaseTotal");
const startPayment = document.querySelector("#startPayment");
const ticketDialog = document.querySelector("#ticketDialog");
const ticketStatus = document.querySelector("#ticketStatus");
const ticketQr = document.querySelector("#ticketQr");
const ticketTime = new Intl.DateTimeFormat("es-NI", {
  timeZone: "America/Managua",
  dateStyle: "full",
  timeStyle: "short"
});

let selectedTrip = null;
let paymentConfig = null;
let currentTicket = null;
let currentTicketUrl = "";

function setStatus(element, message = "", error = false) {
  element.textContent = message;
  element.classList.toggle("error", error);
}

function money(value, currency) {
  return new Intl.NumberFormat("es-NI", {
    style: "currency",
    currency
  }).format(Number(value));
}

function tripRoute(trip) {
  return trip.origen && trip.destino
    ? `${trip.origen} → ${trip.destino}`
    : `${trip.terminal_origen} → ${trip.terminal_destino}`;
}

async function getPaymentConfig() {
  if (paymentConfig) return paymentConfig;
  const client = window.vamonosyaSupabase;
  if (!client) throw new Error("No se pudo cargar la conexión de pagos.");
  const { data, error } = await client.rpc("obtener_configuracion_pago");
  if (error) throw error;
  paymentConfig = data?.[0];
  if (!paymentConfig) throw new Error("No se encontró la configuración de pagos.");
  return paymentConfig;
}

function convertedTotal() {
  if (!selectedTrip || !paymentConfig) return null;
  const quantity = Number(purchaseForm.elements.cantidad.value);
  const paymentCurrency = purchaseForm.elements.monedaPago.value;
  const baseCurrency = selectedTrip.moneda.trim();
  const baseTotal = Number(selectedTrip.precio) * quantity;
  const rate = Number(paymentConfig.tipo_cambio_nio_usd);
  if (paymentCurrency === baseCurrency) return baseTotal;
  return baseCurrency === "NIO" ? baseTotal / rate : baseTotal * rate;
}

function updatePurchaseTotal() {
  if (!selectedTrip || !paymentConfig) return;
  const currency = purchaseForm.elements.monedaPago.value;
  const total = convertedTotal();
  const quantity = Number(purchaseForm.elements.cantidad.value);
  const rate = Number(paymentConfig.tipo_cambio_nio_usd);
  purchaseTotal.innerHTML = `
    <span>Total por ${quantity} pasajero${quantity === 1 ? "" : "s"}</span>
    <strong>${money(total, currency)}</strong>
    <small>Tipo de cambio aplicado: C$ ${rate.toFixed(4)} por US$ 1.00</small>`;
}

async function openPurchase(trip, passengers = 1) {
  selectedTrip = trip;
  purchaseForm.reset();
  setStatus(purchaseStatus);
  const quantity = Math.max(1, Math.min(Number(passengers), Number(trip.cupos_disponibles), 10));
  purchaseForm.elements.cantidad.value = String(quantity);
  purchaseForm.elements.monedaPago.value = trip.moneda.trim();
  [...purchaseForm.elements.cantidad.options].forEach((option) => {
    option.disabled = Number(option.value) > Number(trip.cupos_disponibles);
  });
  purchaseSummary.innerHTML = `
    <strong>${tripRoute(trip)}</strong>
    <span>${trip.cooperativa} · ${ticketTime.format(new Date(trip.salida))}</span>
    <span>${money(trip.precio, trip.moneda.trim())} por pasajero · ${trip.cupos_disponibles} cupos</span>`;
  startPayment.disabled = true;
  purchaseDialog.showModal();

  try {
    const config = await getPaymentConfig();
    updatePurchaseTotal();
    if (config.pagos_habilitados) {
      startPayment.disabled = false;
    } else {
      setStatus(
        purchaseStatus,
        "El formulario está listo. El cobro se habilitará cuando Tilopay apruebe y entregue las credenciales del comercio."
      );
    }
  } catch (error) {
    setStatus(purchaseStatus, error.message || "No se pudo cargar la configuración de pago.", true);
  }
}

window.addEventListener("vamonosya:purchase", (event) => {
  openPurchase(event.detail.trip, event.detail.passengers);
});

document.querySelector("#closePurchase").addEventListener("click", () => purchaseDialog.close());
purchaseForm.elements.cantidad.addEventListener("change", updatePurchaseTotal);
purchaseForm.elements.monedaPago.addEventListener("change", updatePurchaseTotal);

purchaseForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  if (!selectedTrip || !purchaseForm.reportValidity()) return;
  startPayment.disabled = true;
  setStatus(purchaseStatus, "Preparando tu reserva y el pago seguro…");

  const digits = purchaseForm.elements.telefono.value.replace(/\D/g, "");
  const phone = `${purchaseForm.elements.codigoPais.value}${digits}`;
  try {
    const { data, error } = await window.vamonosyaSupabase.functions.invoke("crear-pago", {
      body: {
        viaje_id: selectedTrip.id,
        nombre_completo: purchaseForm.elements.nombreCompleto.value.trim(),
        correo: purchaseForm.elements.correo.value.trim(),
        telefono: phone,
        cantidad: Number(purchaseForm.elements.cantidad.value),
        moneda_pago: purchaseForm.elements.monedaPago.value,
        direccion: purchaseForm.elements.direccion.value.trim(),
        ciudad: purchaseForm.elements.ciudad.value.trim(),
        departamento: purchaseForm.elements.departamento.value
      }
    });
    if (error) throw error;
    if (!data?.checkout_url || !data?.numero_orden || !data?.clave_consulta) {
      throw new Error(data?.error || "El procesador no devolvió el enlace de pago.");
    }
    sessionStorage.setItem(`vamonosya:compra:${data.numero_orden}`, data.clave_consulta);
    window.location.assign(data.checkout_url);
  } catch (error) {
    console.error("No se pudo iniciar el pago:", error);
    setStatus(
      purchaseStatus,
      error?.context?.body?.error || error.message || "No se pudo iniciar el pago. Inténtalo nuevamente.",
      true
    );
    startPayment.disabled = !paymentConfig?.pagos_habilitados;
  }
});

function detailRow(term, description) {
  const dt = document.createElement("dt");
  const dd = document.createElement("dd");
  dt.textContent = term;
  dd.textContent = description;
  return [dt, dd];
}

async function drawQr(url) {
  if (typeof window.QRCode !== "function") throw new Error("No se pudo cargar el generador QR.");
  const holder = document.createElement("div");
  new window.QRCode(holder, {
    text: url,
    width: 220,
    height: 220,
    colorDark: "#101b38",
    colorLight: "#ffffff",
    correctLevel: window.QRCode.CorrectLevel.M
  });
  const generated = holder.querySelector("canvas, img");
  if (!generated) throw new Error("No se pudo generar el código QR.");
  if (generated instanceof HTMLImageElement && !generated.complete) {
    await new Promise((resolve, reject) => {
      generated.addEventListener("load", resolve, { once: true });
      generated.addEventListener("error", reject, { once: true });
    });
  }
  const context = ticketQr.getContext("2d");
  context.clearRect(0, 0, ticketQr.width, ticketQr.height);
  context.drawImage(generated, 0, 0, ticketQr.width, ticketQr.height);
}

async function renderTicket(ticket, verificationOnly = false) {
  currentTicket = ticket;
  const token = ticket.token_verificacion || new URLSearchParams(location.search).get("ticket");
  const url = new URL(window.location.href);
  url.search = "";
  url.searchParams.set("ticket", token);
  url.hash = "";
  currentTicketUrl = url.toString();

  document.querySelector("#ticketRoute").textContent = `${ticket.origen} → ${ticket.destino}`;
  document.querySelector("#ticketNumber").textContent = ticket.numero_boleto;
  const validity = document.querySelector("#ticketValidity");
  validity.textContent = ticket.estado === "valido" ? "Boleto válido" : `Boleto ${ticket.estado}`;
  validity.classList.toggle("invalid", ticket.estado !== "valido");
  const details = document.querySelector("#ticketDetails");
  const rows = [
    detailRow("Pasajero", ticket.nombre_completo),
    detailRow("Cooperativa", ticket.cooperativa),
    detailRow("Salida", ticketTime.format(new Date(ticket.salida))),
    detailRow("Terminal", `${ticket.terminal_origen} → ${ticket.terminal_destino}`),
    detailRow("Pasajeros", String(ticket.cantidad))
  ];
  if (!verificationOnly && ticket.total_pago != null) {
    rows.push(detailRow("Total pagado", money(ticket.total_pago, ticket.moneda_pago)));
  }
  details.replaceChildren(...rows.flat());
  const shareMessage = `Tu boleto VamonosYa ${ticket.numero_boleto}: ${currentTicketUrl}`;
  document.querySelector("#smsTicket").href = `sms:?body=${encodeURIComponent(shareMessage)}`;
  document.querySelector("#whatsappTicket").href = `https://wa.me/?text=${encodeURIComponent(shareMessage)}`;
  setStatus(
    ticketStatus,
    verificationOnly
      ? "Boleto verificado en VamonosYa."
      : "El enlace abrirá un mensaje prellenado. Elige el destinatario y confirma el envío en SMS o WhatsApp."
  );
  ticketDialog.showModal();
  await drawQr(currentTicketUrl);
}

async function loadPaidTicket(orderNumber) {
  const secret = sessionStorage.getItem(`vamonosya:compra:${orderNumber}`);
  if (!secret) throw new Error("No encontramos la clave de esta compra en el dispositivo. Revisa el correo del boleto.");
  const { data, error } = await window.vamonosyaSupabase.rpc("obtener_boleto", {
    p_numero_orden: orderNumber,
    p_clave_consulta: secret
  });
  if (error) throw error;
  if (!data?.[0]) throw new Error("El pago todavía no ha generado un boleto.");
  await renderTicket(data[0]);
}

async function verifyTicket(token) {
  const { data, error } = await window.vamonosyaSupabase.rpc("verificar_boleto", { p_token: token });
  if (error) throw error;
  if (!data?.[0]) throw new Error("El boleto no existe o fue anulado.");
  await renderTicket({ ...data[0], token_verificacion: token }, true);
}

function showPageMessage(message, error = false) {
  const element = document.querySelector("#searchNotice");
  element.textContent = message;
  element.classList.add("visible");
  element.classList.toggle("error", error);
  element.scrollIntoView({ behavior: "smooth", block: "center" });
}

async function handlePaymentReturn() {
  const params = new URLSearchParams(window.location.search);
  const ticketToken = params.get("ticket");
  const payment = params.get("pago");
  const order = params.get("orden");
  try {
    if (ticketToken) await verifyTicket(ticketToken);
    else if (payment === "exito" && order) await loadPaidTicket(order);
    else if (payment === "rechazado") showPageMessage("El pago fue rechazado. No se realizó ningún cargo confirmado.", true);
    else if (payment === "revision") showPageMessage("El pago requiere revisión. No compres nuevamente hasta que confirmemos su estado.", true);
    else if (payment === "pendiente") showPageMessage("El pago aún no pudo confirmarse. Revisa tu correo o inténtalo nuevamente más tarde.", true);
  } catch (error) {
    showPageMessage(error.message || "No se pudo recuperar el boleto.", true);
  }
}

function wrapCanvasText(context, text, x, y, maxWidth, lineHeight) {
  const words = String(text).split(/\s+/);
  let line = "";
  let currentY = y;
  for (const word of words) {
    const next = `${line}${word} `;
    if (context.measureText(next).width > maxWidth && line) {
      context.fillText(line.trim(), x, currentY);
      line = `${word} `;
      currentY += lineHeight;
    } else {
      line = next;
    }
  }
  context.fillText(line.trim(), x, currentY);
  return currentY;
}

async function downloadTicketImage() {
  if (!currentTicket) return;
  const canvas = document.createElement("canvas");
  canvas.width = 1200;
  canvas.height = 1650;
  const context = canvas.getContext("2d");
  context.fillStyle = "#f5f7fc";
  context.fillRect(0, 0, canvas.width, canvas.height);
  context.fillStyle = "#ffffff";
  context.roundRect(80, 70, 1040, 1510, 36);
  context.fill();
  context.fillStyle = "#174be8";
  context.font = "bold 62px Arial";
  context.fillText("VamonosYa", 140, 170);
  context.fillStyle = "#16a266";
  context.font = "bold 32px Arial";
  context.fillText(currentTicket.estado === "valido" ? "BOLETO VÁLIDO" : currentTicket.estado.toUpperCase(), 140, 235);
  context.fillStyle = "#101b38";
  context.font = "bold 52px Arial";
  wrapCanvasText(context, `${currentTicket.origen} → ${currentTicket.destino}`, 140, 340, 920, 62);
  const lines = [
    ["Pasajero", currentTicket.nombre_completo],
    ["Cooperativa", currentTicket.cooperativa],
    ["Salida", ticketTime.format(new Date(currentTicket.salida))],
    ["Terminal", `${currentTicket.terminal_origen} → ${currentTicket.terminal_destino}`],
    ["Pasajeros", currentTicket.cantidad],
    ["Boleto", currentTicket.numero_boleto]
  ];
  let y = 485;
  for (const [label, value] of lines) {
    context.fillStyle = "#667085";
    context.font = "24px Arial";
    context.fillText(String(label).toUpperCase(), 140, y);
    context.fillStyle = "#101b38";
    context.font = "bold 31px Arial";
    y = wrapCanvasText(context, value, 140, y + 43, 920, 40) + 90;
  }
  context.drawImage(ticketQr, 440, 1130, 320, 320);
  context.fillStyle = "#667085";
  context.font = "24px Arial";
  context.textAlign = "center";
  context.fillText("Presenta este código QR al abordar", 600, 1500);
  const link = document.createElement("a");
  link.download = `${currentTicket.numero_boleto}.png`;
  link.href = canvas.toDataURL("image/png");
  link.click();
}

document.querySelector("#closeTicket").addEventListener("click", () => ticketDialog.close());
document.querySelector("#downloadTicket").addEventListener("click", downloadTicketImage);
document.querySelector("#printTicket").addEventListener("click", () => window.print());
document.querySelector("#shareTicket").addEventListener("click", async () => {
  if (!currentTicketUrl) return;
  if (navigator.share) {
    await navigator.share({ title: `Boleto ${currentTicket?.numero_boleto ?? "VamonosYa"}`, url: currentTicketUrl }).catch(() => undefined);
  } else {
    await navigator.clipboard.writeText(currentTicketUrl);
    setStatus(ticketStatus, "Enlace del boleto copiado.");
  }
});

handlePaymentReturn();
