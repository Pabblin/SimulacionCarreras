/**
 * PROLOG · Neo Tokyo — Gemelo Digital
 * Utilidades compartidas del frontend (solo formato y presentación; ninguna regla de dominio).
 */
(function (global) {
  const PrologApp = (global.PrologApp = global.PrologApp || {});
  PrologApp.components = PrologApp.components || {};
  PrologApp.modules = PrologApp.modules || {};

  function swapClasses(element, removeList, addList) {
    if (!element) return;
    if (removeList && removeList.length) element.classList.remove(...removeList);
    if (addList && addList.length) element.classList.add(...addList);
  }

  function esc(s) {
    return String(s).replace(/[&<>"']/g, (c) => (
      { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]
    ));
  }

  // Un término Prolog llega como {tipo, args}; se muestra igual que en Prolog.
  function fmt(x) {
    if (x === null || x === undefined) return '';
    if (typeof x === 'number') return x.toLocaleString('es');
    if (typeof x === 'string') return x;
    if (Array.isArray(x)) return x.map(fmt).join(', ');
    if (x.tipo !== undefined) {
      const args = (x.args || []).map(fmt).join(', ');
      return args ? `${x.tipo}(${args})` : x.tipo;
    }
    if (typeof x === 'object') {
      return Object.entries(x)
        .map(([k, v]) => `${k}: ${fmt(v)}`)
        .join(' · ');
    }
    return String(x);
  }

  function termName(v) {
    if (v === null || v === undefined) return '';
    return v && v.tipo !== undefined ? String(v.tipo) : String(v);
  }

  const VALID_TERMS = new Set(['si', 'cuenta', 'gana', 'aceptada_pendiente', 'sigue', 'define_etapa']);
  const INVALID_TERMS = new Set([
    'no',
    'no_cuenta',
    'pierde',
    'rechazada_y_reembolsada',
    'abandono',
    'cancelada',
  ]);
  // no_define_la_etapa es «en duda», no inválido: la cancelación que solo
  // anotó la bitácora deja la decisión en «no se sabe» hasta que la
  // dirección confirme (punto 4 de la auditoría)
  const PENDING_TERMS = new Set(['ambiguo', 'no_se_sabe', 'en_duda', 'sin_resultado', 'no_define_la_etapa']);

  function verdictTone(v) {
    const t = termName(v);
    if (VALID_TERMS.has(t)) return 'valid';
    if (INVALID_TERMS.has(t)) return 'invalid';
    if (PENDING_TERMS.has(t)) return 'pending';
    return 'neutral';
  }

  function verdictMeta(v) {
    const tone = verdictTone(v);
    const label = fmt(v);
    if (tone === 'valid') {
      return {
        tone,
        symbol: '✓',
        label,
        badgeClass: 'bg-[#39FF88]/10 text-[#39FF88]',
        textClass: 'text-[#39FF88]',
        dotClass: 'bg-[#39FF88]',
      };
    }
    if (tone === 'invalid') {
      return {
        tone,
        symbol: '✕',
        label,
        badgeClass: 'bg-[#FF3B5C]/10 text-[#FF3B5C]',
        textClass: 'text-[#FF3B5C]',
        dotClass: 'bg-[#FF3B5C]',
      };
    }
    if (tone === 'pending') {
      return {
        tone,
        symbol: '?',
        label,
        badgeClass: 'bg-[#FFB800]/10 text-[#FFB800]',
        textClass: 'text-[#FFB800]',
        dotClass: 'bg-[#FFB800]',
      };
    }
    return {
      tone: 'neutral',
      symbol: '·',
      label,
      badgeClass: 'bg-surface-container-high text-outline',
      textClass: 'text-outline',
      dotClass: 'bg-outline',
    };
  }

  function verdictBadge(v) {
    const m = verdictMeta(v);
    return `<span class="inline-flex items-center gap-1 px-2 py-0.5 rounded ${m.badgeClass} font-label-sm text-label-sm uppercase tracking-wider font-bold"><span>${m.symbol}</span><span>${esc(m.label)}</span></span>`;
  }

  function stageMeta(etapa) {
    const t = termName(etapa);
    if (t.includes('final') || t.includes('termin') || t.includes('cerrada') || t.includes('meta')) {
      return { icon: 'sports_score', colorClass: 'text-[#39FF88]', borderClass: 'border-[#39FF88]' };
    }
    if (t.includes('cancel') || t.includes('suspend')) {
      return { icon: 'cancel', colorClass: 'text-[#FF3B5C]', borderClass: 'border-[#FF3B5C]' };
    }
    if (t.includes('neutral') || t.includes('duda') || t.includes('safety')) {
      return { icon: 'warning', colorClass: 'text-[#FFB800]', borderClass: 'border-[#FFB800]' };
    }
    return { icon: 'sensors', colorClass: 'text-secondary-container', borderClass: 'border-secondary-container' };
  }

  PrologApp.utils = {
    swapClasses,
    esc,
    fmt,
    termName,
    verdictTone,
    verdictMeta,
    verdictBadge,
    stageMeta,
  };
})(window);
