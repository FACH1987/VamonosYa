(() => {
  const dialog = document.querySelector("#cooperativeDialog");
  const status = document.querySelector("#cooperativeStatus");
  const loginForm = document.querySelector("#cooperativeLogin");
  const registrationForm = document.querySelector("#cooperativeRegistration");
  const dashboard = document.querySelector("#cooperativeDashboard");
  const tripsList = document.querySelector("#cooperativeTrips");
  const previous = document.querySelector("#previousCooperativePage");
  const next = document.querySelector("#nextCooperativePage");
  const logout = document.querySelector("#cooperativeLogout");
  const tripDate = new Intl.DateTimeFormat("es-NI", {
    timeZone: "America/Managua", dateStyle: "medium", timeStyle: "short"
  });
  let page = 1;
  let busy = false;

  function show(view, message = "") {
    loginForm.hidden = view !== "login";
    registrationForm.hidden = view !== "registro";
    dashboard.hidden = view !== "panel";
    if (dashboard.hidden) tripsList.replaceChildren();
    status.textContent = message;
  }

  async function accountRequest(path, data) {
    const options = { cache: "no-store", credentials: "same-origin" };
    if (data !== undefined) {
      options.method = "POST";
      options.headers = { "Content-Type": "application/json" };
      options.body = JSON.stringify(data);
    }
    const response = await fetch(`./api/cooperativas/${path}`, options);
    if (!response.headers.get("Content-Type")?.includes("application/json")) {
      throw new Error("El servicio de cooperativas no está disponible.");
    }
    const body = await response.json();
    if (!response.ok) {
      const error = new Error(body.error);
      error.status = response.status;
      throw error;
    }
    return body;
  }

  function run(action, controls = []) {
    if (busy) return;
    busy = true;
    for (const control of controls) control.disabled = true;
    return action().catch((error) => {
      status.textContent = error instanceof TypeError ? "No se pudo conectar al servidor." : error.message;
    }).finally(() => {
      busy = false;
      for (const control of controls) control.disabled = false;
    });
  }

  async function showTrips(requestedPage, opening = false) {
    let result;
    try {
      result = await accountRequest(`mis-viajes?pagina=${requestedPage}`);
    } catch (error) {
      if (error.status !== 401) throw error;
      show("login", opening ? "" : "Inicia sesión para ver tus viajes.");
      return;
    }

    const { cooperativa, viajes, hayMas } = result;
    page = requestedPage;
    document.querySelector("#cooperativeName").textContent = cooperativa.nombre;
    tripsList.replaceChildren(...viajes.map((trip) => {
      const item = renderTrip({ ...trip, cooperativa: trip.ruta }, tripDate);
      const arrival = document.createElement("span");
      arrival.textContent = `Llegada estimada ${tripDate.format(new Date(trip.llegada))}`;
      item.append(arrival);
      return item;
    }));
    previous.disabled = page === 1;
    next.disabled = !hayMas;
    show("panel", cooperativa.estado === "Pendiente"
      ? "Tu cooperativa está pendiente de aprobación."
      : viajes.length ? `Página ${page} de viajes publicados.` : "No hay viajes publicados en esta página.");
  }

  document.querySelector("#accountButton").addEventListener("click", () => {
    if (busy) return;
    show("cargando", "Comprobando la sesión…");
    dialog.showModal();
    run(() => showTrips(1, true));
  });
  document.querySelector("#closeCooperative").addEventListener("click", () => dialog.close());
  document.querySelector("#showCooperativeRegistration").addEventListener("click", () => {
    if (!busy) show("registro");
  });
  document.querySelector("#showCooperativeLogin").addEventListener("click", () => {
    if (!busy) show("login");
  });
  dialog.addEventListener("close", () => {
    loginForm.elements.contrasena.value = "";
    registrationForm.elements.contrasena.value = "";
    registrationForm.elements.confirmacion.value = "";
    tripsList.replaceChildren();
  });

  loginForm.addEventListener("submit", (event) => {
    event.preventDefault();
    const data = Object.fromEntries(new FormData(loginForm));
    run(async () => {
      status.textContent = "Iniciando sesión…";
      await accountRequest("login", data);
      loginForm.reset();
      await showTrips(1);
    }, [event.submitter ?? loginForm.querySelector("[type=submit]")]);
  });

  registrationForm.addEventListener("submit", (event) => {
    event.preventDefault();
    const { confirmacion, ...data } = Object.fromEntries(new FormData(registrationForm));
    if (data.contrasena !== confirmacion) {
      status.textContent = "Las contraseñas no coinciden.";
      return;
    }
    run(async () => {
      status.textContent = "Creando tu cuenta…";
      await accountRequest("registro", data);
      registrationForm.reset();
      loginForm.elements.correo.value = data.correo;
      show("login", "Cuenta creada. Ya puedes iniciar sesión. Tu cooperativa queda pendiente de aprobación.");
    }, [event.submitter ?? registrationForm.querySelector("[type=submit]")]);
  });

  previous.addEventListener("click", () => run(() => showTrips(page - 1)));
  next.addEventListener("click", () => run(() => showTrips(page + 1)));
  logout.addEventListener("click", () => run(async () => {
    await accountRequest("salir", {});
    show("login", "Sesión cerrada.");
  }, [logout]));
})();
