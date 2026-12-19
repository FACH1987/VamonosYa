const origin = document.querySelector("#origin");
const destination = document.querySelector("#destination");
const travelDate = document.querySelector("#travelDate");
const notice = document.querySelector("#searchNotice");
const allTrips = document.querySelector("#allTrips");
const allTripsNotice = document.querySelector("#allTripsNotice");
const refreshAllTrips = document.querySelector("#refreshAllTrips");
const installButton = document.querySelector("#installButton");
const supabaseConfig = window.VAMONOSYA_SUPABASE_CONFIG;
const supabaseClient = window.supabase && supabaseConfig
  ? window.supabase.createClient(supabaseConfig.url, supabaseConfig.publishableKey, {
      auth: { persistSession: true, autoRefreshToken: false, detectSessionInUrl: true }
    })
  : null;
window.vamonosyaSupabase = supabaseClient;
let installPrompt = null;

document.querySelector("#currentYear").textContent = new Date().getFullYear();

const destinationPhotos = [
  {
    name: "Granada",
    alt: "Catedral de Granada, Nicaragua",
    src: "./assets/destinos/granada.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Nicaragua_2017-03-15_(33978834325).jpg",
    credit: "Fuente y licencia: foto de Guillaume Baviere, CC BY-SA 2.0"
  },
  {
    name: "Ometepe",
    alt: "Ojo de Agua en Altagracia, isla de Ometepe",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/9/9a/Ojo_de_Agua_Altagracia.jpg/960px-Ojo_de_Agua_Altagracia.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Ojo_de_Agua_Altagracia.jpg",
    credit: "Fuente y licencia: foto de Mat Honan, CC BY 2.0"
  },
  {
    name: "San Juan del Sur",
    alt: "Playa de San Juan del Sur",
    src: "./assets/destinos/san-juan-del-sur.jpg",
    source: "https://commons.wikimedia.org/wiki/File:San_juan_del_sur.jpg",
    credit: "Fuente: foto de Biomedeng, dominio público"
  },
  {
    name: "Masaya",
    alt: "Mercado de Artesanías de Masaya, en la calle San Miguel",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/b/b9/Mercado_de_Artesan%C3%ADas_de_Masaya.jpg/960px-Mercado_de_Artesan%C3%ADas_de_Masaya.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Mercado_de_Artesan%C3%ADas_de_Masaya.jpg",
    credit: "Fuente y licencia: foto de Chicho96, CC BY-SA 4.0"
  },
  {
    name: "León",
    alt: "Catedral de León, Nicaragua",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/1/18/Leon_Cathedral_2018.jpg/500px-Leon_Cathedral_2018.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Leon_Cathedral_2018.jpg",
    credit: "Fuente y licencia: foto de Byralaal, CC BY-SA 4.0"
  },
  {
    name: "Chinandega",
    alt: "Iglesia El Calvario de Chinandega",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/4/4d/Chinandega_El_Calvario_Entrada.jpg/500px-Chinandega_El_Calvario_Entrada.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Chinandega_El_Calvario_Entrada.jpg",
    credit: "Fuente y licencia: foto de Martin Kulldorff, CC BY-SA 4.0"
  },
  {
    name: "Matagalpa",
    alt: "Capilla de Selva Negra, destino turístico en Matagalpa",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/3/38/Selvanegrachapel.JPG/960px-Selvanegrachapel.JPG",
    source: "https://commons.wikimedia.org/wiki/File:Selvanegrachapel.JPG",
    credit: "Fuente y licencia: foto de Serenityweb1, CC BY 3.0"
  },
  {
    name: "Estelí",
    alt: "Autobús interlocal en la terminal de Estelí",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/4/44/Interlocal_at_COTRAN_Norte%2C_Estel%C3%AD%2C_Nicaragua.jpg/500px-Interlocal_at_COTRAN_Norte%2C_Estel%C3%AD%2C_Nicaragua.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Interlocal_at_COTRAN_Norte,_Estel%C3%AD,_Nicaragua.jpg",
    credit: "Fuente y licencia: foto de Gütschow, Mikolai-Alexander, CC BY-SA 4.0"
  },
  {
    name: "Somoto",
    alt: "Iglesia parroquial de Somoto",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/1/1a/Somoto_Parroquia.JPG/500px-Somoto_Parroquia.JPG",
    source: "https://commons.wikimedia.org/wiki/File:Somoto_Parroquia.JPG",
    credit: "Fuente y licencia: foto de WillSV, CC BY-SA 4.0"
  },
  {
    name: "Rivas",
    alt: "Escena callejera en Rivas, Nicaragua",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/9/94/Rivas%28Nu%29001.jpg/500px-Rivas%28Nu%29001.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Rivas(Nu)001.jpg",
    credit: "Fuente: foto de Shoestring, dominio público"
  },
  {
    name: "Bluefields",
    alt: "Mercado de pescado en Bluefields",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/f/f5/Fish_market%2C_Bluefields%2C_Nicaragua_10.jpg/500px-Fish_market%2C_Bluefields%2C_Nicaragua_10.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Fish_market,_Bluefields,_Nicaragua_10.jpg",
    credit: "Fuente y licencia: foto de Ridiculopathy, CC0"
  }
];
const collagePhotos = [...document.querySelectorAll(".destination-photo")];
const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)");

