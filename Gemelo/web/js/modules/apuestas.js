/**
 * Módulo: Apuestas y liquidación — Lista de apuestas con razones, distribución y tabla de pagos.
 */
(function (global) {
  const PrologApp = (global.PrologApp = global.PrologApp || {});
  PrologApp.modules = PrologApp.modules || {};

  let lastDecision = null;

  function toggleBetDetail(card) {
    const details = card.querySelector('.bet-details');
    if (!details) return;
    const isHidden = details.classList.contains('hidden');
    document.querySelectorAll('.bet-details').forEach((el) => el.classList.add('hidden'));
    if (isHidden) details.classList.remove('hidden');
  }

  function exportSnapshot(btn) {
    if (!lastDecision) return;
    const originalText = btn.innerHTML;
    btn.innerHTML =
      '<span class="material-symbols-outlined text-[16px] animate-spin">refresh</span><span>EXPORTANDO...</span>';
    btn.disabled = true;

    const blob = new Blob([JSON.stringify(lastDecision, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `gemelo_${lastDecision.carrera || 'carrera'}_${lastDecision.ahora ?? 'ahora'}.json`;
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);

    setTimeout(() => {
      btn.innerHTML =
        '<span class="material-symbols-outlined text-[16px]">done_all</span><span>EXPORTADO</span>';
      setTimeout(() => {
        btn.innerHTML = originalText;
        btn.disabled = false;
      }, 1800);
    }, 300);
  }

  function bindEvents() {
    if (document.body.dataset.apuestasBound) return;
    document.body.dataset.apuestasBound = '1';

    document.addEventListener('click', (event) => {
      const card = event.target.closest('.bet-card');
      if (card) {
        toggleBetDetail(card);
        return;
      }
      const exportBtn = event.target.closest('[data-action="prolog-export"]');
      if (exportBtn) {
        exportSnapshot(exportBtn);
      }
    });
  }

  function renderApuestas(as) {
    const { esc, fmt, verdictBadge, verdictMeta } = PrologApp.utils;
    const listEl = document.getElementById('bet-list');
    const countEl = document.getElementById('apuestas-count');
    if (countEl) countEl.textContent = `${(as || []).length} APUESTAS`;
    if (!listEl) return;

    if (!as || !as.length) {
      listEl.innerHTML = `<div class="p-space-md rounded bg-surface-container font-body-sm text-body-sm text-outline">Sin apuestas registradas.</div>`;
      return;
    }

    listEl.innerHTML = as
      .map((a) => {
        const meta = verdictMeta(a.ventana);
        const razones = a.razones || [];
        return `
          <div class="bet-card bg-surface-container rounded-lg p-space-sm transition-all duration-200 cursor-pointer shadow-sm active:bg-surface-container-high">
            <div class="flex items-center justify-between gap-space-sm">
              <div class="flex items-center gap-space-sm min-w-0">
                <span class="font-label-sm text-label-sm text-primary uppercase">${esc(a.apuesta)}</span>
                <div class="flex flex-col min-w-0">
                  <span class="font-headline-sm text-headline-sm text-on-surface truncate">${esc(a.apostador)}</span>
                  <span class="font-body-sm text-body-sm text-outline">Piloto: <span class="text-secondary-fixed">${esc(a.piloto)}</span></span>
                </div>
              </div>
              <div class="flex flex-col items-end gap-1 flex-shrink-0">
                <span class="font-label-lg text-label-lg font-bold tabular-nums text-on-surface">${fmt(a.fichas)} <span class="font-label-sm text-label-sm text-outline font-normal">FICHAS</span></span>
                <div class="flex items-center gap-1 flex-wrap justify-end">
                  ${verdictBadge(a.ventana)}
                  ${verdictBadge(a.destino)}
                </div>
              </div>
            </div>
            <div class="bet-details hidden mt-space-xs pt-space-xs border-t border-surface-variant flex flex-col gap-1 text-body-sm">
              <div class="flex items-center gap-1 ${meta.textClass} font-label-sm">
                <span class="material-symbols-outlined text-[14px]">fact_check</span><span>RAZONES PROLOG (${razones.length})</span>
              </div>
              ${
                razones.length
                  ? `<ol class="pl-4 font-mono text-[11px] text-outline" style="list-style: decimal;">${razones.map((r) => `<li class="break-all">${esc(fmt(r))}</li>`).join('')}</ol>`
                  : `<p class="text-outline text-[11px] pl-4">Sin razones adicionales.</p>`
              }
            </div>
          </div>`;
      })
      .join('');
  }

  function renderDistribucion(as) {
    const { fmt, verdictTone } = PrologApp.utils;
    const el = document.getElementById('apuestas-distribucion');
    const totalEl = document.getElementById('apuestas-dist-total');

    const totals = { valid: 0, invalid: 0, pending: 0, neutral: 0 };
    (as || []).forEach((a) => {
      const tone = verdictTone(a.ventana);
      totals[tone] = (totals[tone] || 0) + (Number(a.fichas) || 0);
    });
    const grand = totals.valid + totals.invalid + totals.pending + totals.neutral;
    if (totalEl) totalEl.textContent = `TOTAL: ${fmt(grand)}`;
    if (!el) return;

    const pct = (v) => (grand > 0 ? ((v / grand) * 100).toFixed(2) : '0');
    el.innerHTML = `
      <div class="h-2 w-full bg-surface-container-lowest rounded-full overflow-hidden flex">
        <div class="h-full bg-[#39FF88]" style="width: ${pct(totals.valid)}%"></div>
        <div class="h-full bg-[#FF3B5C]" style="width: ${pct(totals.invalid)}%"></div>
        <div class="h-full bg-[#FFB800]" style="width: ${pct(totals.pending)}%"></div>
        <div class="h-full bg-outline" style="width: ${pct(totals.neutral)}%"></div>
      </div>
      <div class="flex flex-wrap items-center justify-between gap-2 text-outline text-[11px]">
        <span class="flex items-center gap-1"><span class="w-1.5 h-1.5 rounded-full bg-[#39FF88]"></span>Cuentan: <strong class="text-on-surface font-label-sm">${fmt(totals.valid)}</strong></span>
        <span class="flex items-center gap-1"><span class="w-1.5 h-1.5 rounded-full bg-[#FF3B5C]"></span>No cuentan: <strong class="text-on-surface font-label-sm">${fmt(totals.invalid)}</strong></span>
        <span class="flex items-center gap-1"><span class="w-1.5 h-1.5 rounded-full bg-[#FFB800]"></span>En duda: <strong class="text-on-surface font-label-sm">${fmt(totals.pending)}</strong></span>
      </div>`;
  }

  function renderLiquidacion(p) {
    const { esc, fmt } = PrologApp.utils;
    const el = document.getElementById('apuestas-liquidacion');
    const pozoKpi = document.getElementById('apuestas-pozo');
    const destinoKpi = document.getElementById('apuestas-destino-resumen');

    if (!p || p === 'sin_resultado') {
      if (pozoKpi) pozoKpi.textContent = '—';
      if (destinoKpi) destinoKpi.textContent = 'sin_resultado';
      if (el) {
        el.innerHTML = `<p class="font-body-sm text-body-sm text-outline">Todavía no hay resultado válido sobre el que pagar.</p>`;
      }
      return;
    }

    if (pozoKpi) pozoKpi.textContent = fmt(p.pozo);
    if (destinoKpi) destinoKpi.textContent = fmt(p.destino);
    if (!el) return;

    const pagosRows = (p.pagos || [])
      .map((x) => {
        const [ap, apostador, piloto, fichas, pago] = x.args;
        return `
          <tr>
            <td>${esc(ap)}</td>
            <td>${esc(apostador)}</td>
            <td class="text-secondary-fixed">${esc(piloto)}</td>
            <td class="tabular-nums">${fmt(fichas)}</td>
            <td class="tabular-nums text-[#39FF88] font-bold">${fmt(pago)}</td>
          </tr>`;
      })
      .join('');

    const tablaPagos = pagosRows
      ? `<div class="overflow-x-auto">
           <table class="gemelo-table">
             <thead><tr><th>Apuesta</th><th>Apostador</th><th>Piloto</th><th>Fichas</th><th>Le toca</th></tr></thead>
             <tbody>${pagosRows}</tbody>
           </table>
         </div>`
      : `<p class="font-body-sm text-body-sm text-outline">Sin pagos individuales.</p>`;

    el.innerHTML = `
      <div class="flex flex-col text-body-sm">
        <div class="flex items-center justify-between py-1 border-b border-surface-variant/40">
          <span class="text-outline">Pozo (total apostado)</span>
          <span class="font-body-md text-on-surface font-bold tabular-nums">${fmt(p.pozo)} <span class="text-outline font-normal text-[11px]">Fichas</span></span>
        </div>
        <div class="flex items-center justify-between py-1 border-b border-surface-variant/40">
          <span class="text-outline">Comisión de la casa</span>
          <span class="font-body-md text-primary font-bold tabular-nums">${fmt(p.comision)} <span class="text-outline font-normal text-[11px]">Fichas</span></span>
        </div>
        <div class="flex items-center justify-between py-1 border-b border-surface-variant/40">
          <span class="text-outline">Pozo neto</span>
          <span class="font-body-md text-secondary-container font-bold tabular-nums">${fmt(p.neto)} <span class="text-outline font-normal text-[11px]">Fichas</span></span>
        </div>
        <div class="flex items-center justify-between py-1 border-b border-surface-variant/40">
          <span class="text-outline">Repartido</span>
          <span class="font-body-md text-[#39FF88] font-bold tabular-nums">${fmt(p.repartido)} <span class="text-outline font-normal text-[11px]">Fichas</span></span>
        </div>
        <div class="flex items-center justify-between py-1 border-b border-surface-variant/40">
          <span class="text-outline">Residuo (para la casa)</span>
          <span class="font-body-md text-tertiary font-bold tabular-nums">${fmt(p.residuo)} <span class="text-outline font-normal text-[11px]">Fichas</span></span>
        </div>
        <div class="flex items-center justify-between py-1 border-b border-surface-variant/40">
          <span class="text-outline">Destino / Ganadores</span>
          <span class="font-body-sm text-on-surface">${esc(fmt(p.destino))} · ${esc(fmt(p.ganadores))}</span>
        </div>
        <div class="flex items-center justify-between py-1">
          <span class="text-outline">Según</span>
          <span class="font-body-sm text-secondary-fixed">${esc(fmt(p.fuente))}</span>
        </div>
      </div>
      ${tablaPagos}
      <div class="pt-space-xs border-t border-surface-variant flex flex-wrap items-center justify-between gap-2 text-outline font-body-sm">
        <span class="text-[11px] tabular-nums">✓ Lo repartido + residuo + comisión = pozo</span>
        <button class="inline-flex items-center gap-1 px-space-sm py-1.5 rounded bg-surface-container-high hover:text-on-surface text-outline font-label-sm text-label-sm uppercase transition-colors" data-action="prolog-export" type="button">
          <span class="material-symbols-outlined text-[16px]">file_download</span><span>Exportar JSON</span>
        </button>
      </div>`;
  }

  async function initApuestas() {
    bindEvents();
    const listEl = document.getElementById('bet-list');
    const { esc } = PrologApp.utils;

    try {
      const estado = await PrologApp.api.getEstado();
      const d = estado.decision;
      lastDecision = d;
      PrologApp.components.updateHeaderTelemetry(d);
      renderApuestas(d.apuestas || []);
      renderDistribucion(d.apuestas || []);
      renderLiquidacion(d.pago);
    } catch (err) {
      if (listEl) {
        listEl.innerHTML = `<div class="p-space-md rounded bg-surface-container font-body-md text-body-md text-[#FF3B5C]">Error consultando apuestas: ${esc(err.message)}</div>`;
      }
    }
  }

  PrologApp.modules.apuestas = initApuestas;
})(window);
