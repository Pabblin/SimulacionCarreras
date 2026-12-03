// Torre de tiempos: actualización incremental de filas (Plan §5.3)
import { el, clear, icono } from "./ui.js";
import { dorsalFmt, formatoVelocidad } from "../utils/format.js";

function estadoBadge(p) {
  switch (p.estado) {
    case "dnf":
      return el("span", { class: "badge badge-blood-soft" }, icono("wrench"), `DNF (${String(p.causa_dnf || "FALLO").toUpperCase()})`);
    case "reiniciando":
      return el("span", { class: "badge badge-acid-soft" }, icono("refresh"), `REINICIANDO (${p.reinicios || 1}/3)`);
    case "terminado":
      return el("span", { class: "badge badge-muted" }, "FINALIZADO");
    default:
      return el("span", { class: "badge badge-cyan-soft" }, "EN PISTA");
  }
}

function desgasteClase(v) {
  return v > 85 ? "fill-blood" : v > 60 ? "fill-acid" : "fill-cyan";
}

function tempClase(t) {
  return t > 95 ? "blood pulse" : t > 85 ? "acid" : "ice";
}

export function crearTorre(carreraId) {
  const tbody = el("tbody", { class: "mono" });
  const filas = new Map();

  const tabla = el(
    "table",
    { class: "data-table" },
    el(
      "thead",
      {},
      el(
        "tr",
        {},
        ...[
          ["POS", "center"], ["PILOTO / MOTO", ""], ["VELOCIDAD", ""], ["VUELTA", "center"],
          ["GAP LÍDER", ""], ["DESGASTE", ""], ["TEMP", ""], ["ESTADO", "right"],
        ].map(([t, a]) => el("th", { class: a ? `text-${a}` : "", text: t }))
      )
    ),
    tbody
  );

  const cont = el(
    "div",
    { class: "card", style: "padding:0;overflow:hidden" },
    el(
      "div",
      { class: "card", style: "border:none;border-bottom:1px solid var(--border-grid);display:flex;justify-content:space-between;align-items:center;padding:10px 12px" },
      el("span", { class: "caption", text: "// TELEMETRÍA EN VIVO // TORRE DE TIEMPOS" }),
      el("span", { class: "lbl-md cyan", text: "ACTUALIZACIÓN 10 HZ" })
    ),
    el("div", { style: "overflow-x:auto" }, tabla)
  );

  function crearFila(p) {
    const tdPos = el("td", { style: "text-align:center" });
    const tdPilo = el("td");
    const nom = el("span", { class: "ice", style: "font-weight:600;font-family:var(--font-headline)" });
    const dorsalNodo = el("span", { class: "ice", style: "font-weight:700;margin-right:8px" });
    const moto = el("div", { class: "muted", style: "font-size:10px" });
    tdPilo.append(el("div", { style: "display:flex;gap:8px;align-items:center" }, dorsalNodo, nom), moto);
    const tdVel = el("td", { class: "ice", style: "font-weight:600" });
    const tdVuelta = el("td", { style: "text-align:center;color:var(--text-muted);font-weight:700" });
    const tdGap = el("td");
    const gapNodo = el("span", { class: "muted" });
    tdGap.append(gapNodo);
    const barFill = el("span", { class: "fill-cyan", style: "width:0%" });
    const wearPct = el("span", { class: "muted", style: "font-size:11px;margin-left:8px" });
    const tdWear = el("td");
    tdWear.append(el("div", { style: "display:flex;align-items:center" }, el("div", { class: "bar" }, barFill), wearPct));
    const tdTemp = el("td", { style: "font-weight:600" });
    const tdEstado = el("td", { style: "text-align:right" });

    const tr = el("tr", {
      onClick: () => (location.href = `/pages/piloto.html?id=${encodeURIComponent(carreraId)}&dorsal=${p.dorsal}`),
    }, tdPos, tdPilo, tdVel, tdVuelta, tdGap, tdWear, tdTemp, tdEstado);

    return { tr, tdPos, dorsalNodo, nom, moto, tdVel, tdVuelta, gapNodo, barFill, wearPct, tdTemp, tdEstado };
  }

  function actualizarFila(f, p, idx) {
    const pos = p.posicion || idx + 1;
    const esLider = pos === 1;
    f.dorsalNodo.textContent = dorsalFmt(p.dorsal);
    f.nom.textContent = p.nombre || "—";
    f.moto.textContent = p.moto || "";
    f.tdPos.replaceChildren(
      el("span", { class: `pos-chip ${pos <= 3 ? "p" + pos : "muted"}`, text: String(pos) })
    );
    f.tdVel.textContent = p.estado === "dnf" ? "0.0 KM/H" : formatoVelocidad(p.velocidad);
    f.tdVuelta.textContent = String(p.vuelta ?? "-");
    f.gapNodo.textContent = p.gap_lider || (esLider ? "LEADER" : "--");
    f.gapNodo.className = esLider ? "cyan" : "muted";
    const desgaste = Math.min(100, p.desgaste || 0);
    f.barFill.style.width = `${desgaste}%`;
    f.barFill.className = desgasteClase(p.desgaste || 0);
    f.wearPct.textContent = `${Math.round(desgaste)}%`;
    const temp = Math.round(p.temperatura || 65);
    f.tdTemp.textContent = `${temp}°C`;
    f.tdTemp.className = tempClase(temp);
    f.tdEstado.replaceChildren(estadoBadge(p));
    f.tr.className = p.estado === "dnf" ? "row-dnf" : p.estado === "reiniciando" ? "row-reinicio" : "";
  }

  return {
    nodo: cont,
    actualizar(pilotos) {
      const orden = [...(pilotos || [])];
      // Reutilizar filas existentes; reconstruir solo el orden
      const vistos = new Set();
      orden.forEach((p, idx) => {
        let f = filas.get(p.dorsal);
        if (!f) {
          f = crearFila(p);
          filas.set(p.dorsal, f);
        }
        actualizarFila(f, p, idx);
        vistos.add(p.dorsal);
        tbody.appendChild(f.tr);
      });
      for (const [dorsal, f] of filas) {
        if (!vistos.has(dorsal)) {
          f.tr.remove();
          filas.delete(dorsal);
        }
      }
      // Reordenar según posiciones ya aplicadas por appendChild secuencial
      orden.forEach((p) => {
        const f = filas.get(p.dorsal);
        if (f) tbody.appendChild(f.tr);
      });
    },
    limpiar() {
      clear(tbody);
      filas.clear();
    },
  };
}