function destinationBackground(src) {
  return `url("${src.replaceAll('"', '\\"')}")`;
}

collagePhotos.forEach((figure) => {
  const src = figure.querySelector("img").getAttribute("src");
  figure.style.setProperty("--destination-image", destinationBackground(src));
});

function preloadDestinationPhoto(photo) {
  return new Promise((resolve) => {
    const image = new Image();
    image.addEventListener("load", () => resolve(photo), { once: true });
    image.addEventListener("error", () => resolve(null), { once: true });
    image.src = photo.src;
  });
}

if (collagePhotos.length && !reduceMotion.matches) {
  const slideDuration = 360;

  Promise.all(destinationPhotos.map(preloadDestinationPhoto)).then((loadedPhotos) => {
    const availablePhotos = loadedPhotos.filter(Boolean);
    if (availablePhotos.length < collagePhotos.length) return;
    let rotation = 0;

    window.setInterval(() => {
      rotation = (rotation + 1) % availablePhotos.length;
      collagePhotos.forEach((figure) => figure.classList.add("is-leaving"));

      window.setTimeout(() => {
        collagePhotos.forEach((figure, index) => {
          const photo = availablePhotos[(index + rotation) % availablePhotos.length];
          const image = figure.querySelector("img");
          const source = figure.querySelector(".photo-source");
          image.src = photo.src;
          image.alt = photo.alt;
          figure.querySelector(".destination-name").textContent = photo.name;
          source.href = photo.source;
          source.title = photo.credit;
          source.setAttribute("aria-label", photo.credit);
          figure.classList.remove("is-leaving");
          figure.classList.add("is-entering");
          window.setTimeout(() => {
            figure.style.setProperty("--destination-image", destinationBackground(photo.src));
          }, slideDuration);
        });

        window.requestAnimationFrame(() => {
          window.requestAnimationFrame(() => {
            collagePhotos.forEach((figure) => figure.classList.remove("is-entering"));
          });
        });
      }, slideDuration);
    }, 3000);
  });
}

if ("serviceWorker" in navigator) {
  navigator.serviceWorker.register("./sw.js").catch((error) => {
    console.error("No se pudo registrar el modo de instalación:", error);
  });
}

if (window.matchMedia("(display-mode: standalone)").matches || window.navigator.standalone) {
  installButton.hidden = true;
}

window.addEventListener("beforeinstallprompt", (event) => {
  event.preventDefault();
  installPrompt = event;
});

