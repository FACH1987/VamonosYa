const purchaseDialog = document.querySelector("#purchaseDialog");
const purchaseForm = document.querySelector("#purchaseForm");
const purchaseStatus = document.querySelector("#purchaseStatus");
const purchaseSummary = document.querySelector("#purchaseTripSummary");
const purchaseTotal = document.querySelector("#purchaseTotal");
const startPayment = document.querySelector("#startPayment");
const seatSelection = document.querySelector("#seatSelection");
const seatSelectionHelp = document.querySelector("#seatSelectionHelp");
const availableSeatsElement = document.querySelector("#availableSeats");
const ticketDialog = document.querySelector("#ticketDialog");
const ticketStatus = document.querySelector("#ticketStatus");
const ticketQr = document.querySelector("#ticketQr");
const reservationDialog = document.querySelector("#reservationDialog");
const reservationStatus = document.querySelector("#reservationStatus");
const reservationQr = document.querySelector("#reservationQr");
const cancelReservationButton = document.querySelector("#cancelReservation");
const emailReservationButton = document.querySelector("#emailReservation");
const downloadReservationButton = document.querySelector("#downloadReservation");
const ticketTime = new Intl.DateTimeFormat("es-NI", {
  timeZone: "America/Managua",
  dateStyle: "full",
  timeStyle: "short"
});

let selectedTrip = null;
let currentTicket = null;
let currentTicketUrl = "";
let currentReservation = null;
let currentReservationUrl = "";
let availableSeats = [];
let selectedSeats = new Set();
let seatsLoaded = false;
let paymentInProgress = false;
let purchaseRequestId = 0;
let seatAvailabilityTimer = null;
let seatRefreshInProgress = false;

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

function updatePurchaseTotal() {
  if (!selectedTrip) return;
  const currency = selectedTrip.moneda.trim();
  const quantity = Number(purchaseForm.elements.cantidad.value);
  const total = Number(selectedTrip.precio) * quantity;
  purchaseTotal.innerHTML = `
    <span>Total a pagar presencialmente por ${quantity} pasajero${quantity === 1 ? "" : "s"}</span>
    <strong>${money(total, currency)}</strong>
    <small>La cooperativa confirmará el pago antes del abordaje.</small>`;
}

function updatePaymentButton() {
  const quantity = Number(purchaseForm.elements.cantidad.value);
  startPayment.disabled = paymentInProgress
    || !seatsLoaded
    || selectedSeats.size !== quantity;
}

function renderAvailableSeats() {
  const quantity = Number(purchaseForm.elements.cantidad.value);
  availableSeatsElement.replaceChildren(...availableSeats.map((seat) => {
    const button = document.createElement("button");
    const selected = selectedSeats.has(seat);
    button.type = "button";
    button.className = "seat-button";
    button.textContent = String(seat);
    button.setAttribute("aria-label", `Asiento ${seat}`);
    button.setAttribute("aria-pressed", String(selected));
    button.disabled = !selected && selectedSeats.size >= quantity;
    if (selected) button.classList.add("selected");
    button.addEventListener("click", () => {
      if (selectedSeats.has(seat)) selectedSeats.delete(seat);
      else if (selectedSeats.size < quantity) selectedSeats.add(seat);
      renderAvailableSeats();
      const count = selectedSeats.size;
      seatSelectionHelp.textContent = count === quantity
        ? `${count} asiento${count === 1 ? "" : "s"} seleccionado${count === 1 ? "" : "s"}.`
        : `Selecciona ${quantity - count} asiento${quantity - count === 1 ? "" : "s"} más.`;
      updatePaymentButton();
    });
    return button;
  }));
  if (!availableSeats.length) {
    seatSelectionHelp.textContent = "No quedan asientos disponibles para este viaje.";
  } else if (selectedSeats.size !== quantity) {
    seatSelectionHelp.textContent = `Selecciona ${quantity} asiento${quantity === 1 ? "" : "s"}.`;
  }
  updatePaymentButton();
}

