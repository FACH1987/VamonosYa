(() => {
  const mount = document.querySelector("#operatorPortalMount");
  const installButton = document.querySelector("#installOperatorApp");
  const installStatus = document.querySelector("#operatorInstallStatus");
  let installPrompt = null;
  document.querySelector("#operatorYear").textContent = new Date().getFullYear();

  function showInstallStatus(message) {
    installStatus.textContent = message;
    installStatus.hidden = false;
  }

  if ("serviceWorker" in navigator) {
    navigator.serviceWorker.register("./sw.js").catch((error) => {
      console.error("No se pudo registrar la instalación del portal:", error);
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
      showInstallStatus(isAppleMobile
        ? "En Safari, toca Compartir y elige «Añadir a pantalla de inicio»."
        : "Abre el menú de tu navegador y elige «Instalar portal» o «Añadir a pantalla de inicio».");
      return;
    }

    try {
      await installPrompt.prompt();
      const { outcome } = await installPrompt.userChoice;
      showInstallStatus(outcome === "accepted"
        ? "El portal se está instalando en tu dispositivo."
        : "Puedes instalar el portal cuando quieras desde este botón.");
    } catch (error) {
      console.error("No se pudo iniciar la instalación del portal:", error);
      showInstallStatus("No se pudo iniciar la instalación. Inténtalo desde el menú del navegador.");
    } finally {
      installPrompt = null;
    }
  });

  window.addEventListener("appinstalled", () => {
    installPrompt = null;
    installButton.hidden = true;
    showInstallStatus("El portal quedó instalado en tu dispositivo.");
  });

  function showLoadError() {
    mount.innerHTML = '<p class="coop-status error">No se pudo cargar el portal de operadores. Actualiza la página e inténtalo nuevamente.</p>';
  }

  async function loadPortal() {
    const config = window.VAMONOSYA_SUPABASE_CONFIG;
    window.vamonosyaSupabase = window.supabase && config
      ? window.supabase.createClient(config.url, config.publishableKey, {
          auth: { persistSession: true, autoRefreshToken: false, detectSessionInUrl: true }
        })
      : null;

    const response = await fetch("./index.html", { cache: "no-store" });
    if (!response.ok) throw new Error("No se pudo leer la plantilla del portal.");
    const page = new DOMParser().parseFromString(await response.text(), "text/html");
    const dialog = page.querySelector("#cooperativeDialog");
    if (!dialog) throw new Error("La plantilla del portal no está disponible.");
    mount.replaceChildren(document.importNode(dialog, true));

    const script = document.createElement("script");
    script.src = "./cooperative.js";
    script.addEventListener("error", showLoadError, { once: true });
    document.body.append(script);
  }

  loadPortal().catch((error) => {
    console.error("No se pudo iniciar el portal de operadores:", error.message);
    showLoadError();
  });
})();