installButton.addEventListener("click", async () => {
  if (!installPrompt) {
    const isAppleMobile = /iphone|ipad|ipod/i.test(window.navigator.userAgent);
    notice.textContent = isAppleMobile
      ? "En Safari, toca Compartir y elige «Añadir a pantalla de inicio»."
      : "Abre el menú de tu navegador y elige «Instalar VamonosYa» o «Añadir a pantalla de inicio».";
    notice.classList.add("visible");
    notice.scrollIntoView({ behavior: "smooth", block: "nearest" });
    return;
  }

  try {
    await installPrompt.prompt();
    const { outcome } = await installPrompt.userChoice;
    notice.textContent = outcome === "accepted"
      ? "¡VamonosYa se está instalando en tu dispositivo!"
      : "Puedes instalar VamonosYa cuando quieras desde este botón.";
    notice.classList.add("visible");
  } catch (error) {
    console.error("No se pudo iniciar la instalación:", error);
    notice.textContent = "No se pudo iniciar la instalación. Inténtalo desde el menú de tu navegador.";
    notice.classList.add("visible");
  } finally {
    installPrompt = null;
  }
});

window.addEventListener("appinstalled", () => {
  installPrompt = null;
  installButton.hidden = true;
  notice.textContent = "¡VamonosYa quedó instalada en tu dispositivo!";
  notice.classList.add("visible");
});

const managuaDate = new Intl.DateTimeFormat("sv-SE", { timeZone: "America/Managua" });
const managuaClock = new Intl.DateTimeFormat("en-US", {
  timeZone: "America/Managua",
  hour12: false,
  hour: "2-digit",
  minute: "2-digit",
  second: "2-digit"
});

function currentManaguaDate() {
  return managuaDate.format(new Date());
}

let localToday = currentManaguaDate();
travelDate.min = localToday;
travelDate.value = localToday;

function scheduleMidnightRefresh() {
  const clockParts = Object.fromEntries(
    managuaClock.formatToParts(new Date()).map(({ type, value }) => [type, value])
  );
  const elapsedSeconds = (Number(clockParts.hour) % 24) * 3600
    + Number(clockParts.minute) * 60
    + Number(clockParts.second);
  const millisecondsUntilMidnight = (86_400 - elapsedSeconds) * 1000 + 250;
  window.setTimeout(() => {
    const previousDate = localToday;
    localToday = currentManaguaDate();
    travelDate.min = localToday;
    if (!travelDate.value || travelDate.value === previousDate || travelDate.value < localToday) {
      travelDate.value = localToday;
    }
    tripResults.replaceChildren();
    tripResults.hidden = true;
    loadAllTrips({ quiet: true });
    scheduleMidnightRefresh();
  }, millisecondsUntilMidnight);
}

const tripSearch = document.querySelector("#tripSearch");
const searchButton = tripSearch.querySelector(".search-button");
const tripResults = document.querySelector("#tripResults");
const tripTime = new Intl.DateTimeFormat("es-NI", {
  timeZone: "America/Managua",
  dateStyle: "medium",
  timeStyle: "short"
});
let catalogRequest;
let loadingAllTrips = false;
const tripsUpdatedKey = "vamonosya-trips-updated";

function showSearchNotice(message, error = false) {
  notice.textContent = message;
  notice.classList.add("visible");
  notice.classList.toggle("error", error);
}

function requireSupabase() {
  if (!supabaseClient) throw new Error("No se pudo cargar la conexión con Supabase.");
  return supabaseClient;
}

function loadDestinations() {
  catalogRequest ??= requireSupabase()
    .from("destinos")
    .select("id,nombre")
    .eq("activo", true)
    .order("nombre")
    .then(({ data, error }) => {
      if (error) throw error;
      if (!data?.length) throw new Error("El catálogo de destinos está vacío.");

      for (const field of [origin, destination]) {
        const previousText = field.selectedOptions[0]?.text;
        const options = data.map(({ id, nombre }) => new Option(nombre, String(id)));
        field.replaceChildren(...options);
        const previous = options.find((option) => option.text === previousText);
        if (previous) field.value = previous.value;
      }
    })
    .catch((error) => {
      catalogRequest = null;
      throw error;
    });
  return catalogRequest;
}