async function loadAvailableSeats(tripId, requestId, { quiet = false } = {}) {
  if (!quiet) {
    seatsLoaded = false;
    seatSelection.disabled = true;
    seatSelection.hidden = false;
    seatSelectionHelp.textContent = "Cargando asientos disponibles…";
    availableSeatsElement.replaceChildren();
  }
  const { data, error } = await window.vamonosyaSupabase.rpc("listar_asientos_disponibles", {
    p_viaje_id: tripId
  });
  if (requestId !== purchaseRequestId) return;
  if (error) throw error;
  availableSeats = (data ?? []).map(({ numero_asiento }) => Number(numero_asiento));
  const availableSeatNumbers = new Set(availableSeats);
  const previousSelectionSize = selectedSeats.size;
  selectedSeats = new Set([...selectedSeats].filter((seat) => availableSeatNumbers.has(seat)));
  const removedSelectedSeat = selectedSeats.size < previousSelectionSize;
  [...purchaseForm.elements.cantidad.options].forEach((option) => {
    option.disabled = Number(option.value) > availableSeats.length;
  });
  if (availableSeats.length < Number(purchaseForm.elements.cantidad.value)) {
    purchaseForm.elements.cantidad.value = String(Math.max(1, availableSeats.length));
    selectedSeats.clear();
  }
  seatsLoaded = true;
  seatSelection.disabled = false;
  renderAvailableSeats();
  if (removedSelectedSeat) {
    seatSelectionHelp.textContent = "Uno de tus asientos acaba de ser reservado. Elige otro disponible.";
  }
}

function stopSeatAvailabilityRefresh() {
  if (seatAvailabilityTimer !== null) {
    window.clearInterval(seatAvailabilityTimer);
    seatAvailabilityTimer = null;
  }
}

function startSeatAvailabilityRefresh() {
  stopSeatAvailabilityRefresh();
  seatAvailabilityTimer = window.setInterval(async () => {
    if (!purchaseDialog.open || !selectedTrip || paymentInProgress || seatRefreshInProgress) return;
    const requestId = purchaseRequestId;
    seatRefreshInProgress = true;
    try {
      await loadAvailableSeats(selectedTrip.id, requestId, { quiet: true });
    } catch (error) {
      console.error("No se pudo actualizar la disponibilidad de asientos:", error.message);
    } finally {
      seatRefreshInProgress = false;
    }
  }, 5_000);
}

async function openPurchase(trip, passengers = 1) {
  if (paymentInProgress) {
    if (!purchaseDialog.open) purchaseDialog.showModal();
    setStatus(purchaseStatus, "Estamos preparando la reserva anterior. Espera un momento.");
    return;
  }
  stopSeatAvailabilityRefresh();
  const requestId = ++purchaseRequestId;
  selectedTrip = trip;
  purchaseForm.reset();
  selectedSeats = new Set();
  availableSeats = [];
  seatsLoaded = false;
  paymentInProgress = false;
  setStatus(purchaseStatus);
  const quantity = Math.max(1, Math.min(Number(passengers), Number(trip.cupos_disponibles), 10));
  purchaseForm.elements.cantidad.value = String(quantity);
  purchaseSummary.innerHTML = `
    <strong>${tripRoute(trip)}</strong>
    <span>${trip.cooperativa} · ${ticketTime.format(new Date(trip.salida))}</span>
    <span>${money(trip.precio, trip.moneda.trim())} por pasajero · placa ${trip.placa} · ${trip.cupos_disponibles} asientos disponibles</span>`;
  seatSelection.disabled = true;
  seatSelection.hidden = false;
  seatSelectionHelp.textContent = "Cargando asientos disponibles…";
  updatePaymentButton();
  purchaseDialog.showModal();

  try {
    await loadAvailableSeats(trip.id, requestId);
    if (requestId !== purchaseRequestId) return;
    updatePurchaseTotal();
    updatePaymentButton();
    startSeatAvailabilityRefresh();
  } catch (error) {
    if (requestId !== purchaseRequestId) return;
    setStatus(purchaseStatus, error.message || "No se pudieron cargar los asientos disponibles.", true);
    seatSelectionHelp.textContent = "No se pudieron cargar los asientos. Cierra y vuelve a abrir el viaje.";
  }
}

