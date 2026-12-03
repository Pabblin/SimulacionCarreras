/**
 * PROLOG · Neo Tokyo — Gemelo Digital
 * Cliente HTTP para la API JSON de SWI-Prolog y estado de consulta (?carrera, ?ahora).
 */
(function (global) {
  const PrologApp = (global.PrologApp = global.PrologApp || {});

  const STORAGE_CARRERA = 'gemelo_carrera';
  const STORAGE_AHORA = 'gemelo_ahora';

  function readInitialState() {
    const params = new URLSearchParams(global.location.search);
    const urlCarrera = params.get('carrera');
    const urlAhora = params.get('ahora');

    let carrera = urlCarrera || global.sessionStorage.getItem(STORAGE_CARRERA) || 'c1';
    let ahora = null;

    if (urlAhora !== null && urlAhora !== '') {
      const n = Number(urlAhora);
      if (!Number.isNaN(n)) ahora = n;
    } else if (urlAhora === null) {
      const savedAhora = global.sessionStorage.getItem(STORAGE_AHORA);
      if (savedAhora !== null && savedAhora !== '') {
        const n = Number(savedAhora);
        if (!Number.isNaN(n)) ahora = n;
      }
    }

    return { carrera, ahora };
  }

  const state = readInitialState();

  function syncNavLinks() {
    const q = buildQuery();
    document.querySelectorAll('nav a[data-path]').forEach((link) => {
      const base = link.getAttribute('data-base-href') || link.getAttribute('href').split('?')[0];
      link.setAttribute('data-base-href', base);
      link.setAttribute('href', `${base}?${q}`);
    });
  }

  function setState(next) {
    if (next.carrera !== undefined) {
      state.carrera = next.carrera;
      global.sessionStorage.setItem(STORAGE_CARRERA, state.carrera);
    }
    if (next.ahora !== undefined) {
      state.ahora = next.ahora;
      if (state.ahora === null || state.ahora === '') {
        state.ahora = null;
        global.sessionStorage.removeItem(STORAGE_AHORA);
      } else {
        global.sessionStorage.setItem(STORAGE_AHORA, String(state.ahora));
      }
    }

    const params = new URLSearchParams();
    params.set('carrera', state.carrera);
    if (state.ahora !== null) params.set('ahora', String(state.ahora));
    const newUrl = `${global.location.pathname}?${params.toString()}`;
    global.history.replaceState(null, '', newUrl);
    syncNavLinks();
  }

  function buildQuery() {
    const q = [`carrera=${encodeURIComponent(state.carrera)}`];
    if (state.ahora !== null) q.push(`ahora=${encodeURIComponent(state.ahora)}`);
    return q.join('&');
  }

  async function fetchJson(url) {
    const res = await fetch(url);
    if (!res.ok) {
      throw new Error(`${res.status} ${await res.text()}`);
    }
    return res.json();
  }

  PrologApp.api = {
    getState: () => ({ ...state }),
    setState,
    syncNavLinks,
    buildQuery,
    getCarreras: () => fetchJson('/api/carreras'),
    getEstado: () => fetchJson(`/api/estado?${buildQuery()}`),
    getEventos: () => fetchJson(`/api/eventos?${buildQuery()}`),
    getSecuencias: () => fetchJson(`/api/secuencias?${buildQuery()}`),
    getPreguntas: () => fetchJson(`/api/preguntas?${buildQuery()}`),
  };
})(window);
