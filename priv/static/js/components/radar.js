// Radar 2D del circuito: SVG con posición calculada desde track_pos/distancia (Plan §7.2)
import { el } from "./ui.js";
import { dorsalFmt } from "../utils/format.js";

const PISTA_PATHS = {
  "shinjuku-9": "M 80 180 C 80 80, 220 50, 400 60 C 580 70, 720 120, 720 220 C 720 320, 600 380, 480 370 C 360 360, 280 430, 180 420 C 80 410, 80 280, 80 180 Z",
  "neo-shibuya": "M 100 100 L 600 100 C 700 100, 700 200, 600 200 L 200 200 C 100 200, 100 300, 200 300 L 650 300 C 730 320, 700 420, 600 400 L 120 380 C 60 360, 60 160, 100 100 Z",
  "minato": "M 120 250 C 120 120, 300 90, 400 130 C 500 170, 520 90, 640 120 C 740 150, 720 300, 620 330 C 520 360, 470 430, 350 420 C 220 410, 160 380, 120 250 Z",
  default: "M 80 180 C 80 80, 220 50, 400 60 C 580 70, 720 120, 720 220 C 720 320, 600 380, 480 370 C 360 360, 280 430, 180 420 C 80 410, 80 280, 80 180 Z",
};

export function crearRadar(pistaId = "shinjuku-9", longitudM = 6840) {
  let pistaActual = pistaId;
  let longitudActual = longitudM;

  const svgNS = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(svgNS, "svg");
  svg.setAttribute("viewBox", "0 0 800 500");
  svg.setAttribute("class", "radar-svg");
  svg.setAttribute("role", "img");
  svg.setAttribute("aria-label", "Radar del circuito en vivo");

  const defs = document.createElementNS(svgNS, "defs");
  defs.innerHTML =
    `<filter id="glow" x="-20%" y="-20%" width="140%" height="140%">
       <feGaussianBlur stdDeviation="4" result="blur"/>
       <feComposite in="SourceGraphic" in2="blur" operator="over"/>
     </filter>`;
  svg.appendChild(defs);

  const pathGlow = document.createElementNS(svgNS, "path");
  pathGlow.setAttribute("fill", "none");
  pathGlow.setAttribute("stroke", "#00F0FF");
  pathGlow.setAttribute("stroke-width", "14");
  pathGlow.setAttribute("stroke-opacity", "0.15");
  pathGlow.setAttribute("filter", "url(#glow)");

  const pathAsphalt = document.createElementNS(svgNS, "path");
  pathAsphalt.setAttribute("fill", "none");
  pathAsphalt.setAttribute("stroke", "#1F1F25");
  pathAsphalt.setAttribute("stroke-width", "10");

  const pathGuide = document.createElementNS(svgNS, "path");
  pathGuide.setAttribute("fill", "none");
  pathGuide.setAttribute("stroke", "#242436");
  pathGuide.setAttribute("stroke-width", "2");
  pathGuide.setAttribute("stroke-dasharray", "6 6");

  const metaLine = document.createElementNS(svgNS, "line");
  metaLine.setAttribute("x1", "80");
  metaLine.setAttribute("y1", "160");
  metaLine.setAttribute("x2", "80");
  metaLine.setAttribute("y2", "200");
  metaLine.setAttribute("stroke", "#FFE600");
  metaLine.setAttribute("stroke-width", "4");

  svg.append(pathGlow, pathAsphalt, pathGuide, metaLine);

  const markersLayer = document.createElementNS(svgNS, "g");
  svg.appendChild(markersLayer);

  let pathLength = 0;

  function cambiarPista(pistaIdNuevo, longitud) {
    pistaActual = pistaIdNuevo;
    if (longitud) longitudActual = Number(longitud) || longitudActual;
    const d = PISTA_PATHS[pistaActual] || PISTA_PATHS.default;
    [pathGlow, pathAsphalt, pathGuide].forEach((p) => p.setAttribute("d", d));
    try {
      pathLength = pathAsphalt.getTotalLength();
    } catch {
      pathLength = 0;
    }
    tag.textContent = `// RADAR 2D // ${String(pistaActual).toUpperCase()}`;
  }

  const tag = el(
    "div",
    { class: "radar-tag" },
    el("span", { class: "lbl-sm cyan", text: "// RADAR 2D" }),
    el("span", { class: "h-sm ice", text: "TRAZADO EN VIVO" })
  );

  const leyenda = el(
    "div",
    { class: "radar-legend" },
    el("span", {}, el("i", { style: "background:#00F0FF" }), "EN PISTA"),
    el("span", {}, el("i", { style: "background:#FFE600" }), "REINICIANDO"),
    el("span", {}, el("i", { style: "background:#FF003C" }), "DNF")
  );

  const cont = el("div", { class: "radar-wrap cyber-grid" }, tag, leyenda, svg);

  const markers = new Map();

  function colorPiloto(p) {
    if (p.estado === "dnf") return "#FF003C";
    if (p.estado === "reiniciando") return "#FFE600";
    if (p.posicion === 1) return "#FF00AA";
    return "#00F0FF";
  }

  function actualizar(pilotos) {
    const vistos = new Set();
    for (const p of pilotos || []) {
      vistos.add(p.dorsal);
      let m = markers.get(p.dorsal);
      if (!m) {
        const g = document.createElementNS(svgNS, "g");
        const circle = document.createElementNS(svgNS, "circle");
        circle.setAttribute("r", "7");
        circle.setAttribute("stroke", "#0A0A0F");
        circle.setAttribute("stroke-width", "2");
        const label = document.createElementNS(svgNS, "text");
        label.setAttribute("fill", "#E8E8F0");
        label.setAttribute("font-size", "11");
        label.setAttribute("font-family", "JetBrains Mono, monospace");
        label.setAttribute("font-weight", "bold");
        label.textContent = dorsalFmt(p.dorsal);
        g.append(circle, label);
        markersLayer.appendChild(g);
        m = { g, circle, label };
        markers.set(p.dorsal, m);
      }

      const progreso = Math.min(1, Math.max(0, ((p.distancia || 0) % longitudActual) / longitudActual));
      let x = 80, y = 180;
      if (pathLength > 0) {
        const pt = pathAsphalt.getPointAtLength(progreso * pathLength);
        x = pt.x;
        y = pt.y;
      }
      const color = colorPiloto(p);
      m.g.setAttribute("transform", `translate(${x}, ${y})`);
      m.circle.setAttribute("fill", color);
      m.label.setAttribute("x", "11");
      m.label.setAttribute("y", "4");
      // Resaltado de líder con anillo pulsante
      m.circle.setAttribute("stroke-width", p.posicion === 1 ? "3" : "2");
    }
    for (const [dorsal, m] of markers) {
      if (!vistos.has(dorsal)) {
        m.g.remove();
        markers.delete(dorsal);
      }
    }
  }

  function limpiar() {
    markers.forEach((m) => m.g.remove());
    markers.clear();
  }

  cambiarPista(pistaId, longitudM);

  return { nodo: cont, actualizar, limpiar, cambiarPista };
}