window.addEventListener("vamonosya:purchase", (event) => {
  openPurchase(event.detail.trip, event.detail.passengers);
});

document.querySelector("#closePurchase").addEventListener("click", () => purchaseDialog.close());
purchaseDialog.addEventListener("close", () => {
  stopSeatAvailabilityRefresh();
  purchaseRequestId += 1;
});
purchaseForm.elements.cantidad.addEventListener("change", () => {
  selectedSeats.clear();
  renderAvailableSeats();
  updatePurchaseTotal();
});
purchaseForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  if (!selectedTrip || !purchaseForm.reportValidity()) return;
  if (selectedSeats.size !== Number(purchaseForm.elements.cantidad.value)) {
    setStatus(purchaseStatus, "Selecciona un asiento distinto por cada pasajero.", true);
    return;
  }
  paymentInProgress = true;
  updatePaymentButton();
  setStatus(purchaseStatus, "Reservando tus asientos…");

  const digits = purchaseForm.elements.telefono.value.replace(/\D/g, "");
  const phone = `${purchaseForm.elements.codigoPais.value}${digits}`;
  try {
    const { data, error } = await window.vamonosyaSupabase.rpc("crear_reserva_presencial", {
      p_viaje_id: selectedTrip.id,
      p_nombre_completo: purchaseForm.elements.nombreCompleto.value.trim(),
      p_correo: purchaseForm.elements.correo.value.trim(),
      p_telefono: phone,
      p_cantidad: Number(purchaseForm.elements.cantidad.value),
      p_asientos: [...selectedSeats].sort((a, b) => a - b)
    });
    if (error) throw error;
    const reservation = data?.[0];
    if (!reservation?.numero_orden || !reservation?.clave_consulta) {
      throw new Error("No se pudo generar el comprobante de reserva.");
    }
    sessionStorage.setItem(`vamonosya:reserva:${reservation.numero_orden}`, reservation.clave_consulta);
    purchaseDialog.close();
    await loadReservation(reservation.numero_orden, reservation.clave_consulta);
    await sendReservationEmail();
    window.localStorage.setItem("vamonosya-trips-updated", String(Date.now()));
  } catch (error) {
    console.error("No se pudo crear la reserva:", error);
    setStatus(
      purchaseStatus,
      error.message || "No se pudo crear la reserva. Inténtalo nuevamente.",
      true
    );
    if (selectedTrip && purchaseDialog.open) {
      const requestId = purchaseRequestId;
      loadAvailableSeats(selectedTrip.id, requestId, { quiet: true }).catch((refreshError) => {
        console.error("No se pudieron recargar los asientos:", refreshError.message);
      });
    }
  } finally {
    paymentInProgress = false;
    updatePaymentButton();
  }
});

function detailRow(term, description) {
  const dt = document.createElement("dt");
  const dd = document.createElement("dd");
  dt.textContent = term;
  dd.textContent = description;
  return [dt, dd];
}

async function drawQr(url, canvas = ticketQr) {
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
  const context = canvas.getContext("2d");
  context.clearRect(0, 0, canvas.width, canvas.height);
  context.drawImage(generated, 0, 0, canvas.width, canvas.height);
}

function reservationStateLabel(state) {
  return {
    reservada: "Reserva sin pagar",
    pagada: "Pago presencial confirmado",
    abordada: "Pasajero abordó",
    cancelada: "Reserva cancelada",
    expirada: "Reserva expirada"
  }[state] ?? `Reserva ${state}`;
}

