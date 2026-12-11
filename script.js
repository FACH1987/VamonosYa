const origin = document.querySelector("#origin");
const destination = document.querySelector("#destination");
const travelDate = document.querySelector("#travelDate");
const notice = document.querySelector("#searchNotice");
const installButton = document.querySelector("#installButton");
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
    alt: "Volcán Concepción en la isla de Ometepe",
    src: "./assets/destinos/ometepe.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Nicaragua_Ometepe_Concepci%C3%B3n_15.jpg",
    credit: "Fuente y licencia: foto de Claude Humbert, CC BY 3.0"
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
    alt: "Calle en la ciudad de Masaya",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/c/ce/Masaya_City_Street.jpg/500px-Masaya_City_Street.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Masaya_City_Street.jpg",
    credit: "Fuente y licencia: foto de Byralaal, CC BY-SA 4.0"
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
    alt: "Vista de Matagalpa, Nicaragua",
    src: "https://thumb.wikimedia.org/wikipedia/commons/thumb/6/66/Matagalpa%2C_Nicaragua_%2829095488566%29.jpg/500px-Matagalpa%2C_Nicaragua_%2829095488566%29.jpg",
    source: "https://commons.wikimedia.org/wiki/File:Matagalpa,_Nicaragua_(29095488566).jpg",
    credit: "Fuente y licencia: foto de Sasha India, CC BY 2.0"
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

if (collagePhotos.length && !reduceMotion.matches) {
  let rotation = 0;

  window.setInterval(() => {
    rotation = (rotation + 1) % destinationPhotos.length;
    collagePhotos.forEach((figure, index) => {
      const photo = destinationPhotos[(index + rotation) % destinationPhotos.length];
      const image = figure.querySelector("img");
      const source = figure.querySelector(".photo-source");
      figure.classList.add("is-updating");
      image.src = photo.src;
      image.alt = photo.alt;
      figure.querySelector(".destination-name").textContent = photo.name;
      source.href = photo.source;
      source.title = photo.credit;
      source.setAttribute("aria-label", photo.credit);
      window.setTimeout(() => figure.classList.remove("is-updating"), 180);
    });
  }, 1000);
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

const localToday = new Intl.DateTimeFormat("sv-SE", { timeZone: "America/Managua" }).format(new Date());
travelDate.min = localToday;
travelDate.value = localToday;

const tripSearch = document.querySelector("#tripSearch");
const searchButton = tripSearch.querySelector(".search-button");
const tripResults = document.querySelector("#tripResults");
const tripTime = new Intl.DateTimeFormat("es-NI", {
  timeZone: "America/Managua", hour: "2-digit", minute: "2-digit", hourCycle: "h23"
});
let catalogRequest;

async function fetchApi(path) {
  const response = await fetch(`./api/${path}`, { cache: "no-store" });
  if (!response.ok) throw new Error("La consulta no se pudo completar.");
  return response.json();
}

function loadDestinations() {
  catalogRequest ??= fetchApi("destinos").then((destinations) => {
    for (const field of [origin, destination]) {
      const previous = field.selectedOptions[0];
      const options = destinations.map(({ nombre, id }) => new Option(nombre, id));
      field.replaceChildren(...options);
      const match = options.find((option) => option.value === previous?.value || option.text === previous?.text);
      if (match) field.value = match.value;
    }
  }).catch((error) => {
    catalogRequest = null;
    throw error;
  });
  return catalogRequest;
}

function renderTrip(trip, departureFormat = tripTime) {
  const item = document.createElement("li");
  const title = document.createElement("strong");
  const details = document.createElement("span");
  const price = new Intl.NumberFormat("es-NI", { style: "currency", currency: trip.moneda }).format(trip.precio);
  title.textContent = `${departureFormat.format(new Date(trip.salida))} · ${trip.cooperativa} · ${price} por persona`;
  details.textContent = `${trip.terminalOrigen} → ${trip.terminalDestino} · ${trip.cupos} cupos`;
  item.append(title, details);
  return item;
}

loadDestinations().catch(() => {});

document.querySelector("#swapButton").addEventListener("click", () => {
  const previousOrigin = origin.value;
  origin.value = destination.value;
  destination.value = previousOrigin;
});

tripSearch.addEventListener("submit", async (event) => {
  event.preventDefault();
  tripResults.replaceChildren();
  tripResults.hidden = true;
  const from = origin.selectedOptions[0]?.text;
  const to = destination.selectedOptions[0]?.text;
  const date = travelDate.value;
  const passengers = document.querySelector("#passengers").value;
  notice.classList.add("visible");

  searchButton.disabled = true;
  notice.textContent = `Buscando viajes de ${from} a ${to}…`;
  try {
    await loadDestinations();
    const originId = origin.value;
    const destinationId = destination.value;
    if (!originId || !destinationId || origin.selectedOptions[0].text !== from || destination.selectedOptions[0].text !== to) {
      notice.textContent = "Selecciona dos destinos del catálogo.";
      return;
    }
    if (originId === destinationId) {
      notice.textContent = "Elige ciudades diferentes para encontrar tu viaje.";
      return;
    }
    const query = new URLSearchParams({ origenId: originId, destinoId: destinationId, fecha: date, pasajeros: passengers });
    const trips = await fetchApi(`viajes?${query}`);
    tripResults.replaceChildren(...trips.map(renderTrip));
    tripResults.hidden = trips.length === 0;
    notice.textContent = trips.length
      ? `Resultado para ${from} → ${to} (${date}).`
      : `No hay viajes disponibles de ${from} a ${to} para esa fecha y cantidad de pasajeros.`;
  } catch {
    notice.textContent = "El buscador no pudo conectarse al servicio de viajes. Inténtalo de nuevo.";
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
