(() => {
  const client = window.vamonosyaSupabase;
  const dialog = document.querySelector("#cooperativeDialog");
  const accountButton = document.querySelector("#accountButton");
  const status = document.querySelector("#cooperativeStatus");
  const loginForm = document.querySelector("#cooperativeLogin");
  const registrationForm = document.querySelector("#cooperativeRegistration");
  const setupForm = document.querySelector("#cooperativeSetup");
  const dashboard = document.querySelector("#cooperativeDashboard");
  const tripsList = document.querySelector("#cooperativeTrips");
  const previous = document.querySelector("#previousCooperativePage");
  const next = document.querySelector("#nextCooperativePage");
  const pageSize = 20;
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
  let page = 1;
  let cooperativeId = null;
  let busy = false;
  let departmentsRequest;

  function setStatus(message = "", error = false) {
    status.textContent = message;
    status.classList.toggle("error", error);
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
    if (/duplicate key|unique constraint/i.test(message)) return "Ese correo o RUC ya está registrado.";
    if (/row-level security|storage/i.test(message)) return "No se pudieron guardar los documentos de la cooperativa.";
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
    const { error } = await client.rpc("registrar_cooperativa", {
      departamento_id: payload.departamento_id,
      razon_social: payload.razon_social,
      nombre_comercial: payload.nombre_comercial,
      ruc: payload.ruc,
      telefono: payload.telefono,
      nombre_responsable: payload.nombre_responsable,
      documento_ruc_path: payload.documento_ruc_path,
      permiso_alcaldia_path: payload.permiso_alcaldia_path
    });
    if (error) throw error;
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

  function documentExtension(file, label) {
    if (!file || file.size === 0) throw new Error(`Adjunta ${label}.`);
    const extension = documentExtensions.get(file.type);
    if (!extension) throw new Error(`${label} debe ser una imagen JPG, PNG o WebP.`);
    if (file.size > maxDocumentSize) throw new Error(`${label} no puede superar 5 MB.`);
    return extension;
  }

  async function uploadDocuments(userId, rucDocument, municipalPermit) {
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
      if (uploaded.length) await bucket.remove(uploaded);
      throw error;
    }
  }

  function renderOwnTrip(trip) {
    const item = document.createElement("li");
    const title = document.createElement("strong");
    const details = document.createElement("span");
    const price = new Intl.NumberFormat("es-NI", {
      style: "currency",
      currency: trip.moneda.trim()
    }).format(trip.precio);
    title.textContent = `${tripDate.format(new Date(trip.salida))} · ${price}`;
    details.textContent = `Llegada estimada ${tripDate.format(new Date(trip.llegada_estimada))} · ${trip.cupos_disponibles} cupos`;
    item.append(title, details);
    return item;
  }

  async function loadTrips(requestedPage) {
    const first = (requestedPage - 1) * pageSize;
    const { data, error, count } = await client
      .from("viajes")
      .select("id,salida,llegada_estimada,precio,moneda,cupos_disponibles", { count: "exact" })
      .eq("cooperativa_id", cooperativeId)
      .eq("estado", "publicado")
      .order("salida", { ascending: false })
      .range(first, first + pageSize - 1);
    if (error) throw error;

    page = requestedPage;
    tripsList.replaceChildren(...(data ?? []).map(renderOwnTrip));
    if (!data?.length) {
      const empty = document.createElement("li");
      empty.textContent = "Todavía no hay viajes publicados.";
      tripsList.append(empty);
    }
    previous.disabled = page === 1;
    next.disabled = first + pageSize >= (count ?? 0);
  }

  async function loadAccount(message = "") {
    const user = await currentUser();
    accountButton.textContent = user ? "Mi cooperativa" : "Acceso cooperativas";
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
      show("setup", "Tu cuenta está activa. Completa el registro de la cooperativa.");
      return;
    }

    const { data: cooperative, error: cooperativeError } = await client
      .from("cooperativas")
      .select("id,nombre_comercial,estado")
      .eq("id", profile.cooperativa_id)
      .single();
    if (cooperativeError) throw cooperativeError;

    cooperativeId = cooperative.id;
    document.querySelector("#cooperativeName").textContent = cooperative.nombre_comercial;
    const state = document.querySelector("#cooperativeState");
    state.textContent = cooperative.estado;
    state.classList.toggle("active", cooperative.estado === "activa");
    await loadTrips(1);
    show("dashboard", cooperative.estado === "pendiente"
      ? "Tu cooperativa está pendiente de aprobación."
      : message);
  }

  async function logout() {
    const { error } = await client.auth.signOut({ scope: "local" });
    if (error) throw error;
    cooperativeId = null;
    accountButton.textContent = "Acceso cooperativas";
    show("login", "Sesión cerrada.");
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

  document.querySelector("#closeCooperative").addEventListener("click", () => dialog.close());
  document.querySelector("#showCooperativeRegistration").addEventListener("click", () => {
    if (!busy) show("registration");
  });
  document.querySelector("#showCooperativeLogin").addEventListener("click", () => {
    if (!busy) show("login");
  });

  loginForm.addEventListener("submit", (event) => {
    event.preventDefault();
    const submitter = event.submitter ?? loginForm.querySelector("[type=submit]");
    run(async () => {
      const values = Object.fromEntries(new FormData(loginForm));
      setStatus("Iniciando sesión…");
      const { error } = await client.auth.signInWithPassword({
        email: values.correo.trim().toLowerCase(),
        password: values.contrasena
      });
      if (error) throw error;
      loginForm.elements.contrasena.value = "";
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
      setStatus("Creando tu cuenta…");
      const { data, error } = await client.auth.signUp({
        email: payload.email,
        password: values.contrasena,
        options: {
          data: { nombre_completo: payload.nombre_responsable },
          emailRedirectTo: new URL("./", window.location.href).href
        }
      });
      if (error) throw error;
      registrationForm.reset();
      if (data.session) {
        await loadAccount("Cuenta creada. Completa ahora el registro y los documentos de la cooperativa.");
      } else {
        loginForm.elements.correo.value = payload.email;
        show("login", "Revisa tu correo, confirma la cuenta y luego inicia sesión para registrar la cooperativa y sus documentos.");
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
      setStatus("Guardando documentos de forma segura…");
      const paths = await uploadDocuments(
        user.id,
        setupForm.elements.documentoRuc.files[0],
        setupForm.elements.permisoAlcaldia.files[0]
      );
      try {
        await registerCooperative({
          departamento_id: Number(values.departamento),
          razon_social: values.razonSocial.trim(),
          nombre_comercial: values.nombreComercial.trim(),
          ruc: values.ruc.trim(),
          telefono: values.telefono.trim(),
          nombre_responsable: values.nombreResponsable.trim(),
          ...paths
        });
      } catch (error) {
        await client.storage.from("cooperative-documents").remove(Object.values(paths));
        throw error;
      }
      setupForm.reset();
      await loadAccount("Cooperativa registrada correctamente.");
    }, [submitter]);
  });

  previous.addEventListener("click", () => run(() => loadTrips(page - 1)));
  next.addEventListener("click", () => run(() => loadTrips(page + 1)));
  document.querySelector("#cooperativeLogout").addEventListener("click", () => run(logout));
  document.querySelector("#setupLogout").addEventListener("click", () => run(logout));

  dialog.addEventListener("close", () => {
    loginForm.elements.contrasena.value = "";
    registrationForm.elements.contrasena.value = "";
    registrationForm.elements.confirmacion.value = "";
  });

  if (client) {
    currentUser().then((user) => {
      accountButton.textContent = user ? "Mi cooperativa" : "Acceso cooperativas";
    }).catch((error) => {
      console.error("No se pudo comprobar la sesión:", error.message);
    });
    client.auth.onAuthStateChange((_event, session) => {
      accountButton.textContent = session?.user ? "Mi cooperativa" : "Acceso cooperativas";
      if (dialog.open && !busy) {
        window.setTimeout(() => run(() => loadAccount()), 0);
      }
    });
  }
})();