function renderTrip(trip, showCooperative = true) {
  const item = document.createElement("li");
  const routeCell = document.createElement("div");
  const routeTitle = document.createElement("strong");
  const routeDetails = document.createElement("span");
  const scheduleCell = document.createElement("div");
  const schedule = document.createElement("strong");
  const cooperative = document.createElement("span");
  const details = document.createElement("div");
  const vehicle = document.createElement("span");
  const availability = document.createElement("span");
  const priceLabel = document.createElement("span");
  const priceValue = document.createElement("strong");
  const priceCell = document.createElement("div");
  const buyButton = document.createElement("button");
  const price = new Intl.NumberFormat("es-NI", {
    style: "currency",
    currency: trip.moneda.trim()
  }).format(trip.precio);
  item.className = "trip-row";
  routeCell.className = "trip-row-route";
  scheduleCell.className = "trip-row-schedule";
  details.className = "trip-row-meta";
  priceCell.className = "trip-row-price-cell";
  schedule.textContent = tripTime.format(new Date(trip.salida));
  cooperative.textContent = trip.cooperativa;
  priceLabel.textContent = "Precio";
  priceValue.textContent = price;
  const route = trip.origen && trip.destino
    ? `${trip.origen} → ${trip.destino}`
    : `${trip.terminal_origen} → ${trip.terminal_destino}`;
  const terminals = trip.origen && trip.destino
    ? `${trip.terminal_origen} → ${trip.terminal_destino}`
    : "";
  routeTitle.textContent = route;
  routeDetails.textContent = terminals;
  vehicle.textContent = `Placa: ${trip.placa}`;
  availability.textContent = `${trip.cupos_disponibles} asientos disponibles · ${trip.tipo_servicio}`;
  routeCell.append(routeTitle, routeDetails);
  scheduleCell.append(schedule);
  if (showCooperative) scheduleCell.append(cooperative);
  details.append(vehicle, availability);
  priceCell.append(priceLabel, priceValue);
  buyButton.type = "button";
  buyButton.className = "buy-ticket-button";
  buyButton.textContent = "Reservar asiento";
  buyButton.disabled = Number(trip.cupos_disponibles) < 1;
  buyButton.addEventListener("click", () => {
    window.dispatchEvent(new CustomEvent("vamonosya:purchase", {
      detail: {
        trip,
        passengers: Math.min(
          Number(trip.cupos_disponibles),
          Number(document.querySelector("#passengers")?.value || 1)
        )
      }
    }));
  });
  item.append(routeCell, scheduleCell, details, priceCell, buyButton);
  return item;
}

function renderCooperativeTrips(cooperativeName, trips, index) {
  const item = document.createElement("li");
  const toggle = document.createElement("button");
  const copy = document.createElement("span");
  const name = document.createElement("strong");
  const count = document.createElement("span");
  const indicator = document.createElement("span");
  const tripList = document.createElement("ul");
  const listId = `cooperative-trips-${index}`;
  item.className = "cooperative-trip-group";
  toggle.type = "button";
  toggle.className = "cooperative-trip-toggle";
  toggle.setAttribute("aria-expanded", "false");
  toggle.setAttribute("aria-controls", listId);
  copy.className = "cooperative-trip-copy";
  name.textContent = cooperativeName;
  count.textContent = `${trips.length} viaje${trips.length === 1 ? "" : "s"} disponible${trips.length === 1 ? "" : "s"}`;
  indicator.className = "cooperative-trip-indicator";
  indicator.textContent = "⌄";
  indicator.setAttribute("aria-hidden", "true");
  tripList.id = listId;
  tripList.className = "cooperative-trip-list";
  tripList.setAttribute("aria-label", `Viajes disponibles de ${cooperativeName}`);
  tripList.hidden = true;
  tripList.replaceChildren(...trips.map((trip) => renderTrip(trip, false)));
  copy.append(name, count);
  toggle.append(copy, indicator);
  toggle.addEventListener("click", () => {
    const expanded = toggle.getAttribute("aria-expanded") === "true";
    toggle.setAttribute("aria-expanded", String(!expanded));
    tripList.hidden = expanded;
  });
  item.append(toggle, tripList);
  return item;
}

function renderTripsByCooperative(trips) {
  const groupedTrips = new Map();
  for (const trip of trips) {
    const cooperativeName = trip.cooperativa?.trim() || "Cooperativa sin nombre";
    const cooperativeTrips = groupedTrips.get(cooperativeName) ?? [];
    cooperativeTrips.push(trip);
    groupedTrips.set(cooperativeName, cooperativeTrips);
  }
  return [...groupedTrips.entries()].map(([name, cooperativeTrips], index) => (
    renderCooperativeTrips(name, cooperativeTrips, index)
  ));
}

