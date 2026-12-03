/**
 * Módulo: Juez — Decisión arbitral, qué falta, las cinco preguntas, situaciones deducidas y explicación.
 */
(function (global) {
  const PrologApp = (global.PrologApp = global.PrologApp || {});
  PrologApp.modules = PrologApp.modules || {};

  let preguntasCache = [];

  function renderDecision(d) {
    const { esc, fmt, stageMeta } = PrologApp.utils;
    const el = document.getElementById('juez-decision');
    if (!el) return;

    const meta = stageMeta(d.etapa);
    const det = d.detalle_accion ? ` — ${esc(fmt(d.detalle_accion))}` : '';
    el.innerHTML = `
      <div class="flex items-center justify-between gap-space-xs">
        <div class="flex items-center gap-space-xs">
          <span class="material-symbols-outlined text-[16px] text-outline">gavel</span>
          <span class="font-label-sm text-label-sm uppercase tracking-wider text-outline">Diagnóstico Arbitral · ${esc(d.carrera)}</span>
        </div>
        <span class="font-label-sm text-label-sm text-outline tabular-nums">ahora = ${fmt(d.ahora)} ms</span>
      </div>
      <div class="rounded-lg bg-surface-container-lowest p-space-md flex flex-col gap-space-xs">
        <div class="flex items-start gap-space-sm">
          <div class="w-9 h-9 rounded-lg bg-surface-container flex items-center justify-center flex-shrink-0 ${meta.colorClass}">
            <span class="material-symbols-outlined text-[22px]">${meta.icon}</span>
          </div>
          <div class="flex flex-col min-w-0">
            <span class="font-label-sm text-label-sm text-outline uppercase tracking-wider">Etapa: ${esc(fmt(d.etapa))}</span>
            <h1 class="font-headline-lg text-headline-lg text-on-surface uppercase tracking-tight mt-0.5 leading-snug">
              ${esc(fmt(d.accion))}${det}
            </h1>
          </div>
        </div>
      </div>`;
  }

  function renderFalta(f) {
    const { esc, fmt } = PrologApp.utils;
    const el = document.getElementById('juez-falta');
    const badge = document.getElementById('juez-falta-badge');
    const items = f || [];
    if (badge) badge.textContent = items.length ? `${items.length} pendientes` : 'Completo';
    if (!el) return;

    if (!items.length) {
      el.innerHTML = `<p class="font-body-sm text-body-sm text-outline">No falta nada para la etapa en que está la carrera; la decisión cambia solo si cambian los hechos.</p>`;
      return;
    }

    el.innerHTML = items
      .map(
        (x, i) => `
        <div class="flex items-start gap-space-sm p-space-sm rounded-lg bg-surface-container">
          <span class="font-label-sm text-label-sm text-outline mt-0.5 tabular-nums">${i + 1}.</span>
          <div class="flex flex-col min-w-0">
            <span class="font-body-md text-body-md text-on-surface font-semibold">${esc(fmt(x.args[0]))}</span>
            <span class="font-body-sm text-body-sm text-outline">${esc(fmt(x.args[1]))}</span>
          </div>
        </div>`
      )
      .join('');
  }

  function renderSelectedPregunta(idx) {
    const { esc, fmt, verdictBadge } = PrologApp.utils;
    const out = document.getElementById('simulacion-output');
    if (!out) return;

    const p = preguntasCache[idx];
    if (!p) {
      out.innerHTML = `<p class="font-body-sm text-body-sm text-outline">Sin preguntas disponibles.</p>`;
      return;
    }

    const ev = p.evidencia || [];
    const evHtml = ev.length
      ? `<details class="gemelo-details mt-1">
           <summary>evidencia (${ev.length})</summary>
           <ol>${ev.map((i) => `<li>${esc(fmt(i))}</li>`).join('')}</ol>
         </details>`
      : '';

    out.innerHTML = `
      <div class="flex items-center justify-between gap-2">
        <div class="flex items-center gap-space-xs min-w-0">
          <span class="w-2 h-2 rounded-full bg-secondary-container flex-shrink-0"></span>
          <span class="font-label-sm text-label-sm uppercase tracking-wider text-outline truncate">RESPUESTA MOTOR PROLOG</span>
        </div>
        ${verdictBadge(p.respuesta)}
      </div>
      <p class="font-body-md text-body-md text-on-surface leading-relaxed mt-1">${esc(p.pregunta)}</p>
      <div class="font-mono text-[12px] text-secondary-fixed break-all">${esc(fmt(p.respuesta))}</div>
      ${evHtml}`;
  }

  function renderPreguntas(ps) {
    const { esc } = PrologApp.utils;
    preguntasCache = ps || [];
    const select = document.getElementById('hipotesis-select');
    const btn = document.getElementById('btn-preguntar');
    const out = document.getElementById('simulacion-output');
    if (!select) return;

    if (!preguntasCache.length) {
      select.innerHTML = `<option value="">Sin preguntas</option>`;
      renderSelectedPregunta(0);
      return;
    }

    select.innerHTML = preguntasCache
      .map((p, idx) => `<option value="${idx}">${esc(p.pregunta)}</option>`)
      .join('');
    renderSelectedPregunta(0);

    if (btn && !btn.dataset.bound) {
      btn.dataset.bound = '1';
      btn.addEventListener('click', () => {
        if (out) out.classList.add('opacity-40');
        setTimeout(() => {
          renderSelectedPregunta(Number(select.value) || 0);
          if (out) out.classList.remove('opacity-40');
        }, 120);
      });
    }
    if (!select.dataset.bound) {
      select.dataset.bound = '1';
      select.addEventListener('change', () => {
        renderSelectedPregunta(Number(select.value) || 0);
      });
    }
  }

  function renderContradicciones(cs) {
    const { esc, fmt } = PrologApp.utils;
    const el = document.getElementById('juez-contradicciones');
    const countEl = document.getElementById('juez-contradicciones-count');
    const items = cs || [];
    if (countEl) countEl.textContent = `${items.length}`;
    if (!el) return;

    if (!items.length) {
      el.innerHTML = `<p class="font-body-sm text-body-sm text-outline">Sin contradicciones detectadas.</p>`;
      return;
    }

    el.innerHTML = items
      .map((c) => {
        const args = c && c.args ? c.args : [c];
        return `
          <div class="flex items-start gap-space-sm p-space-sm rounded-lg bg-surface-container border-l-4" style="border-left-color: #FF2E88;">
            <span class="font-label-md text-label-md font-bold" style="color: #FF2E88;">⚠</span>
            <span class="font-mono text-[12px] text-on-surface break-all">${esc(fmt(args.length > 1 ? c : args[0]))}</span>
          </div>`;
      })
      .join('');
  }

  function renderSituaciones(ss) {
    const { esc, fmt } = PrologApp.utils;
    const el = document.getElementById('juez-situaciones');
    const countEl = document.getElementById('juez-situaciones-count');
    const items = ss || [];
    if (countEl) countEl.textContent = `${items.length}`;
    if (!el) return;

    if (!items.length) {
      el.innerHTML = `<div class="p-space-sm rounded-lg bg-surface-container-low font-body-sm text-body-sm text-outline">Sin situaciones deducidas.</div>`;
      return;
    }

    el.innerHTML = items
      .map((s) => {
        const [ent, sit] = s.args || [];
        return `
          <div class="rounded-lg bg-surface-container-low p-space-sm flex items-center justify-between gap-space-sm">
            <span class="font-mono text-[12px] text-secondary-container break-all">${esc(fmt(ent))}</span>
            <span class="font-body-sm text-body-sm text-on-surface text-right break-all">${esc(fmt(sit))}</span>
          </div>`;
      })
      .join('');
  }

  function renderExplicacion(ev) {
    const { esc, fmt } = PrologApp.utils;
    const el = document.getElementById('juez-explicacion');
    const countEl = document.getElementById('juez-explicacion-count');
    const items = ev || [];
    if (countEl) countEl.textContent = `${items.length} pasos`;
    if (!el) return;

    if (!items.length) {
      el.innerHTML = `<div class="p-space-sm rounded-lg bg-surface-container-low font-body-sm text-body-sm text-outline">Sin pasos de explicación.</div>`;
      return;
    }

    el.innerHTML = items
      .map(
        (e, i) => `
        <article class="rounded-lg bg-surface-container-low p-space-sm flex items-start gap-space-sm">
          <span class="font-label-sm text-label-sm text-outline tabular-nums mt-0.5">[${String(i + 1).padStart(2, '0')}]</span>
          <span class="font-mono text-[11px] text-on-surface break-all">${esc(fmt(e))}</span>
        </article>`
      )
      .join('');
  }

  async function initJuez() {
    const decisionEl = document.getElementById('juez-decision');
    const { esc } = PrologApp.utils;

    try {
      const [estado, pregData] = await Promise.all([
        PrologApp.api.getEstado(),
        PrologApp.api.getPreguntas(),
      ]);
      const d = estado.decision;
      PrologApp.components.updateHeaderTelemetry(d);
      renderDecision(d);
      renderFalta(d.que_falta);
      renderPreguntas(pregData.preguntas || []);
      renderContradicciones(d.contradicciones || []);
      renderSituaciones(estado.situaciones || []);
      renderExplicacion(estado.explicacion || []);
    } catch (err) {
      if (decisionEl) {
        decisionEl.innerHTML = `<div class="font-body-md text-body-md text-[#FF3B5C]">Error consultando al juez: ${esc(err.message)}</div>`;
      }
    }
  }

  PrologApp.modules.juez = initJuez;
})(window);