async function renderReservation(reservation) {
  currentReservation = reservation;
  const url = new URL(window.location.href);
  url.search = "";
  url.searchParams.set("reserva", reservation.numero_orden);
  url.searchParams.set("clave", reservation.clave_consulta);
  url.hash = "";
  currentReservationUrl = url.toString();

  document.querySelector("#reservationRoute").textContent = `${reservation.origen} → ${reservation.destino}`;
  const validity = document.querySelector("#reservationValidity");
  validity.textContent = reservationStateLabel(reservation.estado);
  validity.classList.toggle("invalid", ["cancelada", "expirada"].includes(reservation.estado));
  const rows = [
    detailRow("Reserva", reservation.numero_orden),
    detailRow("Pasajero", reservation.nombre_completo),
    detailRow("Cooperativa", reservation.cooperativa),
    detailRow("Salida", ticketTime.format(new Date(reservation.salida))),
    detailRow("Terminal", `${reservation.terminal_origen} → ${reservation.terminal_destino}`),
    detailRow("Asientos", (reservation.asientos ?? []).join(", ") || "No asignados"),
    detailRow("Total presencial", money(reservation.total, reservation.moneda.trim()))
  ];
  if (reservation.estado === "reservada") {
    rows.push(detailRow("Pagar antes de", ticketTime.format(new Date(reservation.expira_en))));
  }
  document.querySelector("#reservationDetails").replaceChildren(...rows.flat());
  document.querySelector("#reservationWarning").hidden = reservation.estado !== "reservada";
  cancelReservationButton.hidden = !reservation.puede_cancelar;
  setStatus(
    reservationStatus,
    reservation.estado === "reservada"
      ? "Reserva sin pagar. Debes pagar presencialmente antes de la hora indicada."
      : reservationStateLabel(reservation.estado),
    ["cancelada", "expirada"].includes(reservation.estado)
  );
  if (!reservationDialog.open) reservationDialog.showModal();
  try {
    await drawQr(currentReservationUrl, reservationQr);
  } catch (error) {
    console.error("No se pudo dibujar el QR de la reserva:", error.message);
  }
}