function showAllTripsNotice(message, error = false) {
  allTripsNotice.textContent = message;
  allTripsNotice.classList.add("visible");
  allTripsNotice.classList.toggle("error", error);
}

async function loadAllTrips({ quiet = false } = {}) {
  if (loadingAllTrips) return;
  loadingAllTrips = true;
  refreshAllTrips.disabled = true;
  if (!quiet) showAllTripsNotice("Cargando viajes publicados…");
  try {
    const { data, error } = await requireSupabase().rpc("listar_viajes", {
      fecha_desde: localToday,
      limite: 100
    });
    if (error) throw error;
    const trips = data ?? [];
    allTrips.replaceChildren(...renderTripsByCooperative(trips));
    showAllTripsNotice(trips.length
      ? `${trips.length} viaje${trips.length === 1 ? "" : "s"} disponible${trips.length === 1 ? "" : "s"} de todas las cooperativas activas.`
      : "Aún no hay viajes publicados por cooperativas activas.");
  } catch (error) {
    console.error("No se pudo cargar la lista pública de viajes:", error.message);
    allTrips.replaceChildren();
    showAllTripsNotice("No se pudieron cargar los viajes. Inténtalo nuevamente.", true);
  } finally {
    loadingAllTrips = false;
    refreshAllTrips.disabled = false;
  }
}

loadDestinations().catch(() => {
  showSearchNotice("No se pudo cargar el catálogo de destinos. Inténtalo nuevamente.", true);
});
loadAllTrips();
scheduleMidnightRefresh();
refreshAllTrips.addEventListener("click", loadAllTrips);
window.addEventListener("storage", (event) => {
  if (event.key === tripsUpdatedKey) loadAllTrips({ quiet: true });
});
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible") loadAllTrips({ quiet: true });
});
window.setInterval(() => {
  if (document.visibilityState === "visible") loadAllTrips({ quiet: true });
}, 30_000);

document.querySelector("#swapButton").addEventListener("click", () => {
  const previousOrigin = origin.value;
  origin.value = destination.value;
  destination.value = previousOrigin;
});

tripSearch.addEventListener("submit", async (event) => {
  event.preventDefault();
  tripResults.replaceChildren();
  tripResults.hidden = true;

  if (origin.value === destination.value) {
    showSearchNotice("Elige ciudades diferentes para encontrar tu viaje.", true);
    return;
  }

  const from = origin.selectedOptions[0]?.text;
  const to = destination.selectedOptions[0]?.text;
  searchButton.disabled = true;
  showSearchNotice(`Buscando viajes de ${from} a ${to}…`);
  try {
    await loadDestinations();
    const { data, error } = await requireSupabase().rpc("buscar_viajes", {
      origen_id: Number(origin.value),
      destino_id: Number(destination.value),
      fecha: travelDate.value,
      pasajeros: Number(document.querySelector("#passengers").value)
    });
    if (error) throw error;
    const trips = data ?? [];
    tripResults.replaceChildren(...trips.map(renderTrip));
    tripResults.hidden = trips.length === 0;
    showSearchNotice(trips.length
      ? `${trips.length} viaje${trips.length === 1 ? "" : "s"} disponible${trips.length === 1 ? "" : "s"} de ${from} a ${to}.`
      : `No hay viajes publicados de ${from} a ${to} para esa fecha.`);
  } catch (error) {
    console.error("No se pudo buscar viajes:", error.message);
    showSearchNotice("No se pudo consultar los viajes. Inténtalo nuevamente.", true);
  } finally {
    searchButton.disabled = false;
  }
});

document.querySelectorAll("[data-route]").forEach((link) => {
  link.addEventListener("click", () => {
    const [from, to] = link.dataset.route.split("|");
    const fromOption = [...origin.options].find((option) => option.text === from);
    const toOption = [...destination.options].find((option) => option.text === to);
    if (fromOption) origin.value = fromOption.value;
    if (toOption) destination.value = toOption.value;
  });
});
