/**
 * Módulo: Pista — Etapa, Clasificación vigente y Estado de cada piloto.
 */
(function (global) {
  const PrologApp = (global.PrologApp = global.PrologApp || {});
  PrologApp.modules = PrologApp.modules || {};

  function renderBanner(d) {
    const { esc, fmt, stageMeta } = PrologApp.utils;
    const el = document.getElementById('pista-banner');
    if (!el) return;

    const meta = stageMeta(d.etapa);
    const det = d.detalle_accion ? ` — ${esc(fmt(d.detalle_accion))}` : '';
    const contr = d.contradicciones || [];
    const contrHtml = contr.length
      ? `<div class="mt-2 px-space-sm py-1 rounded bg-surface-container-lowest font-mono text-[11px]" style="color: #FF2E88;">
           ⚠ ${contr.length} contradicción(es) señalada(s): ${contr.map((c) => esc(fmt(c))).join(' · ')}
         </div>`
      : '';
    el.className = `flex flex-col sm:flex-row sm:items-center justify-between gap-space-sm p-space-md bg-surface-container rounded-lg shadow-md border-l-4 ${meta.borderClass}`;
    el.innerHTML = `
      <div class="flex items-center gap-space-sm min-w-0">
        <div class="w-10 h-10 rounded bg-surface-container-high flex items-center justify-center flex-shrink-0 ${meta.colorClass}">
          <span class="material-symbols-outlined text-[20px]">${meta.icon}</span>
        </div>
        <div class="flex flex-col min-w-0">
          <span class="font-label-sm text-label-sm text-outline uppercase tracking-wider">ETAPA DE CARRERA · ${esc(d.carrera)}</span>
          <h2 class="font-headline-md text-headline-md ${meta.colorClass} uppercase font-bold tracking-wide leading-none mt-0.5">
            ${esc(fmt(d.etapa))}
          </h2>
          <div class="font-body-sm text-body-sm text-on-surface mt-1">
            Decisión: <strong class="text-secondary-container">${esc(fmt(d.accion))}</strong>${det}
          </div>
          ${contrHtml}
        </div>
      </div>
      <div class="flex items-center gap-space-xs bg-surface-container-lowest px-space-sm py-1.5 rounded self-start sm:self-auto flex-shrink-0">
        <span class="font-label-sm text-label-sm text-outline uppercase">AHORA:</span>
        <span class="font-label-lg text-label-lg text-secondary-container tabular-nums font-bold">${fmt(d.ahora)} ms</span>
      </div>`;
  }

  function renderClasificacion(c) {
    const { esc, fmt } = PrologApp.utils;
    const el = document.getElementById('pista-clasificacion');
    const metaEl = document.getElementById('pista-clasificacion-meta');
    if (!el) return;

    if (Array.isArray(c)) {
      if (metaEl) metaEl.textContent = 'FINAL // LLEGADA A META';
      if (!c.length) {
        el.innerHTML = `<div class="p-space-sm font-body-sm text-body-sm text-outline">Sin llegadas a meta registradas.</div>`;
        return;
      }
      let pos = 1;
      el.innerHTML = c
        .map((g) => {
          const isTie = Array.isArray(g) && g.length > 1;
          const num = String(pos).padStart(2, '0');
          pos += Array.isArray(g) ? g.length : 1;
          const badgePos =
            num === '01'
              ? 'bg-primary text-on-primary'
              : 'bg-surface-container-high text-on-surface';
          const tieBadge = isTie
            ? `<span class="px-1.5 py-0.5 rounded bg-[#FFB800]/10 text-[#FFB800] font-label-sm text-label-sm uppercase font-bold tracking-wider">EMPATE EXPLÍCITO</span>`
            : '';
          return `
            <div class="flex items-center justify-between px-space-sm py-2 rounded bg-surface-container">
              <div class="flex items-center gap-space-sm min-w-0">
                <span class="w-6 h-6 rounded ${badgePos} flex items-center justify-center font-label-md text-label-md font-bold flex-shrink-0">${num}</span>
                <span class="font-body-md text-body-md text-on-surface truncate font-semibold">${esc(fmt(g))}</span>
                ${tieBadge}
              </div>
              <span class="font-label-sm text-label-sm text-secondary-container uppercase flex-shrink-0 pl-2">META</span>
            </div>`;
        })
        .join('');
      return;
    }

    if (metaEl) metaEl.textContent = 'PROVISIONAL // ÚLTIMA VUELTA';
    const orden = c && c.args && c.args[0] && c.args[0].args ? c.args[0].args[0] : [];
    const fuera = c && c.args && c.args[1] && c.args[1].args ? c.args[1].args[0] : [];

    const rows = orden.length
      ? orden
          .map((p, idx) => {
            const num = String(idx + 1).padStart(2, '0');
            const badgePos =
              idx === 0 ? 'bg-primary text-on-primary' : 'bg-surface-container-high text-on-surface';
            return `
              <div class="flex items-center justify-between px-space-sm py-2 rounded bg-surface-container">
                <div class="flex items-center gap-space-sm min-w-0">
                  <span class="w-6 h-6 rounded ${badgePos} flex items-center justify-center font-label-md text-label-md font-bold flex-shrink-0">${num}</span>
                  <span class="font-body-md text-body-md text-on-surface truncate font-semibold">${esc(fmt(p))}</span>
                </div>
                <span class="font-label-sm text-label-sm text-outline uppercase flex-shrink-0 pl-2">EN PISTA</span>
              </div>`;
          })
          .join('')
      : `<div class="p-space-sm font-body-sm text-body-sm text-outline">Sin pilotos con posición.</div>`;

    const fueraHtml = `
      <div class="px-space-sm py-2 rounded bg-surface-container-low font-body-sm text-body-sm text-outline">
        Fuera (declarado por la dirección): <strong class="text-on-surface">${fuera.length ? esc(fmt(fuera)) : 'nadie'}</strong>
      </div>`;

    el.innerHTML = rows + fueraHtml;
  }

  function renderPilotos(ps) {
    const { esc, fmt, verdictBadge } = PrologApp.utils;
    const el = document.getElementById('pista-pilotos');
    if (!el) return;

    if (!ps || !ps.length) {
      el.innerHTML = `<div class="p-space-sm font-body-sm text-body-sm text-outline">Sin pilotos.</div>`;
      return;
    }

    el.innerHTML = ps
      .map((p) => {
        const ev = p.evidencia || [];
        const detHtml = ev.length
          ? `<details class="gemelo-details mt-1">
               <summary>razones (${ev.length})</summary>
               <ol>${ev.map((i) => `<li>${esc(fmt(i))}</li>`).join('')}</ol>
             </details>`
          : '';
        return `
          <div class="flex flex-col p-space-sm bg-surface-container rounded gap-1">
            <div class="flex items-center justify-between gap-1">
              <span class="font-headline-sm text-headline-sm text-on-surface font-semibold truncate">${esc(p.piloto)}</span>
              ${verdictBadge(p.estado)}
            </div>
            ${detHtml}
          </div>`;
      })
      .join('');
  }

  async function initPista() {
    const banner = document.getElementById('pista-banner');
    const { esc } = PrologApp.utils;
    try {
      const estado = await PrologApp.api.getEstado();
      const d = estado.decision;
      PrologApp.components.updateHeaderTelemetry(d);
      renderBanner(d);
      renderClasificacion(d.clasificacion);
      renderPilotos(d.pilotos);
    } catch (err) {
      if (banner) {
        banner.innerHTML = `<div class="font-body-md text-body-md text-[#FF3B5C]">Error consultando el gemelo: ${esc(err.message)}</div>`;
      }
    }
  }

  PrologApp.modules.pista = initPista;
})(window);
