/**
 * Punto de entrada principal — PROLOG · Neo Tokyo — Gemelo Digital.
 * Inicializa barra de navegación, controles de carrera/instante y módulo de la vista activa.
 */
(function (global) {
  function bootstrap() {
    const PrologApp = global.PrologApp || {};
    const page = document.body.getAttribute('data-page');
    const loadPage =
      page && PrologApp.modules && typeof PrologApp.modules[page] === 'function'
        ? PrologApp.modules[page]
        : null;

    if (PrologApp.components && typeof PrologApp.components.initNavbar === 'function') {
      PrologApp.components.initNavbar();
    }

    if (PrologApp.components && typeof PrologApp.components.initControls === 'function') {
      PrologApp.components.initControls(() => {
        if (loadPage) loadPage();
      });
    }

    if (loadPage) {
      loadPage();
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', bootstrap);
  } else {
    bootstrap();
  }
})(window);
