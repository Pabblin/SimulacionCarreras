/**
 * Módulo: Bitácora — Línea de tiempo de eventos, filtros y órdenes compatibles en instantes empatados.
 */
(function (global) {
  const PrologApp = (global.PrologApp = global.PrologApp || {});
  PrologApp.modules = PrologApp.modules || {};

  let currentFilter = 'all';

  function bindFilters() {
    const filterButtons = document.querySelectorAll('#log-filter-bar .filter-pill');
    if (!filterButtons.length) return;

    const { swapClasses } = PrologApp.utils;
    const activeClasses = [
      'bg-secondary-container',
      'text-on-secondary',
      'shadow-[0_0_12px_rgba(0,227,253,0.35)]',
    ];
    const inactiveClasses = ['bg-surface-container', 'text-outline'];

    filterButtons.forEach((btn) => {
      if (btn.dataset.bound) return;
      btn.dataset.bound = '1';
      btn.addEventListener('click', () => {
        currentFilter = btn.getAttribute('data-filter') || 'all';
        filterButtons.forEach((b) => swapClasses(b, activeClasses, inactiveClasses));
        swapClasses(btn, inactiveClasses, activeClasses);
        applyFilter();
      });
    });
  }

  function applyFilter() {
    document.querySelectorAll('#bitacora-stream .log-event').forEach((item) => {
      const status = item.getAttribute('data-status');
      item.style.display = currentFilter === 'all' || currentFilter === status ? 'flex' : 'none';
    });
  }

  function renderEventos(evs) {
    const { esc, fmt, verdictMeta, verdictBadge } = PrologApp.utils;
    const stream = document.getElementById('bitacora-stream');
    const countEl = document.getElementById('bitacora-count');
    const allBadge = document.getElementById('filter-count-all');

    if (countEl) {
      countEl.innerHTML = `<span class="material-symbols-outlined text-[13px]">database</span><span>${(evs || []).length} EVENTOS</span>`;
    }
    if (allBadge) {
      allBadge.textContent = String((evs || []).length);
    }
    if (!stream) return;

    if (!evs || !evs.length) {
      stream.innerHTML = `<div class="p-space-md rounded bg-surface-container-low font-body-sm text-body-sm text-outline">Sin eventos registrados.</div>`;
      return;
    }

    stream.innerHTML = evs
      .map((e) => {
        const meta = verdictMeta(e.validez);
        return `
          <div class="log-event relative flex flex-col gap-space-xs" data-status="${meta.tone}">
            <div class="absolute -left-[29px] top-3.5 w-[14px] h-[14px] rounded-full bg-surface-container-lowest flex items-center justify-center">
              <span class="w-2 h-2 rounded-full ${meta.dotClass}"></span>
            </div>
            <div class="flex items-center justify-between gap-space-xs">
              <div class="flex items-center gap-2">
                <span class="material-symbols-outlined text-[14px] text-outline">schedule</span>
                <span class="font-label-lg text-label-lg text-on-surface tabular-nums tracking-wider font-semibold">${fmt(e.instante)} ms</span>
              </div>
              <span class="font-label-sm text-label-sm tracking-wider uppercase text-outline">[${esc(e.fuente)}]</span>
            </div>
            <div class="p-space-md rounded bg-surface-container-low transition-all duration-200 relative overflow-hidden">
              <div class="flex flex-col gap-space-xs">
                <div class="flex items-start justify-between gap-space-sm">
                  <div class="flex flex-col min-w-0">
                    <span class="font-label-sm text-label-sm text-outline uppercase tracking-wider">${esc(e.sujeto)} · etapa ${esc(fmt(e.etapa))}</span>
                    <h3 class="font-headline-sm text-headline-sm text-on-surface font-semibold tracking-wide break-all">
                      ${esc(fmt(e.evento))}
                    </h3>
                  </div>
                  <div class="flex-shrink-0">${verdictBadge(e.validez)}</div>
                </div>
              </div>
            </div>
          </div>`;
      })
      .join('');

    applyFilter();
  }

  function renderSecuencias(secs) {
    const { esc, fmt } = PrologApp.utils;
    const el = document.getElementById('bitacora-secuencias');
    const countEl = document.getElementById('secuencias-count');
    if (countEl) countEl.textContent = `${(secs || []).length} GRUPOS`;
    if (!el) return;

    if (!secs || !secs.length) {
      el.innerHTML = `<div class="p-space-md rounded bg-surface-container-low font-body-sm text-body-sm text-outline">No hay instantes con varios eventos simultáneos.</div>`;
      return;
    }

    el.innerHTML = secs
      .map((s) => {
        const items = (s.eventos || []).concat(s.evidencia || []);
        const det = items.length
          ? `<details class="gemelo-details mt-1">
               <summary>eventos y evidencia (${items.length})</summary>
               <ol>${items.map((i) => `<li>${esc(fmt(i))}</li>`).join('')}</ol>
             </details>`
          : '';
        return `
          <div class="p-space-md rounded bg-surface-container-low flex flex-col gap-space-xs">
            <div class="flex items-center justify-between gap-space-sm">
              <span class="font-label-lg text-label-lg text-secondary-container tabular-nums">${fmt(s.instante)} ms</span>
              <span class="font-label-sm text-label-sm text-outline uppercase">SIMULTÁNEOS</span>
            </div>
            <div class="font-body-md text-body-md text-on-surface">${esc(fmt(s.resultado))}</div>
            ${det}
          </div>`;
      })
      .join('');
  }

  async function initBitacora() {
    bindFilters();
    const stream = document.getElementById('bitacora-stream');
    const { esc } = PrologApp.utils;

    try {
      const [estado, evData, seqData] = await Promise.all([
        PrologApp.api.getEstado(),
        PrologApp.api.getEventos(),
        PrologApp.api.getSecuencias(),
      ]);
      PrologApp.components.updateHeaderTelemetry(estado.decision);
      renderEventos(evData.eventos || []);
      renderSecuencias(seqData.secuencias || []);
    } catch (err) {
      if (stream) {
        stream.innerHTML = `<div class="p-space-md rounded bg-surface-container-low font-body-md text-body-md text-[#FF3B5C]">Error consultando bitácora: ${esc(err.message)}</div>`;
      }
    }
  }

  PrologApp.modules.bitacora = initBitacora;
})(window);
