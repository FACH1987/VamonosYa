const origin = document.querySelector("#origin");
const destination = document.querySelector("#destination");
const travelDate = document.querySelector("#travelDate");
const notice = document.querySelector("#searchNotice");
const installButton = document.querySelector("#installButton");
let installPrompt = null;

document.querySelector("#currentYear").textContent = new Date().getFullYear();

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

const today = new Date();
const localToday = new Date(today.getTime() - today.getTimezoneOffset() * 60000)
  .toISOString()
  .slice(0, 10);
travelDate.min = localToday;
travelDate.value = localToday;

document.querySelector("#swapButton").addEventListener("click", () => {
  const previousOrigin = origin.value;
  origin.value = destination.value;
  destination.value = previousOrigin;
});

document.querySelector("#tripSearch").addEventListener("submit", (event) => {
  event.preventDefault();

  if (origin.value === destination.value) {
    notice.textContent = "Elige ciudades diferentes para encontrar tu viaje.";
    notice.classList.add("visible");
    return;
  }

  const formattedDate = new Intl.DateTimeFormat("es-NI", {
    day: "numeric",
    month: "long",
    year: "numeric"
  }).format(new Date(`${travelDate.value}T12:00:00`));

  notice.textContent = `¡Listo! Buscando viajes de ${origin.value} a ${destination.value} para el ${formattedDate}.`;
  notice.classList.add("visible");
});

document.querySelectorAll("[data-route]").forEach((link) => {
  link.addEventListener("click", () => {
    const [from, to] = link.dataset.route.split("|");
    origin.value = from;
    destination.value = to;
  });
});

document.querySelector("#accountButton").addEventListener("click", () => {
  notice.textContent = "Muy pronto podrás iniciar sesión y gestionar tus viajes desde aquí.";
  notice.classList.add("visible");
  document.querySelector("#tripSearch").scrollIntoView({ behavior: "smooth", block: "center" });
});
