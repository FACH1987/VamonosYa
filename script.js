const origin = document.querySelector("#origin");
const destination = document.querySelector("#destination");
const travelDate = document.querySelector("#travelDate");
const notice = document.querySelector("#searchNotice");

document.querySelector("#currentYear").textContent = new Date().getFullYear();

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
