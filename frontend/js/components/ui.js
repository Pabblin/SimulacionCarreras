// Creación segura de nodos DOM: nunca innerHTML con datos externos (Plan §3.3)

export function el(tag, attrs = {}, ...hijos) {
  const nodo = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (v === undefined || v === null || v === false) continue;
    if (k === "class") nodo.className = v;
    else if (k === "text") nodo.textContent = v;
    else if (k.startsWith("on") && typeof v === "function") {
      nodo.addEventListener(k.slice(2).toLowerCase(), v);
    } else if (k === "dataset") Object.assign(nodo.dataset, v);
    else nodo.setAttribute(k, v === true ? "" : String(v));
  }
  for (const h of hijos.flat()) {
    if (h === undefined || h === null || h === false) continue;
    nodo.appendChild(typeof h === "string" || typeof h === "number"
      ? document.createTextNode(String(h))
      : h);
  }
  return nodo;
}

export function clear(nodo) {
  while (nodo.firstChild) nodo.removeChild(nodo.firstChild);
}

// Iconos SVG locales (sin Material Symbols ni CDNs)
const ICONOS = {
  wallet: "M3 7h13a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7zm0 0V5a2 2 0 0 1 2-2h9v4M16 13h.01",
  timer: "M12 9v4m0 3h.01M9 2h6M12 20a8 8 0 1 0 0-16 8 8 0 0 0 0 16z",
  bolt: "M13 2 3 14h7l-1 8 10-12h-7l1-8z",
  radar: "M12 12m-1 0a1 1 0 1 0 2 0 1 1 0 1 0-2 0M4.9 19.1A10 10 0 1 1 19.1 4.9M7.8 16.2a6 6 0 1 1 8.4-8.4M12 12l7-7",
  info: "M12 16v-4m0-4h.01M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z",
  ticket: "M3 9a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v1a2 2 0 0 0 0 4v1a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-1a2 2 0 0 0 0-4V9zm10-2v10",
  check: "M20 6 9 17l-5-5",
  x: "M18 6 6 18M6 6l12 12",
  alert: "M12 9v4m0 4h.01M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0z",
  flag: "M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1zM4 22v-7",
  zap: "M13 2 3 14h7l-1 8 10-12h-7l1-8z",
  radio: "M4.9 19.1A10 10 0 0 1 4.9 4.9M7.8 16.2a6 6 0 0 1 0-8.4M16.2 7.8a6 6 0 0 1 0 8.4M19.1 4.9a10 10 0 0 1 0 14.2M12 12h.01",
  play: "M5 3l14 9-14 9V3z",
  back: "M19 12H5m7-7-7 7 7 7",
  refresh: "M21 12a9 9 0 1 1-3-6.7M21 3v6h-6",
  users: "M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8zm14 10v-2a4 4 0 0 0-3-3.9M16 3.1a4 4 0 0 1 0 7.8",
  trophy: "M6 9a6 6 0 0 0 12 0V3H6v6zM6 9H4a2 2 0 0 1-2-2v0a3 3 0 0 1 3-3h1m12 5h2a2 2 0 0 0 2-2v0a3 3 0 0 0-3-3h-1M9 21h6m-3-6v6",
  skull: "M12 2a8 8 0 0 0-8 8v4l2 2v3a2 2 0 0 0 2 2h8a2 2 0 0 0 2-2v-3l2-2v-4a8 8 0 0 0-8-8zM9 12h.01M15 12h.01",
  cpu: "M9 2v2m6-2v2m-6 14v2m6-2v2M2 9h2m-2 6h2m14-6h2m-2 6h2M6 6h12v12H6zM9 9h6v6H9z",
  terminal: "M4 17l6-6-6-6m12 14h4",
  download: "M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4M7 10l5 5 5-5M12 15V3",
  map: "M12 22s-8-4.5-8-11.8A8 8 0 0 1 12 2a8 8 0 0 1 8 8.2c0 7.3-8 11.8-8 11.8zm0-9a3 3 0 1 0 0-6 3 3 0 0 0 0 6z",
  gauge: "M12 16a4 4 0 1 0 0-8 4 4 0 0 0 0 8zm0-4 4-4M2 12a10 10 0 1 1 20 0",
  thermo: "M14 14.8V4a2 2 0 0 0-4 0v10.8a4 4 0 1 0 4 0z",
  battery: "M5 7h12a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V9a2 2 0 0 1 2-2zm16 4v2",
  wrench: "M14.7 6.3a4 4 0 0 0-5.7 5.2L3 17.6V21h3.4l6.1-6a4 4 0 0 0 5.2-5.7l-2.9 2.9-2.1-2.1 2-3.8z",
  lock: "M5 11h14a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2zm2 0V7a5 5 0 0 1 10 0v4",
  plus: "M12 5v14M5 12h14",
  trash: "M3 6h18M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2m3 0v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6",
  up: "M23 6l-9.5 9.5-5-5L1 18M17 6h6v6",
  down: "M23 18l-9.5-9.5-5 5L1 6M17 18h6v-6",
  minus: "M5 12h14",
  calendar: "M8 2v4m8-4v4M3 10h18M5 4h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z",
  circle: "M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z",
  arrowUp: "M7 17L17 7M7 7h10v10",
};

export function icono(nombre, cls = "icon") {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  svg.setAttribute("class", cls);
  svg.setAttribute("aria-hidden", "true");
  const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
  path.setAttribute("d", ICONOS[nombre] || ICONOS.circle);
  svg.appendChild(path);
  return svg;
}

// Toast global
let toastLayer = null;

export function mostrarToast(mensaje, tipo = "", duracionMs = 5000) {
  if (!toastLayer) {
    toastLayer = el("div", { class: "toast-layer", role: "status", "aria-live": "polite" });
    document.body.appendChild(toastLayer);
  }
  const t = el("div", { class: `toast ${tipo}` }, el("span", { class: "dot" }), mensaje);
  toastLayer.appendChild(t);
  setTimeout(() => t.remove(), duracionMs);
}
