// Detalle de piloto: telemetría en vivo, solo datos reales del backend (Plan §7.4)
import { el, clear, icono } from "../components/ui.js";
import { montarShell, carreraActiva } from "../components/shell.js";
import { get, suscribir, setCarreraActiva } from "../state/store.js";
import { conectar, desconectar } from "../websocket/connection.js";
import { getPiloto } from "../api/carreras.js";
import { dorsalFmt, formatoCuota, formatoTiempoVuelta, formatoVelocidad } from "../utils/format.js";

// Telemetría extendida (rpm, kers, frenos_temp, estres) la expone fisica.erl
const FLAG_TELEMETRIA_EXTENDIDA = true;

function medidor(etiqueta, valor, porcentaje, clsBar, icon) {
  const bar = typeof porcentaje === "number"
    ? el("div", { class: "bar", style: "width:100%;margin-top:8px" },
        el("span", { class: clsBar, style: `width:${Math.min(100, Math.max(0, porcentaje))}%` }))
    : null;
  return el("div", { class: "medidor" },
    el("div", { style: "display:flex;justify-content:space-between;align-items:center" },
      el("span", { class: "caption", style: "display:flex;gap:6px;align-items:center" }, icon, etiqueta),
      el("span", { class: "valor", text: valor })),
    bar);
}

const ESTADO_LABEL = {
  en_pista: ["EN PISTA", "badge-cyan"],
  reiniciando: ["REINICIANDO", "badge-acid"],
  dnf: ["DNF", "badge-blood"],
  terminado: ["FINALIZADO", "badge-ice"],
};

