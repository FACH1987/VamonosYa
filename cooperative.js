(() => {
  const baseClient = window.vamonosyaSupabase;
  const supabaseConfig = window.VAMONOSYA_SUPABASE_CONFIG;
  const standalonePortal = document.documentElement.classList.contains("cooperative-portal-mode")
    || document.documentElement.classList.contains("operator-standalone");
  const dialog = document.querySelector("#cooperativeDialog");
  const accountButton = document.querySelector("#accountButton");
  const registrationShortcut = document.querySelector("#operatorRegistrationShortcut");
  const status = document.querySelector("#cooperativeStatus");
  const loginForm = document.querySelector("#cooperativeLogin");
  const registrationForm = document.querySelector("#cooperativeRegistration");
  const setupForm = document.querySelector("#cooperativeSetup");
  const documentsForm = document.querySelector("#cooperativeDocumentsUpdate");
  const documentsSection = document.querySelector("#cooperativeDocumentsSection");
  const authorizationStatus = document.querySelector("#cooperativeAuthorizationStatus");
  const dashboard = document.querySelector("#cooperativeDashboard");
  const tripsList = document.querySelector("#cooperativeTrips");
  const reservationsList = document.querySelector("#cooperativeReservations");
  const refreshReservationsButton = document.querySelector("#refreshCooperativeReservations");
  const tripForm = document.querySelector("#cooperativeTripForm");
  const tripFormTitle = document.querySelector("#cooperativeTripFormTitle");
  const saveTripButton = document.querySelector("#saveCooperativeTrip");
  const cancelTripEdit = document.querySelector("#cancelTripEdit");
  const sessionSelect = document.querySelector("#cooperativeSessionSelect");
  const sessionRegistryKey = "vamonosya-cooperative-sessions-v1";
  const activeSessionKey = "vamonosya-active-cooperative-session-v1";
  const tripsUpdatedKey = "vamonosya-trips-updated";
  const sessionClients = new Map();
  const maxDocumentSize = 5 * 1024 * 1024;
  const documentExtensions = new Map([
    ["image/jpeg", "jpg"],
    ["image/png", "png"],
    ["image/webp", "webp"]
  ]);
  const tripDate = new Intl.DateTimeFormat("es-NI", {
    timeZone: "America/Managua",
    dateStyle: "medium",
    timeStyle: "short"
  });
  let client = baseClient;
  let cooperative = null;
  let busy = false;
  let departmentsRequest;
  let terminalsRequest;
  let sessions = readSessions();
  let activeSessionId = window.localStorage.getItem(activeSessionKey) || "";

  function readSessions() {
    try {
      const stored = JSON.parse(window.localStorage.getItem(sessionRegistryKey) || "[]");
      return Array.isArray(stored) ? stored.filter((session) => session?.id && session?.email) : [];
    } catch {
      return [];
    }
  }

  function saveSessions() {
    window.localStorage.setItem(sessionRegistryKey, JSON.stringify(sessions));
    if (activeSessionId) window.localStorage.setItem(activeSessionKey, activeSessionId);
    else window.localStorage.removeItem(activeSessionKey);
  }

  function notifyPublicTripsChanged() {
    window.localStorage.setItem(tripsUpdatedKey, String(Date.now()));
  }

  function sessionIdForEmail(email) {
    let hash = 2166136261;
    for (const character of email.trim().toLowerCase()) {
      hash ^= character.charCodeAt(0);
      hash = Math.imul(hash, 16777619);
    }
    return `coop-${(hash >>> 0).toString(16)}`;
  }

  function clientForSession(id) {
    if (id === "legacy") return baseClient;
    if (sessionClients.has(id)) return sessionClients.get(id);
    if (!window.supabase || !supabaseConfig) return null;
    const sessionClient = window.supabase.createClient(
      supabaseConfig.url,
      supabaseConfig.publishableKey,
      {
        auth: {
          storageKey: `vamonosya-cooperative-auth-${id}`,
          persistSession: true,
          autoRefreshToken: true,
          detectSessionInUrl: false
        }
      }
    );
    sessionClients.set(id, sessionClient);
    return sessionClient;
  }

  function clientForEmail(email) {
    const id = sessionIdForEmail(email);
    return { id, client: clientForSession(id) };
  }

  function renderSessionSelector() {
    sessionSelect.replaceChildren(...sessions.map((session) => (
      new Option(session.name || session.email, session.id)
    )));
    sessionSelect.value = activeSessionId;
    sessionSelect.disabled = sessions.length < 2;
  }

  function rememberSession(id, user, sessionClient) {
    const email = user.email?.trim().toLowerCase();
    if (!email) throw new Error("La cuenta autenticada no tiene un correo válido.");
    const existing = sessions.find((session) => session.id === id);
    if (existing) existing.email = email;
    else sessions.push({ id, email, name: email });
    sessionClients.set(id, sessionClient);
    activeSessionId = id;
    client = sessionClient;
    saveSessions();
    renderSessionSelector();
  }

  function nameActiveSession(name) {
    const active = sessions.find((session) => session.id === activeSessionId);
    if (!active || !name) return;
    active.name = name;
    saveSessions();
    renderSessionSelector();
  }

  async function activateSession(id) {
    const nextClient = clientForSession(id);
    if (!nextClient) throw new Error("No se pudo abrir la sesión seleccionada.");
    const { data, error } = await nextClient.auth.getSession();
    if (error) throw error;
    if (!data.session?.user) throw new Error("La sesión seleccionada expiró. Inicia sesión nuevamente.");
    activeSessionId = id;
    client = nextClient;
    cooperative = null;
    saveSessions();
    renderSessionSelector();
  }

  function setStatus(message = "", error = false) {
    status.textContent = message;
    status.classList.toggle("error", error);
  }

  function setPasswordVisibility(button, visible) {
    const input = document.querySelector(`#${button.getAttribute("aria-controls")}`);
    if (!input) return;
    input.type = visible ? "text" : "password";
    button.textContent = visible ? "Ocultar" : "Mostrar";
    button.setAttribute("aria-label", visible ? "Ocultar contraseña" : "Mostrar contraseña");
    button.setAttribute("aria-pressed", String(visible));
  }

  function resetPasswordVisibility(root = dialog) {
    root.querySelectorAll("[data-password-toggle]").forEach((button) => {
      setPasswordVisibility(button, false);
    });
  }

  async function currentUser() {
    const { data, error } = await client.auth.getSession();
    if (error) throw error;
    return data.session?.user ?? null;
  }

  function show(view, message = "", error = false) {
    loginForm.hidden = view !== "login";
    registrationForm.hidden = view !== "registration";
    setupForm.hidden = view !== "setup";
    dashboard.hidden = view !== "dashboard";
    setStatus(message, error);
  }

  function friendlyError(error) {
    const message = error?.message ?? "No se pudo completar la operación.";
    if (/invalid login credentials/i.test(message)) return "El correo o la contraseña no son correctos.";
    if (/email not confirmed/i.test(message)) return "Confirma tu correo antes de iniciar sesión.";
    if (/user already registered|already been registered/i.test(message)) return "Ese correo ya tiene una cuenta.";
    if (/correo o RUC ya está registrado/i.test(message)) {
      return "Ese correo o RUC ya pertenece a otra cooperativa. Usa datos diferentes para la nueva cuenta.";
    }
    if (/duplicate key|unique constraint/i.test(message)) return "Ese correo, RUC o placa ya está registrado.";
    if (/row-level security|storage/i.test(message)) return "No se pudieron guardar los documentos de la cooperativa.";
    if (/documentos estén vigentes|documentos vigentes|vigencia/i.test(message)) {
      return "Revisa las fechas declaradas y vuelve a cargar los documentos vigentes.";
    }
    if (/boletos vendidos|pagos en curso/i.test(message)) {
      return "No se puede cambiar ni cancelar este viaje porque tiene boletos vendidos o pagos en curso.";
    }
    if (/password/i.test(message) && /characters|length|short/i.test(message)) {
      return "La contraseña debe tener al menos 12 caracteres.";
    }
    if (error instanceof TypeError || /fetch/i.test(message)) return "No se pudo conectar con Supabase.";
    return message;
  }

  function run(action, controls = []) {
    if (busy) return Promise.resolve();
    busy = true;
    controls.forEach((control) => { control.disabled = true; });
    return action().catch((error) => {
      console.error("Error en la cuenta de cooperativa:", error.message);
      setStatus(friendlyError(error), true);
    }).finally(() => {
      busy = false;
      controls.forEach((control) => { control.disabled = false; });
    });
  }

  function registrationPayload(form) {
    const values = Object.fromEntries(new FormData(form));
    return {
      email: values.correo.trim().toLowerCase(),
      nombre_responsable: values.nombreResponsable.trim()
    };
  }

  async function registerCooperative(payload) {
    const { data, error } = await client.rpc("registrar_cooperativa_verificada", {
      p_departamento_id: payload.departamento_id,
      p_razon_social: payload.razon_social,
      p_nombre_comercial: payload.nombre_comercial,
      p_ruc: payload.ruc,
      p_telefono: payload.telefono,
      p_nombre_responsable: payload.nombre_responsable,
      p_documento_ruc_path: payload.documento_ruc_path,
      p_permiso_alcaldia_path: payload.permiso_alcaldia_path,
      p_ruc_sin_vencimiento: payload.ruc_sin_vencimiento,
      p_vigencia_ruc_hasta: payload.vigencia_ruc_hasta,
      p_vigencia_permiso_alcaldia_hasta: payload.vigencia_permiso_alcaldia_hasta
    });
    if (error) throw error;
    return data?.[0];
  }

  function loadDepartments() {
    departmentsRequest ??= client
      .from("departamentos")
      .select("id,nombre")
      .order("nombre")
      .then(({ data, error }) => {
        if (error) throw error;
        const placeholder = new Option("Selecciona un departamento", "");
        const options = (data ?? []).map(({ id, nombre }) => new Option(nombre, String(id)));
        setupForm.elements.departamento.replaceChildren(placeholder, ...options);
      })
      .catch((error) => {
        departmentsRequest = null;
        throw error;
      });
    return departmentsRequest;
  }

  function loadTerminals() {
    terminalsRequest ??= client
      .from("terminales")
      .select("id,nombre,destino_id,destinos(nombre)")
      .eq("activo", true)
      .order("nombre")
      .then(({ data, error }) => {
        if (error) throw error;
        const options = (data ?? []).map((terminal) => {
          const city = terminal.destinos?.nombre;
          const label = city ? `${city} — ${terminal.nombre}` : terminal.nombre;
          return new Option(label, String(terminal.id));
        });
        for (const field of [tripForm.elements.terminalOrigen, tripForm.elements.terminalDestino]) {
          const placeholder = new Option("Selecciona una terminal", "");
          field.replaceChildren(placeholder, ...options.map((option) => option.cloneNode(true)));
        }
      })
      .catch((error) => {
        terminalsRequest = null;
        throw error;
      });
    return terminalsRequest;
  }

  function documentExtension(file, label) {
    if (!file || file.size === 0) throw new Error(`Adjunta ${label}.`);
    const extension = documentExtensions.get(file.type);
    if (!extension) throw new Error(`${label} debe ser una imagen JPG, PNG o WebP.`);
    if (file.size > maxDocumentSize) throw new Error(`${label} no puede superar 5 MB.`);
    return extension;
  }

  async function uploadDocuments(userId, rucDocument, municipalPermit, allowNone = false) {
    if (allowNone && !rucDocument && !municipalPermit) {
      return {
        documento_ruc_path: null,
        permiso_alcaldia_path: null
      };
    }
    const rucExtension = documentExtension(rucDocument, "el documento del RUC");
    const permitExtension = documentExtension(municipalPermit, "el permiso de la Alcaldía");
    const folder = userId;
    const paths = {
      documento_ruc_path: `${folder}/ruc-${crypto.randomUUID()}.${rucExtension}`,
      permiso_alcaldia_path: `${folder}/permiso-alcaldia-${crypto.randomUUID()}.${permitExtension}`
    };
    const bucket = client.storage.from("cooperative-documents");
    const uploaded = [];

    try {
      for (const [path, file] of [
        [paths.documento_ruc_path, rucDocument],
        [paths.permiso_alcaldia_path, municipalPermit]
      ]) {
        const { error } = await bucket.upload(path, file, {
          cacheControl: "3600",
          contentType: file.type,
          upsert: false
        });
        if (error) throw error;
        uploaded.push(path);
      }
      return paths;
    } catch (error) {
      if (uploaded.length) {
        const { error: removeError } = await bucket.remove(uploaded);
        if (removeError) console.error("No se pudieron limpiar documentos incompletos:", removeError.message);
      }
      throw error;
    }
  }

  function localDateParts(date) {
    const parts = new Intl.DateTimeFormat("en-CA", {
      timeZone: "America/Managua",
      year: "numeric",
      month: "2-digit",
      day: "2-digit"
    }).formatToParts(date);
    const values = Object.fromEntries(parts.map(({ type, value }) => [type, value]));
    return { date: `${values.year}-${values.month}-${values.day}`, values };
  }

  function localTime(date) {
    const parts = new Intl.DateTimeFormat("en-GB", {
      timeZone: "America/Managua",
      hour: "2-digit",
      minute: "2-digit",
      hourCycle: "h23"
    }).formatToParts(date);
    const time = Object.fromEntries(parts.map(({ type, value }) => [type, value]));
    return `${time.hour}:${time.minute}`;
  }

  function updateDocumentDateState(form) {
    const noExpiry = form.elements.rucSinVencimiento.checked;
    if (form === setupForm) {
      const hasRucDocument = Boolean(form.elements.documentoRuc.files[0]);
      const hasPermit = Boolean(form.elements.permisoAlcaldia.files[0]);
      form.elements.documentoRuc.required = hasPermit;
      form.elements.permisoAlcaldia.required = hasRucDocument;
      form.elements.rucSinVencimiento.disabled = !hasRucDocument;
      form.elements.vigenciaRuc.disabled = !hasRucDocument || noExpiry;
      form.elements.vigenciaRuc.required = hasRucDocument && !noExpiry;
      form.elements.vigenciaPermiso.disabled = !hasPermit;
      form.elements.vigenciaPermiso.required = hasPermit;
      if (!hasRucDocument || noExpiry) form.elements.vigenciaRuc.value = "";
      if (!hasPermit) form.elements.vigenciaPermiso.value = "";
      return;
    }
    form.elements.vigenciaRuc.disabled = noExpiry;
    form.elements.vigenciaRuc.required = !noExpiry;
    if (noExpiry) form.elements.vigenciaRuc.value = "";
  }

  function documentValidity(data) {
    const hasRucDocument = Boolean(data.documento_ruc_path);
    const hasPermit = Boolean(data.permiso_alcaldia_path);
    if (!hasRucDocument && !hasPermit) return true;
    if (!hasRucDocument || !hasPermit) return false;
    const { date: today } = localDateParts(new Date());
    const rucValid = data.ruc_sin_vencimiento
      || (data.vigencia_ruc_hasta && data.vigencia_ruc_hasta >= today);
    const permitValid = data.vigencia_permiso_alcaldia_hasta
      && data.vigencia_permiso_alcaldia_hasta >= today;
    return Boolean(rucValid && permitValid);
  }

  function renderAuthorizationState() {
    const valid = documentValidity(cooperative);
    const authorized = cooperative.estado === "activa" && valid;
    const state = document.querySelector("#cooperativeState");
    state.textContent = cooperative.estado === "activa" && !valid
      ? "pendiente"
      : cooperative.estado;
    state.classList.toggle("active", authorized);
    authorizationStatus.classList.toggle("error", !authorized);
    const rucExpiry = cooperative.ruc_sin_vencimiento
      ? "sin vencimiento"
      : cooperative.vigencia_ruc_hasta ?? "sin fecha";
    const permitExpiry = cooperative.vigencia_permiso_alcaldia_hasta ?? "sin fecha";
    const expirySummary = `Vigencias declaradas — RUC: ${rucExpiry}; permiso: ${permitExpiry}.`;
    authorizationStatus.textContent = authorized
      ? cooperative.documento_ruc_path && cooperative.permiso_alcaldia_path
        ? `Documentos vigentes según las fechas declaradas. ${expirySummary} Ya puedes publicar y administrar viajes.`
        : "La cooperativa está activa. Ya puedes publicar y administrar viajes sin adjuntar documentos; puedes agregarlos después."
      : !valid
        ? `${expirySummary} La cooperativa no puede operar hasta actualizar las vigencias declaradas y cargar ambos documentos. La app no certifica su autenticidad.`
        : "La cooperativa no está autorizada para operar. Contacta al equipo de VamonosYa si consideras que se trata de un error.";
    documentsSection.open = !valid;
    tripForm.hidden = !authorized;
    return authorized;
  }

  function renderOwnTrip(trip) {
    const item = document.createElement("li");
    const title = document.createElement("strong");
    const details = document.createElement("span");
    const actions = document.createElement("div");
    actions.className = "coop-actions trip-actions";
    const price = new Intl.NumberFormat("es-NI", {
      style: "currency",
      currency: trip.moneda.trim()
    }).format(trip.precio);
    title.textContent = `${trip.origen} → ${trip.destino} · ${tripDate.format(new Date(trip.salida))}`;
    const info = [
      trip.horario_id ? "Se repite diariamente" : "Viaje único",
      `Llegada estimada ${tripDate.format(new Date(trip.llegada_estimada))}`,
      price,
      `placa ${trip.placa}`,
      `${trip.cupos_disponibles}/${trip.capacidad} asientos disponibles`,
      `conductor: ${trip.nombre_conductor}`
    ];
    if (trip.observaciones) info.push(trip.observaciones);
    details.textContent = info.join(" · ");

    const edit = document.createElement("button");
    edit.type = "button";
    edit.className = "account-button";
    edit.textContent = "Editar";
    edit.disabled = cooperative.estado !== "activa" || !documentValidity(cooperative);
    edit.addEventListener("click", () => beginTripEdit(trip));

    const remove = document.createElement("button");
    remove.type = "button";
    remove.className = "account-button";
    remove.textContent = "Eliminar";
    remove.addEventListener("click", () => {
      if (!window.confirm("¿Quieres cancelar este viaje? No se borrará el historial.")) return;
      run(async () => {
        const { error } = await client.rpc("eliminar_viaje", { p_viaje_id: trip.id });
        if (error) throw error;
        resetTripForm();
        await loadTrips();
        notifyPublicTripsChanged();
        setStatus("Viaje cancelado.");
      }, [remove]);
    });

    actions.append(edit, remove);
    item.append(title, details, actions);
    return item;
  }

  async function loadTrips() {
    const { data, error } = await client.rpc("listar_viajes_cooperativa", {
      p_limite: 200
    });
    if (error) throw error;
    const dataTrips = data ?? [];
    tripsList.replaceChildren(...dataTrips.map(renderOwnTrip));
    if (!dataTrips.length) {
      const empty = document.createElement("li");
      empty.textContent = "Todavía no hay próximos viajes publicados.";
      tripsList.append(empty);
    }
  }

  function reservationStateLabel(state) {
    return {
      reservada: "Pendiente de pago presencial",
      pagada: "Pago confirmado",
      abordada: "Abordaje confirmado",
      cancelada: "Cancelada",
      expirada: "Expirada"
    }[state] ?? state;
  }

  async function manageReservation(reservation, action) {
    const confirmations = {
      confirmar_pago: "¿Confirmas que la cooperativa recibió el pago presencial?",
      cancelar: "¿Quieres cancelar la reserva y liberar sus asientos?",
      marcar_abordaje: "¿Confirmas que el pasajero abordó el vehículo?"
    };
    if (!window.confirm(confirmations[action])) return;
    const { error } = await client.rpc("gestionar_reserva_presencial", {
      p_compra_id: reservation.compra_id,
      p_accion: action
    });
    if (error) throw error;
    await Promise.all([loadReservations(), loadTrips()]);
    notifyPublicTripsChanged();
    setStatus(action === "confirmar_pago"
      ? "Pago presencial confirmado."
      : action === "marcar_abordaje"
        ? "Abordaje registrado."
        : "Reserva cancelada y asientos liberados.");
  }

  function renderReservation(reservation) {
    const item = document.createElement("li");
    const title = document.createElement("strong");
    const details = document.createElement("span");
    const actions = document.createElement("div");
    actions.className = "coop-actions trip-actions";
    title.textContent = `${reservation.numero_orden} · ${reservation.origen} → ${reservation.destino}`;
    const info = [
      tripDate.format(new Date(reservation.salida)),
      reservationStateLabel(reservation.estado),
      `pasajero: ${reservation.nombre_completo}`,
      `asientos: ${(reservation.asientos ?? []).join(", ") || "liberados"}`,
      `${reservation.telefono} · ${reservation.correo}`,
      new Intl.NumberFormat("es-NI", {
        style: "currency",
        currency: reservation.moneda.trim()
      }).format(reservation.total)
    ];
    if (reservation.estado === "reservada") {
      info.push(`vence ${tripDate.format(new Date(reservation.expira_en))}`);
    }
    if (reservation.confirmado_en) {
      info.push(`pago confirmado por ${reservation.confirmado_por_nombre} el ${tripDate.format(new Date(reservation.confirmado_en))}`);
    }
    if (reservation.abordado_en) {
      info.push(`abordaje marcado por ${reservation.abordado_por_nombre} el ${tripDate.format(new Date(reservation.abordado_en))}`);
    }
    details.textContent = info.join(" · ");

    const addAction = (label, action, primary = false) => {
      const button = document.createElement("button");
      button.type = "button";
      button.className = primary ? "search-button" : "account-button";
      button.textContent = label;
      button.addEventListener("click", () => run(() => manageReservation(reservation, action), [button]));
      actions.append(button);
    };
    if (reservation.estado === "reservada") {
      addAction("Confirmar pago", "confirmar_pago", true);
      addAction("Cancelar", "cancelar");
    } else if (reservation.estado === "pagada") {
      addAction("Marcar abordaje", "marcar_abordaje", true);
      addAction("Cancelar", "cancelar");
    }

    item.append(title, details);
    if (actions.childElementCount) item.append(actions);
    return item;
  }

  async function loadReservations() {
    const { data, error } = await client.rpc("listar_reservas_cooperativa", { p_limite: 200 });
    if (error) throw error;
    const reservations = data ?? [];
    reservationsList.replaceChildren(...reservations.map(renderReservation));
    if (!reservations.length) {
      const empty = document.createElement("li");
      empty.textContent = "Todavía no hay reservas presenciales para los próximos viajes.";
      reservationsList.append(empty);
    }
  }

  function beginTripEdit(trip) {
    tripForm.hidden = false;
    tripForm.elements.viajeId.value = String(trip.id);
    tripForm.elements.horarioId.value = trip.horario_id ? String(trip.horario_id) : "";
    tripForm.elements.repetirDiariamente.checked = Boolean(trip.horario_id);
    tripForm.elements.terminalOrigen.value = String(trip.terminal_origen_id);
    tripForm.elements.terminalDestino.value = String(trip.terminal_destino_id);
    tripForm.elements.fechaServicio.value = trip.fecha_servicio;
    tripForm.elements.placa.value = trip.placa;
    tripForm.elements.capacidad.value = String(trip.capacidad);
    tripForm.elements.nombreConductor.value = trip.nombre_conductor;
    tripForm.elements.horaSalida.value = localTime(new Date(trip.salida));
    tripForm.elements.horaLlegada.value = localTime(new Date(trip.llegada_estimada));
    tripForm.elements.precio.value = String(trip.precio);
    tripForm.elements.moneda.value = trip.moneda.trim();
    tripForm.elements.observaciones.value = trip.observaciones ?? "";
    tripFormTitle.textContent = "Editar viaje";
    saveTripButton.textContent = "Guardar cambios";
    cancelTripEdit.hidden = false;
    tripForm.scrollIntoView({ behavior: "smooth", block: "start" });
  }

  function resetTripForm() {
    tripForm.reset();
    tripForm.elements.viajeId.value = "";
    tripForm.elements.horarioId.value = "";
    tripForm.elements.repetirDiariamente.checked = true;
    const { date: today } = localDateParts(new Date());
    tripForm.elements.fechaServicio.value = today;
    tripFormTitle.textContent = "Publicar un viaje";
    saveTripButton.textContent = "Publicar viaje";
    cancelTripEdit.hidden = true;
  }

  async function loadAccount(message = "") {
    const user = await currentUser();
    accountButton.textContent = user
      ? sessions.length > 1 ? "Mis cooperativas" : "Mi cooperativa"
      : "Acceso cooperativas";
    if (!user) {
      show("login", message);
      return;
    }

    const { data: profile, error: profileError } = await client
      .from("perfiles_cooperativa")
      .select("cooperativa_id,nombre_completo")
      .eq("usuario_id", user.id)
      .maybeSingle();
    if (profileError) throw profileError;

    if (!profile?.cooperativa_id) {
      await loadDepartments();
      setupForm.elements.nombreResponsable.value = profile?.nombre_completo ?? "";
      updateDocumentDateState(setupForm);
      show("setup", "Tu cuenta está activa. Registra la cooperativa; puedes omitir los documentos y agregarlos más adelante.");
      return;
    }

    const { data: account, error: cooperativeError } = await client
      .from("cooperativas")
      .select("id,nombre_comercial,estado,ruc_sin_vencimiento,vigencia_ruc_hasta,vigencia_permiso_alcaldia_hasta,documento_ruc_path,permiso_alcaldia_path")
      .eq("id", profile.cooperativa_id)
      .single();
    if (cooperativeError) throw cooperativeError;

    cooperative = account;
    nameActiveSession(account.nombre_comercial);
    document.querySelector("#cooperativeName").textContent = account.nombre_comercial;
    documentsForm.elements.rucSinVencimiento.checked = account.ruc_sin_vencimiento;
    documentsForm.elements.vigenciaRuc.value = account.vigencia_ruc_hasta ?? "";
    documentsForm.elements.vigenciaPermiso.value = account.vigencia_permiso_alcaldia_hasta ?? "";
    updateDocumentDateState(documentsForm);
    const authorized = renderAuthorizationState();
    await Promise.all([loadTrips(), loadReservations()]);
    if (authorized) await loadTerminals();
    show("dashboard", message || (authorized
      ? ""
      : documentValidity(cooperative)
        ? "Contacta al equipo de VamonosYa para revisar el estado de autorización."
        : "Actualiza las vigencias y vuelve a cargar los documentos antes de publicar viajes."));
  }

  async function logout() {
    const { error } = await client.auth.signOut({ scope: "local" });
    if (error) throw error;
    sessions = sessions.filter((session) => session.id !== activeSessionId);
    sessionClients.delete(activeSessionId);
    activeSessionId = sessions[0]?.id || "";
    cooperative = null;
    resetTripForm();
    saveSessions();
    renderSessionSelector();
    if (activeSessionId) {
      await activateSession(activeSessionId);
      await loadAccount("Sesión cerrada. Cambiaste a otra cooperativa activa.");
    } else {
      client = baseClient;
      accountButton.textContent = "Acceso cooperativas";
      show("login", "Sesión cerrada.");
    }
  }

  function addExistingSession() {
    loginForm.reset();
    resetPasswordVisibility(loginForm);
    show("login", "Inicia sesión con otra cuenta. Las cooperativas ya conectadas permanecerán abiertas.");
    loginForm.elements.correo.focus();
  }

  accountButton.addEventListener("click", () => {
    dialog.showModal();
    if (!client) {
      show("login", "No se pudo cargar la conexión con Supabase.", true);
      loginForm.hidden = true;
      return;
    }
    show("loading", "Comprobando tu cuenta…");
    run(() => loadAccount());
  });

  document.querySelector("#closeCooperative").addEventListener("click", () => {
    if (standalonePortal) window.location.assign("./");
    else dialog.close();
  });
  registrationShortcut?.addEventListener("click", () => {
    if (busy) return;
    show("registration");
    dialog.scrollIntoView({ behavior: "smooth", block: "start" });
  });
  document.querySelector("#showCooperativeLogin").addEventListener("click", () => {
    if (!busy) show("login");
  });

  dialog.querySelectorAll("[data-password-toggle]").forEach((button) => {
    button.addEventListener("click", () => {
      const input = document.querySelector(`#${button.getAttribute("aria-controls")}`);
      if (input) setPasswordVisibility(button, input.type === "password");
    });
  });

  for (const form of [setupForm, documentsForm]) {
    form.elements.rucSinVencimiento.addEventListener("change", () => updateDocumentDateState(form));
  }
  for (const input of [setupForm.elements.documentoRuc, setupForm.elements.permisoAlcaldia]) {
    input.addEventListener("change", () => updateDocumentDateState(setupForm));
  }

  loginForm.addEventListener("submit", (event) => {
    event.preventDefault();
    const submitter = event.submitter ?? loginForm.querySelector("[type=submit]");
    run(async () => {
      const values = Object.fromEntries(new FormData(loginForm));
      const email = values.correo.trim().toLowerCase();
      const nextSession = clientForEmail(email);
      if (!nextSession.client) throw new Error("No se pudo cargar la conexión con Supabase.");
      setStatus("Iniciando sesión…");
      const { data, error } = await nextSession.client.auth.signInWithPassword({
        email,
        password: values.contrasena
      });
      if (error) throw error;
      rememberSession(nextSession.id, data.user, nextSession.client);
      loginForm.elements.contrasena.value = "";
      resetPasswordVisibility(loginForm);
      await loadAccount("Sesión iniciada.");
    }, [submitter]);
  });

  registrationForm.addEventListener("submit", (event) => {
    event.preventDefault();
    const submitter = event.submitter ?? registrationForm.querySelector("[type=submit]");
    run(async () => {
      const values = Object.fromEntries(new FormData(registrationForm));
      if (values.contrasena !== values.confirmacion) {
        throw new Error("Las contraseñas no coinciden.");
      }
      const payload = registrationPayload(registrationForm);
      const nextSession = clientForEmail(payload.email);
      if (!nextSession.client) throw new Error("No se pudo cargar la conexión con Supabase.");
      setStatus("Creando tu cuenta…");
      const { data, error } = await nextSession.client.auth.signUp({
        email: payload.email,
        password: values.contrasena,
        options: {
          data: { nombre_completo: payload.nombre_responsable },
          emailRedirectTo: new URL(
            standalonePortal ? "./operadores.html" : "./",
            window.location.href
          ).href
        }
      });
      if (error) throw error;
      registrationForm.reset();
      resetPasswordVisibility(registrationForm);
      if (data.session) {
        rememberSession(nextSession.id, data.user, nextSession.client);
        await loadAccount("Cuenta creada. Completa el registro de la cooperativa; puedes omitir los documentos.");
      } else {
        loginForm.elements.correo.value = payload.email;
        show("login", "Revisa tu correo, confirma la cuenta y luego inicia sesión para registrar la cooperativa.");
      }
    }, [submitter]);
  });

  setupForm.addEventListener("submit", (event) => {
    event.preventDefault();
    const submitter = event.submitter ?? setupForm.querySelector("[type=submit]");
    run(async () => {
      const values = Object.fromEntries(new FormData(setupForm));
      const user = await currentUser();
      if (!user) throw new Error("Debes iniciar sesión para registrar la cooperativa.");
      const paths = await uploadDocuments(
        user.id,
        setupForm.elements.documentoRuc.files[0],
        setupForm.elements.permisoAlcaldia.files[0],
        true
      );
      let registrationResult;
      try {
        registrationResult = await registerCooperative({
          departamento_id: Number(values.departamento),
          razon_social: values.razonSocial.trim(),
          nombre_comercial: values.nombreComercial.trim(),
          ruc: values.ruc.trim(),
          telefono: values.telefono.trim(),
          nombre_responsable: values.nombreResponsable.trim(),
          ruc_sin_vencimiento: setupForm.elements.rucSinVencimiento.checked,
          vigencia_ruc_hasta: values.vigenciaRuc || null,
          vigencia_permiso_alcaldia_hasta: values.vigenciaPermiso || null,
          ...paths
        });
        if (!registrationResult?.cooperativa_id) {
          throw new Error("No se pudo completar el registro de la cooperativa.");
        }
      } catch (error) {
        const uploadedPaths = Object.values(paths).filter(Boolean);
        if (uploadedPaths.length) {
          const { error: removeError } = await client.storage.from("cooperative-documents").remove(uploadedPaths);
          if (removeError) console.error("No se pudieron limpiar documentos de registro:", removeError.message);
        }
        throw error;
      }
      setupForm.reset();
      updateDocumentDateState(setupForm);
      await loadAccount(paths.documento_ruc_path
        ? registrationResult.estado === "activa"
          ? "Cooperativa registrada y autorizada para administrar sus viajes."
          : "Cooperativa registrada; revisa las vigencias declaradas antes de operar."
        : "Cooperativa registrada. Ya puedes publicar viajes y agregar documentos más adelante.");
    }, [submitter]);
  });

  documentsForm.addEventListener("submit", (event) => {
    event.preventDefault();
    const submitter = event.submitter ?? documentsForm.querySelector("[type=submit]");
    run(async () => {
      const values = Object.fromEntries(new FormData(documentsForm));
      const user = await currentUser();
      if (!user) throw new Error("Debes iniciar sesión para actualizar los documentos.");
      const paths = await uploadDocuments(
        user.id,
        documentsForm.elements.documentoRuc.files[0],
        documentsForm.elements.permisoAlcaldia.files[0]
      );
      try {
        const { data, error } = await client.rpc("actualizar_documentos_cooperativa", {
          p_documento_ruc_path: paths.documento_ruc_path,
          p_permiso_alcaldia_path: paths.permiso_alcaldia_path,
          p_ruc_sin_vencimiento: documentsForm.elements.rucSinVencimiento.checked,
          p_vigencia_ruc_hasta: values.vigenciaRuc || null,
          p_vigencia_permiso_alcaldia_hasta: values.vigenciaPermiso
        });
        if (error) throw error;
        if (!["activa", "pendiente"].includes(data)) {
          throw new Error("No se pudo confirmar la actualización de los documentos.");
        }
      } catch (error) {
        const { error: removeError } = await client.storage.from("cooperative-documents").remove(Object.values(paths));
        if (removeError) console.error("No se pudieron limpiar documentos de actualización:", removeError.message);
        throw error;
      }
      documentsForm.reset();
      updateDocumentDateState(documentsForm);
      await loadAccount("Documentos y vigencias actualizados.");
    }, [submitter]);
  });

  tripForm.addEventListener("submit", (event) => {
    event.preventDefault();
    if (!tripForm.reportValidity()) return;
    const submitter = event.submitter ?? saveTripButton;
    run(async () => {
      const values = Object.fromEntries(new FormData(tripForm));
      setStatus(values.viajeId ? "Guardando los cambios…" : "Publicando el viaje…");
      const recurring = tripForm.elements.repetirDiariamente.checked;
      const rpcName = recurring ? "guardar_horario_diario" : "guardar_viaje";
      const payload = {
        p_viaje_id: values.viajeId ? Number(values.viajeId) : null,
        p_terminal_origen_id: Number(values.terminalOrigen),
        p_terminal_destino_id: Number(values.terminalDestino),
        p_placa: values.placa.trim(),
        p_capacidad: Number(values.capacidad),
        p_nombre_conductor: values.nombreConductor.trim(),
        p_fecha_servicio: values.fechaServicio,
        p_hora_salida: values.horaSalida,
        p_hora_llegada: values.horaLlegada,
        p_precio: Number(values.precio),
        p_moneda: values.moneda,
        p_observaciones: values.observaciones.trim() || null
      };
      if (recurring) {
        payload.p_horario_id = values.horarioId ? Number(values.horarioId) : null;
      }
      const { data, error } = await client.rpc(rpcName, payload);
      if (error) throw error;
      if (data == null) throw new Error("No se pudo guardar el viaje.");
      resetTripForm();
      await loadTrips();
      notifyPublicTripsChanged();
      setStatus(recurring
        ? "Horario diario guardado. El viaje se publicará automáticamente cada día."
        : "Viaje guardado correctamente y publicado en la app.");
    }, [submitter]);
  });

  cancelTripEdit.addEventListener("click", resetTripForm);
  document.querySelector("#refreshCooperativeTrips").addEventListener("click", () => run(loadTrips));
  refreshReservationsButton.addEventListener("click", () => run(loadReservations, [refreshReservationsButton]));
  document.querySelector("#addCooperativeSession").addEventListener("click", addExistingSession);
  sessionSelect.addEventListener("change", (event) => {
    run(async () => {
      await activateSession(event.currentTarget.value);
      resetTripForm();
      await loadAccount("Sesión de cooperativa cambiada.");
    }, [event.currentTarget]);
  });
  document.querySelector("#cooperativeLogout").addEventListener("click", () => run(logout));
  document.querySelector("#setupLogout").addEventListener("click", () => run(logout));

  dialog.addEventListener("close", () => {
    loginForm.elements.contrasena.value = "";
    registrationForm.elements.contrasena.value = "";
    registrationForm.elements.confirmacion.value = "";
    resetPasswordVisibility();
  });

  async function initializeSessionManager() {
    let restored = false;
    if (baseClient) {
      const { data, error } = await baseClient.auth.getSession();
      if (error) throw error;
      if (data.session?.user?.email) {
        const migrated = clientForEmail(data.session.user.email);
        const { error: migrationError } = await migrated.client.auth.setSession({
          access_token: data.session.access_token,
          refresh_token: data.session.refresh_token
        });
        if (migrationError) throw migrationError;
        sessionClients.set(migrated.id, migrated.client);
        if (!sessions.some((session) => session.id === migrated.id)) {
          rememberSession(migrated.id, data.session.user, migrated.client);
          restored = true;
        }
      }
    }

    const preferredSessions = [
      ...sessions.filter((session) => session.id === activeSessionId),
      ...sessions.filter((session) => session.id !== activeSessionId)
    ];
    if (!restored) {
      for (const session of preferredSessions) {
        try {
          await activateSession(session.id);
          restored = true;
          break;
        } catch (error) {
          // Un fallo de red o un token temporalmente vencido no significa que la
          // cooperativa haya sido eliminada. Conserva el registro para que el
          // operador pueda volver a iniciar sesión con la misma cuenta.
          console.warn("No se pudo restaurar una sesión de cooperativa:", error.message);
        }
      }
    }

    if (!restored) {
      activeSessionId = "";
      client = baseClient;
    }
    saveSessions();
    renderSessionSelector();
    accountButton.textContent = restored
      ? sessions.length > 1 ? "Mis cooperativas" : "Mi cooperativa"
      : "Acceso cooperativas";
  }

  resetTripForm();

  initializeSessionManager()
    .then(() => {
      if (!standalonePortal) return;
      if (document.documentElement.classList.contains("operator-standalone")) dialog.show();
      else dialog.showModal();
      if (!client) {
        show("login", "No se pudo cargar la conexión con Supabase. Revisa tu conexión e inténtalo nuevamente.", true);
        return;
      }
      show("loading", "Comprobando tu cuenta…");
      return run(() => loadAccount());
    })
    .catch((error) => {
      console.error("No se pudieron restaurar las sesiones de cooperativas:", error.message);
      accountButton.textContent = "Acceso cooperativas";
      if (standalonePortal) {
        if (!dialog.open) {
          if (document.documentElement.classList.contains("operator-standalone")) dialog.show();
          else dialog.showModal();
        }
        show("login", "No se pudieron restaurar las sesiones guardadas. Inicia sesión nuevamente.", true);
      }
    });
})();