async function loadReservation(orderNumber, secret = null) {
  const key = secret || sessionStorage.getItem(`vamonosya:reserva:${orderNumber}`);
  if (!key) throw new Error("Falta la clave segura de la reserva.");
  const { data, error } = await window.vamonosyaSupabase.rpc("obtener_reserva_presencial", {
    p_numero_orden: orderNumber,
    p_clave_consulta: key
  });
  if (error) throw error;
  if (!data?.[0]) throw new Error("La reserva no existe o el enlace no es válido.");
  sessionStorage.setItem(`vamonosya:reserva:${orderNumber}`, key);
  await renderReservation({ ...data[0], clave_consulta: key });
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
    detailRow("Pasajeros", String(ticket.cantidad)),
    detailRow("Asientos", (ticket.asientos ?? []).join(", ") || "No asignados")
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

async function verifyTicket(token) {
  const { data, error } = await window.vamonosyaSupabase.rpc("verificar_boleto", { p_token: token });
  if (error) throw error;
  if (!data?.[0]) throw new Error("El boleto no existe o fue anulado.");
  const { data: seatData, error: seatError } = await window.vamonosyaSupabase.rpc("verificar_asientos_boleto", {
    p_token: token
  });
  if (seatError) throw seatError;
  await renderTicket({
    ...data[0],
    asientos: seatData?.[0]?.asientos ?? [],
    token_verificacion: token
  }, true);
}

function showPageMessage(message, error = false) {
  const element = document.querySelector("#searchNotice");
  element.textContent = message;
  element.classList.add("visible");
  element.classList.toggle("error", error);
  element.scrollIntoView({ behavior: "smooth", block: "center" });
}

async function handlePageLinks() {
  const params = new URLSearchParams(window.location.search);
  const ticketToken = params.get("ticket");
  const reservationOrder = params.get("reserva");
  const reservationKey = params.get("clave");
  try {
    if (reservationOrder && reservationKey) await loadReservation(reservationOrder, reservationKey);
    else if (ticketToken) await verifyTicket(ticketToken);
  } catch (error) {
    showPageMessage(error.message || "No se pudo recuperar el comprobante.", true);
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

function reservationImageCanvas() {
  if (!currentReservation) throw new Error("No hay una reserva para generar el comprobante.");
  const canvas = document.createElement("canvas");
  canvas.width = 1200;
  canvas.height = 1900;
  const context = canvas.getContext("2d");
  context.fillStyle = "#f5f7fc";
  context.fillRect(0, 0, canvas.width, canvas.height);
  context.fillStyle = "#ffffff";
  context.beginPath();
  context.roundRect(70, 60, 1060, 1760, 38);
  context.fill();

  context.fillStyle = "#101b38";
  context.font = "bold 62px Arial";
  context.fillText("Vamonos", 130, 165);
  const brandWidth = context.measureText("Vamonos").width;
  context.fillStyle = "#174be8";
  context.fillText("Ya", 130 + brandWidth, 165);

  const invalid = ["cancelada", "expirada"].includes(currentReservation.estado);
  context.fillStyle = invalid ? "#fee4e2" : "#dff6e8";
  context.beginPath();
  context.roundRect(130, 205, 500, 62, 31);
  context.fill();
  context.fillStyle = invalid ? "#b42318" : "#087443";
  context.font = "bold 27px Arial";
  context.fillText(reservationStateLabel(currentReservation.estado).toUpperCase(), 155, 246);

  context.fillStyle = "#101b38";
  context.font = "bold 52px Arial";
  let y = wrapCanvasText(
    context,
    `${currentReservation.origen} → ${currentReservation.destino}`,
    130,
    350,
    940,
    62
  ) + 90;
  const lines = [
    ["Reserva", currentReservation.numero_orden],
    ["Pasajero", currentReservation.nombre_completo],
    ["Cooperativa", currentReservation.cooperativa],
    ["Salida", ticketTime.format(new Date(currentReservation.salida))],
    ["Terminal", `${currentReservation.terminal_origen} → ${currentReservation.terminal_destino}`],
    ["Asientos", (currentReservation.asientos ?? []).join(", ") || "No asignados"],
    ["Total presencial", money(currentReservation.total, currentReservation.moneda.trim())]
  ];
  if (currentReservation.estado === "reservada") {
    lines.push(["Pagar antes de", ticketTime.format(new Date(currentReservation.expira_en))]);
  }
  for (const [label, value] of lines) {
    context.fillStyle = "#667085";
    context.font = "23px Arial";
    context.fillText(String(label).toUpperCase(), 130, y);
    context.fillStyle = "#101b38";
    context.font = "bold 30px Arial";
    y = wrapCanvasText(context, value, 130, y + 40, 940, 38) + 66;
  }

  const qrSize = 330;
  const qrY = Math.min(Math.max(y + 10, 1280), 1410);
  context.drawImage(reservationQr, (canvas.width - qrSize) / 2, qrY, qrSize, qrSize);
  context.fillStyle = "#8a5a00";
  context.font = "bold 27px Arial";
  context.textAlign = "center";
  wrapCanvasText(
    context,
    currentReservation.estado === "reservada"
      ? "Reserva sin pagar. Debes pagar presencialmente."
      : reservationStateLabel(currentReservation.estado),
    canvas.width / 2,
    qrY + qrSize + 70,
    900,
    38
  );
  context.textAlign = "start";
  return canvas;
}

function canvasBlob(canvas) {
  return new Promise((resolve, reject) => {
    canvas.toBlob((blob) => {
      if (blob) resolve(blob);
      else reject(new Error("No se pudo generar la imagen de la reserva."));
    }, "image/png");
  });
}

async function reservationImageFile() {
  const blob = await canvasBlob(reservationImageCanvas());
  return new File([blob], `${currentReservation.numero_orden}.png`, { type: "image/png" });
}

async function downloadReservationImage() {
  if (!currentReservation) return;
  const canvas = reservationImageCanvas();
  const link = document.createElement("a");
  link.download = `${currentReservation.numero_orden}.png`;
  link.href = canvas.toDataURL("image/png");
  link.click();
}

async function reservationEmailErrorMessage(error) {
  const response = error?.context;
  if (response && typeof response.clone === "function") {
    const status = response.status;
    const details = await response.clone().json().catch(() => null);
    if (status === 404 || details?.code === "NOT_FOUND") {
      return "La función de correo enviar-reserva todavía no está desplegada en Supabase.";
    }
    const providerMessage = String(details?.error ?? details?.message ?? "");
    if (/api key is invalid/i.test(providerMessage)) {
      return "el servicio de correo no tiene una clave válida de Resend.";
    }
    if (/domain.*not verified|verify.*domain/i.test(providerMessage)) {
      return "el dominio del correo remitente todavía no está verificado en Resend.";
    }
    if (providerMessage) return providerMessage;
  }
  return error?.message || "No se pudo enviar el comprobante por correo.";
}

async function sendReservationEmail() {
  if (!currentReservation?.numero_orden || !currentReservation?.clave_consulta) return;
  emailReservationButton.disabled = true;
  setStatus(reservationStatus, "Enviando el comprobante al correo registrado…");
  try {
    const imageData = reservationImageCanvas().toDataURL("image/png").split(",")[1];
    const { data, error } = await window.vamonosyaSupabase.functions.invoke("enviar-reserva", {
      body: {
        numero_orden: currentReservation.numero_orden,
        clave_consulta: currentReservation.clave_consulta,
        imagen_base64: imageData
      }
    });
    if (error) throw error;
    const prefix = data?.ya_enviado ? "El comprobante ya había sido enviado" : "Comprobante enviado";
    setStatus(
      reservationStatus,
      `${prefix} a ${currentReservation.correo}. Reserva sin pagar; debes pagar presencialmente.`
    );
  } catch (error) {
    console.error("No se pudo enviar el comprobante por correo:", error);
    const reason = await reservationEmailErrorMessage(error);
    setStatus(
      reservationStatus,
      `La reserva está confirmada, pero el correo no pudo enviarse: ${reason} Puedes descargar o compartir la imagen.`,
      true
    );
  } finally {
    emailReservationButton.disabled = false;
  }
}

async function downloadTicketImage() {
  if (!currentTicket) return;
  const canvas = document.createElement("canvas");
  canvas.width = 1200;
  canvas.height = 1780;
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
    ["Asientos", (currentTicket.asientos ?? []).join(", ") || "No asignados"],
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
  context.drawImage(ticketQr, 440, 1240, 320, 320);
  context.fillStyle = "#667085";
  context.font = "24px Arial";
  context.textAlign = "center";
  context.fillText("Presenta este código QR al abordar", 600, 1610);
  const link = document.createElement("a");
  link.download = `${currentTicket.numero_boleto}.png`;
  link.href = canvas.toDataURL("image/png");
  link.click();
}

document.querySelector("#closeTicket").addEventListener("click", () => ticketDialog.close());
document.querySelector("#closeReservation").addEventListener("click", () => reservationDialog.close());
cancelReservationButton.addEventListener("click", async () => {
  if (!currentReservation?.puede_cancelar) return;
  if (!window.confirm("¿Quieres cancelar esta reserva y liberar los asientos?")) return;
  cancelReservationButton.disabled = true;
  try {
    const { error } = await window.vamonosyaSupabase.rpc("cancelar_reserva_presencial", {
      p_numero_orden: currentReservation.numero_orden,
      p_clave_consulta: currentReservation.clave_consulta
    });
    if (error) throw error;
    await loadReservation(currentReservation.numero_orden, currentReservation.clave_consulta);
    window.localStorage.setItem("vamonosya-trips-updated", String(Date.now()));
  } catch (error) {
    setStatus(reservationStatus, error.message || "No se pudo cancelar la reserva.", true);
  } finally {
    cancelReservationButton.disabled = false;
  }
});
document.querySelector("#shareReservation").addEventListener("click", async () => {
  if (!currentReservation) return;
  try {
    const file = await reservationImageFile();
    const imageOnly = { files: [file] };
    if (navigator.share && navigator.canShare?.(imageOnly)) {
      await navigator.share(imageOnly);
    } else {
      await downloadReservationImage();
      setStatus(reservationStatus, "La imagen fue descargada. Ya puedes adjuntarla en WhatsApp, Mensajes o correo.");
    }
  } catch (error) {
    if (error?.name !== "AbortError") {
      setStatus(reservationStatus, error.message || "No se pudo compartir la imagen.", true);
    }
  }
});
emailReservationButton.addEventListener("click", sendReservationEmail);
downloadReservationButton.addEventListener("click", downloadReservationImage);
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

handlePageLinks();