export function initPiloto() {
  const main = montarShell("piloto");
  const params = new URLSearchParams(location.search);
  const id = params.get("id") || carreraActiva();
  let dorsal = parseInt(params.get("dorsal"), 10);
  const piloto = el("div", { style: "display:flex;flex-direction:column;gap:16px" });
  main.append(piloto);

  if (!id || isNaN(dorsal)) {
    setCarreraActiva(id || "live");
    piloto.append(el("div", { class: "empty", text: "Dorsal o carrera no válidos." }));
    return;
  }

  setCarreraActiva(id);
  conectar(id);
  window.addEventListener("pagehide", desconectar);

  function cambiar(d) {
    dorsal = d;
    history.replaceState(null, "", `?id=${encodeURIComponent(id)}&dorsal=${d}`);
    render();
  }

  function render() {
    const enStore = get().carrera.pilotos.find((p) => p.dorsal === dorsal);
    const datos = enStore || get()._pilotoRest;
    const todos = get().carrera.pilotos;
    clear(piloto);

    if (!datos) {
      piloto.append(el("div", { class: "loading", text: "SINCRONIZANDO TELEMETRÍA DEL PILOTO..." }));
      getPiloto(id, dorsal).then((res) => { get()._pilotoRest = res; render(); }).catch(() => {});
      return;
    }

    const [badgeTxt, badgeCls] = ESTADO_LABEL[datos.estado] || [String(datos.estado).toUpperCase(), "badge-muted"];
    const vel = typeof datos.velocidad === "number" ? datos.velocidad : 0;
    const vmax = Number(datos.vmax) || 400;

    piloto.append(
      el("div", { style: "display:flex;justify-content:space-between;align-items:flex-start;flex-wrap:wrap;gap:12px" },
        el("div", { style: "display:flex;gap:12px;align-items:center" },
          el("a", { class: "btn btn-ghost", href: `/pages/carrera.html?id=${encodeURIComponent(id)}`, "aria-label": "Volver" }, icono("back")),
          el("div", {},
            el("div", { class: "caption", text: `// TELEMETRÍA DE UNIDAD // #${String(id).slice(0, 12)}` }),
            el("h2", { class: "h-md ice", text: `${dorsalFmt(dorsal)} ${datos.nombre || "—"}` }))),
        el("select", { class: "select", style: "width:auto;min-width:220px", "aria-label": "Seleccionar piloto",
          onChange: (ev) => cambiar(parseInt(ev.target.value, 10)) },
          ...(todos.length > 0 ? todos : [datos]).map((p) =>
            el("option", { value: p.dorsal, text: `${dorsalFmt(p.dorsal)} · ${p.nombre}`, selected: p.dorsal === dorsal })))),

      el("div", { style: "display:flex;gap:10px;flex-wrap:wrap" },
        el("span", { class: "card-elevated lbl-md ice", style: "padding:6px 12px" }, "POS ", el("b", { class: "cyan", text: String(datos.posicion || "--") })),
        el("span", { class: "card-elevated lbl-md ice", style: "padding:6px 12px" }, "VUELTA ", el("b", { text: String(datos.vuelta ?? "-") })),
        el("span", { class: "card-elevated lbl-md ice", style: "padding:6px 12px" }, "GAP ", el("b", { text: datos.gap_lider || "--" })),
        el("span", { class: `badge ${badgeCls}`, text: badgeTxt }),
        datos.estado === "dnf" && datos.causa_dnf && datos.causa_dnf !== "undefined"
          ? el("span", { class: "badge badge-blood-soft", text: `CAUSA: ${String(datos.causa_dnf).toUpperCase()}` })
          : null),

      el("div", { class: "grid-4" },
        medidor("VELOCIDAD", formatoVelocidad(vel), (vel / vmax) * 100, "fill-cyan", icono("gauge")),
        medidor("DESGASTE", `${Math.round(datos.desgaste || 0)}%`, datos.desgaste || 0,
          (datos.desgaste || 0) > 85 ? "fill-blood" : (datos.desgaste || 0) > 60 ? "fill-acid" : "fill-cyan", icono("battery")),
        medidor("TEMPERATURA", `${Math.round(datos.temperatura || 65)}°C`, (datos.temperatura || 65) / 1.2,
          (datos.temperatura || 65) > 95 ? "fill-blood" : (datos.temperatura || 65) > 85 ? "fill-acid" : "fill-cyan", icono("thermo")),
        medidor("MEJOR VUELTA", formatoTiempoVuelta(datos.mejor_vuelta), null, "", icono("zap"))),

      // Apuestas sobre este piloto (cuota directo desde mercados)
      el("div", { class: "card", style: "display:flex;flex-direction:column;gap:12px" },
        el("h3", { class: "panel-title", text: "CUOTAS DE ESTE PILOTO" }),
        el("div", { style: "display:flex;gap:10px;flex-wrap:wrap" },
          ...["ganador", "podio", "vuelta_rapida"].map((tipo) => {
            const m = get().bookie.mercados.find((x) => x.tipo === tipo);
            const sel = m && (m.selecciones || []).find((s) => Number(s.seleccion) === dorsal);
            if (!m || !sel) return el("span", { class: "badge badge-muted", text: `${tipo.toUpperCase()} —` });
            return el("a", { class: "badge badge-cyan-soft", style: "text-decoration:none",
              href: `/pages/bookie.html?id=${encodeURIComponent(id)}&mercado=${encodeURIComponent(m.id)}&sel=${encodeURIComponent(sel.id)}`,
              text: `${tipo.toUpperCase()} ${formatoCuota(sel.cuota)}` });
          }))),

      FLAG_TELEMETRIA_EXTENDIDA && el("div", { class: "grid-3" },
        medidor("RPM", `${Math.round(datos.rpm || 0)}`, (datos.rpm || 0) / 200, "fill-cyan", icono("cpu")),
        medidor("KERS", `${Math.round(datos.kers || 0)}%`, datos.kers || 0, "fill-acid", icono("bolt")),
        medidor("TEMP. FRENOS", `${Math.round(datos.frenos_temp || 0)}°C`, (datos.frenos_temp || 0) / 2, "fill-blood", icono("wrench")))
    );
  }

  suscribir(render);
  render();
}
