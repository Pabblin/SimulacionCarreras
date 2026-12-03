/**
 * Componente de barra de navegación inferior y barra de control superior (Carrera + Ahora ms).
 */
(function (global) {
  const PrologApp = (global.PrologApp = global.PrologApp || {});
  PrologApp.components = PrologApp.components || {};

  function initNavbar() {
    const nav = document.querySelector('nav[data-active-classes]');
    if (!nav) return;

    const currentPage = document.body.getAttribute('data-page');
    if (currentPage) {
      const activeClasses = (nav.getAttribute('data-active-classes') || 'text-secondary-container')
        .split(/\s+/)
        .filter(Boolean);
      const inactiveClasses = ['text-outline', 'hover:text-on-surface'];
      const { swapClasses } = PrologApp.utils;

      nav.querySelectorAll('a[data-path]').forEach((link) => {
        const isActive = link.getAttribute('data-path') === currentPage;
        if (isActive) {
          link.setAttribute('aria-current', 'page');
          swapClasses(link, inactiveClasses, activeClasses);
        } else {
          link.removeAttribute('aria-current');
          swapClasses(link, activeClasses, inactiveClasses);
        }
      });
    }

    if (PrologApp.api && typeof PrologApp.api.syncNavLinks === 'function') {
      PrologApp.api.syncNavLinks();
    }
  }

  function updateHeaderTelemetry(decision) {
    const { fmt, esc, stageMeta } = PrologApp.utils;
    const badge = document.getElementById('hdr-etapa-badge');
    const ahoraEl = document.getElementById('hdr-ahora');
    if (badge && decision) {
      const meta = stageMeta(decision.etapa);
      badge.innerHTML = `<span class="material-symbols-outlined text-[13px] ${meta.colorClass}">${meta.icon}</span><span class="font-label-sm text-label-sm uppercase ${meta.colorClass}">${esc(fmt(decision.etapa))}</span>`;
    }
    if (ahoraEl && decision) {
      ahoraEl.textContent = `ahora: ${fmt(decision.ahora)} ms`;
    }
  }

  async function initControls(onReload) {
    const selectCarrera = document.getElementById('ctrl-carrera');
    const inputAhora = document.getElementById('ctrl-ahora');
    const btnAplicar = document.getElementById('ctrl-aplicar');
    const btnHecho = document.getElementById('ctrl-ahora-hecho');
    const api = PrologApp.api;
    const { esc } = PrologApp.utils;

    if (!selectCarrera || !api) return;

    const current = api.getState();
    if (inputAhora && current.ahora !== null) {
      inputAhora.value = String(current.ahora);
    }

    try {
      const data = await api.getCarreras();
      const carreras = data.carreras || [];
      selectCarrera.innerHTML = carreras
        .map((c) => `<option value="${esc(c.id)}">${esc(c.id)} (${c.vueltas} v.)</option>`)
        .join('');
      if (carreras.some((c) => c.id === current.carrera)) {
        selectCarrera.value = current.carrera;
      } else if (carreras.length) {
        api.setState({ carrera: carreras[0].id });
        selectCarrera.value = carreras[0].id;
      }
    } catch (_err) {
      selectCarrera.innerHTML = `<option value="${esc(current.carrera)}">${esc(current.carrera)}</option>`;
    }

    selectCarrera.addEventListener('change', () => {
      api.setState({ carrera: selectCarrera.value });
      if (typeof onReload === 'function') onReload();
    });

    if (btnAplicar && inputAhora) {
      const applyAhora = () => {
        const val = inputAhora.value.trim();
        api.setState({ ahora: val === '' ? null : Number(val) });
        if (typeof onReload === 'function') onReload();
      };
      btnAplicar.addEventListener('click', applyAhora);
      inputAhora.addEventListener('keydown', (e) => {
        if (e.key === 'Enter') applyAhora();
      });
    }

    if (btnHecho && inputAhora) {
      btnHecho.addEventListener('click', () => {
        inputAhora.value = '';
        api.setState({ ahora: null });
        if (typeof onReload === 'function') onReload();
      });
    }
  }

  PrologApp.components.initNavbar = initNavbar;
  PrologApp.components.initControls = initControls;
  PrologApp.components.updateHeaderTelemetry = updateHeaderTelemetry;
})(window);
