// Resultados: podio, clasificación y liquidación (Plan §7.5)
import { el, clear, icono } from "../components/ui.js";
import { montarShell, carreraActiva } from "../components/shell.js";
import { get, suscribir, setCarreraActiva } from "../state/store.js";
import { conectar, desconectar } from "../websocket/connection.js";
import { getResultado } from "../api/resultados.js";
import { getBoletos } from "../api/boletos.js";
import { dorsalFmt, formatoCuota, formatoDinero, formatoTiempoVuelta } from "../utils/format.js";

const FILTROS = ["todos", "puntos", "abandonos"];

function tiempoTotal(seg) {
  if (!seg || seg <= 0) return "--";
  const h = Math.floor(seg / 3600);
  const m = Math.floor((seg % 3600) / 60);
  const s = Math.floor(seg % 60);
  return `${h > 0 ? h + ":" : ""}${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
}

// Etiquetas legibles por tipo de mercado
const ETIQUETA_MERCADO = {
  ganador: "Ganador",
  podio: "Podio (Top 3)",
  vuelta_rapida: "Vuelta Rápida",
  h2h: "Duelo (H2H)",
  total_abandonos: "Total Abandonos",
};

const LABEL_DNF = { "0": "Sin abandonos (0)", "1": "Exactamente 1", "2+": "2 o más" };

function nombrePiloto(clasif, dorsal) {
  const p = clasif.find((x) => Number(x.dorsal) === Number(dorsal));
  return p ? p.nombre : `#${dorsal}`;
}

// Texto principal de una selección del boleto
function textoSeleccion(sel, clasif) {
  const tipo = sel.tipo_mercado;
  if (tipo === "total_abandonos") {
    return LABEL_DNF[String(sel.seleccion)] || `Abandonos: ${sel.seleccion}`;
  }
  if (tipo === "h2h") {
    const a = `${dorsalFmt(sel.seleccion)} ${nombrePiloto(clasif, sel.seleccion)}`;
    if (sel.rival == null) return a;
    return `${a}  vs  ${dorsalFmt(sel.rival)} ${nombrePiloto(clasif, sel.rival)}`;
  }
  return `${dorsalFmt(sel.seleccion)} ${nombrePiloto(clasif, sel.seleccion)}`;
}

// Qué pasó realmente en ese mercado (contexto para el usuario)
function resultadoOficial(sel, dato, clasif) {
  const tipo = sel.tipo_mercado;
  if (tipo === "ganador") {
    const g = clasif.find((p) => Number(p.posicion) === 1);
    return g ? `Ganó ${dorsalFmt(g.dorsal)} ${g.nombre}` : "";
  }
  if (tipo === "podio") {
    const top3 = ordenarPorPosicion(clasif).slice(0, 3);
    return top3.length ? `Podio: ${top3.map((p) => dorsalFmt(p.dorsal)).join(" · ")}` : "";
  }
  if (tipo === "vuelta_rapida") {
    const mv = dato.mejor_vuelta;
    return mv && mv.dorsal != null ? `VR: ${dorsalFmt(mv.dorsal)} ${nombrePiloto(clasif, mv.dorsal)}` : "";
  }
  if (tipo === "total_abandonos") {
    return `Abandonos reales: ${contarDnf(clasif)}`;
  }
  if (tipo === "h2h") {
    const fin = (d) => {
      const p = clasif.find((x) => Number(x.dorsal) === Number(d));
      if (!p) return "?";
      return p.estado === "dnf" ? "DNF" : `P${p.posicion}`;
    };
    return `${dorsalFmt(sel.seleccion)} ${fin(sel.seleccion)} · ${dorsalFmt(sel.rival)} ${fin(sel.rival)}`;
  }
  return "";
}

function ordenarPorPosicion(clasif) {
  return [...clasif].sort((a, b) => (a.posicion ?? 99) - (b.posicion ?? 99));
}

function contarDnf(clasif) {
  return clasif.filter((p) => p.estado === "dnf").length;
}

// Resultado de una selección: ganada | perdida | anulada
function resultadoSel(sel, boleto) {
  if (sel.resultado) return sel.resultado;
  // Respaldo para boletos antiguos sin dato por selección
  if (boleto.estado === "ganado") return "ganada";
  if (boleto.estado === "perdido") return "perdida";
  return "anulada";
}

function filaCuenta(clave, valor) {
  return el("div", { class: "fila" },
    el("span", { class: "clave", text: clave }),
    el("span", { class: "valor", text: valor }));
}

// Fila de una selección dentro del boleto, coloreada según su resultado
function filaSeleccion(sel, boleto, dato, clasif) {
  const res = resultadoSel(sel, boleto);
  const cls = res === "ganada" ? "ganada" : res === "perdida" ? "perdida" : "anulada";
  const marca = res === "ganada" ? "check" : res === "perdida" ? "x" : "minus";
  const etiqueta = res === "ganada" ? "ACIERTO" : res === "perdida" ? "FALLÓ" : "ANULADA";
  const mercado = ETIQUETA_MERCADO[sel.tipo_mercado] || sel.mercado_id || "Apuesta";
  const real = resultadoOficial(sel, dato, clasif);
  return el("div", { class: `sel-res ${cls}` },
    el("span", { class: "marca" }, icono(marca, "icon")),
    el("div", { class: "detalle" },
      el("span", { class: "mercado", text: `${mercado} · ${etiqueta}` }),
      el("span", { class: "piloto", text: textoSeleccion(sel, clasif) }),
      res === "perdida" && real ? el("span", { class: "piloto real-correcta", text: real }) : null),
    el("div", { class: "lateral" },
      el("span", { class: "cuota", text: `× ${formatoCuota(sel.cuota)}` }),
      real ? el("span", { class: "real", text: real }) : null));
}

// Apartado "cuentas claras": importe, cuota, retorno y ganancia/pérdida neta
function cuentasClaras(boleto) {
  const importe = boleto.importe || 0;
  const estado = boleto.estado;
  const cuotaTotal = boleto.cuota_total || 0;
  const retorno = estado === "ganado" ? (boleto.pago ?? 0)
    : estado === "anulado" ? (boleto.pago ?? importe)
    : estado === "perdido" ? 0
    : (boleto.posible_pago ?? 0);
  const neto = estado === "abierto" ? null : retorno - importe;

  const box = el("div", { class: "cuentas" },
    el("div", { class: "titulo", text: "// CUENTAS CLARAS" }),
    filaCuenta("Importe apostado", formatoDinero(importe)));

  if (estado !== "perdido") box.append(filaCuenta("Cuota total", `× ${formatoCuota(cuotaTotal)}`));
  box.append(filaCuenta(
    estado === "anulado" ? "Reembolso" : estado === "perdido" ? "Retorno" : "Pago (importe × cuota)",
    formatoDinero(retorno)));

  if (neto !== null) {
    const etiquetaNeto = neto > 0 ? "Ganancia neta" : neto < 0 ? "Pérdida neta" : "Ganancia neta";
    const color = neto > 0 ? "txt-exito" : neto < 0 ? "txt-fallo" : "muted";
    box.append(el("div", { class: "fila total" },
      el("span", { class: "clave", text: etiquetaNeto }),
      el("span", { class: `valor ${color}`, text: `${neto > 0 ? "+" : ""}${formatoDinero(neto)}` })));
  }
  return box;
}

// Plantilla completa de un boleto de resultado
function tarjetaBoleto(boleto, dato, clasif) {
  const sel = boleto.selecciones || [];
  const estado = boleto.estado || "abierto";
  const badgeCls = estado === "ganado" ? "badge-exito"
    : estado === "perdido" ? "badge-blood-soft"
    : estado === "anulado" ? "badge-muted" : "badge-cyan-soft";
  const badgeTxt = String(estado).toUpperCase();

  return el("div", { class: `boleto-res cut-br ${estado}` },
    el("div", { class: "boleto-res-head" },
      el("div", { style: "display:flex;gap:10px;align-items:baseline;flex-wrap:wrap" },
        el("span", { class: "boleto-res-id", text: boleto.id }),
        el("span", { class: "muted lbl-sm up", text: sel.length > 1 ? `COMBINADA ×${sel.length}` : "SIMPLE" })),
      el("span", { class: `badge ${badgeCls}`, text: badgeTxt })),
    el("div", { style: "display:flex;flex-direction:column;gap:8px" },
      ...sel.map((s) => filaSeleccion(s, boleto, dato, clasif))),
    cuentasClaras(boleto));
}

// Resumen del resultado oficial de la carrera (contexto de la liquidación)
function resumenOficial(dato, clasif) {
  const ganador = clasif.find((p) => Number(p.posicion) === 1);
  const top3 = ordenarPorPosicion(clasif).slice(0, 3);
  const mv = dato.mejor_vuelta;
  return el("div", { class: "resumen-oficial cut-tl" },
    el("div", { class: "dato" }, icono("trophy", "icon acid"),
      el("span", { class: "clave", text: "Ganador:" }),
      el("span", { class: "valor txt-exito", text: ganador ? `${dorsalFmt(ganador.dorsal)} ${ganador.nombre}` : "--" })),
    el("div", { class: "dato" },
      el("span", { class: "clave", text: "Podio:" }),
      el("span", { class: "valor", text: top3.map((p) => dorsalFmt(p.dorsal)).join(" · ") || "--" })),
    el("div", { class: "dato" }, icono("bolt", "icon cyan"),
      el("span", { class: "clave", text: "Vuelta rápida:" }),
      el("span", { class: "valor", text: mv && mv.dorsal != null ? `${dorsalFmt(mv.dorsal)} ${nombrePiloto(clasif, mv.dorsal)}` : "--" })),
    el("div", { class: "dato" }, icono("skull", "icon blood"),
      el("span", { class: "clave", text: "Abandonos:" }),
      el("span", { class: "valor", text: String(contarDnf(clasif)) })));
}

export async function initResultado() {
  const main = montarShell("resultado");
  const id = carreraActiva();
  if (!id) {
    main.append(el("div", { class: "empty", text: "No hay carrera seleccionada." }));
    return;
  }

  setCarreraActiva(id);
  conectar(id);
  window.addEventListener("pagehide", desconectar);

  const cuerpo = el("div", { style: "display:flex;flex-direction:column;gap:16px" });
  main.append(cuerpo);

  let resultado = get().carrera.resultadoFinal;
  let filtro = "todos";
  let boletos = [];
  let error = null;

  try {
    resultado = await getResultado(id);
  } catch (err) {
    error = err.message;
  }

  const token = get().jugador?.token;
  if (token) {
    try {
      boletos = (await getBoletos(token)).filter((b) => b.carrera_id === id);
    } catch { /* opcional */ }
  }

  function render() {
    const dato = resultado || get().carrera.resultadoFinal;
    clear(cuerpo);

    cuerpo.append(
      el("div", { style: "display:flex;justify-content:space-between;align-items:flex-end;flex-wrap:wrap;gap:12px" },
        el("div", {},
          el("div", { class: "caption", text: `// INFORME OFICIAL // CARRERA #${String(id).slice(0, 12)}` }),
          el("h2", { class: "h-md ice", style: "display:flex;gap:8px;align-items:center" },
            icono("trophy", "icon-lg acid"), "RESULTADOS")),
        el("div", { style: "display:flex;gap:8px" },
          el("button", { class: "btn btn-ghost", disabled: !dato }, icono("download"), "INFORME (JSON)"),
          el("button", { class: "btn btn-ghost", disabled: !dato }, icono("download"), "CSV"),
          el("a", { class: "btn btn-cyan", href: "/index.html" }, "PRÓXIMA CARRERA")))
    );

    cuerpo.children[0].children[1].children[0].addEventListener("click", () => descargar("json", dato));
    cuerpo.children[0].children[1].children[1].addEventListener("click", () => descargar("csv", dato));

    if (error && !dato) {
      cuerpo.append(el("div", { class: "alert alert-error" }, icono("alert"), error));
    }

    if (!dato) {
      cuerpo.append(el("div", { class: "empty", text: "ESPERANDO BANDERA A CUADROS..." }));
      return;
    }

    const clasif = dato.clasificacion || dato.pilotos || [];

    // Podio
    if (clasif.length >= 3) {
      cuerpo.append(el("div", { class: "grid-3" },
        ...ordenarPorPosicion(clasif).slice(0, 3).map((p, i) =>
          el("div", { class: `podio-card ${i === 0 ? "p1" : i === 1 ? "p2" : ""} cut-br` },
            el("div", { class: "h-lg ice", text: String(i + 1) }),
            el("h3", { class: "h-sm ice", style: "margin-top:4px", text: `${dorsalFmt(p.dorsal)} ${p.nombre}` }),
            el("div", { class: "muted body-sm mono", text: p.moto || p.equipo || "" }),
            el("div", { class: "cyan body-sm mono", style: "margin-top:8px" },
              p.tiempo_total ? tiempoTotal(p.tiempo_total) :
              p.mejor_vuelta ? `MEJOR: ${formatoTiempoVuelta(p.mejor_vuelta)}` : "")))
      ));
    }

    // Clasificación con filtros locales
    const tablaBox = el("div", { class: "card", style: "padding:0;overflow:hidden" });
    const tabs = el("div", { class: "tabs" },
      ...FILTROS.map((f) => el("button", {
        text: f.toUpperCase(),
        "aria-selected": String(f === filtro),
        onClick: () => { filtro = f; render(); },
      })));
    const tbody = el("tbody");

    const visibles = clasif.filter((p) => {
      if (filtro === "abandonos") return p.estado === "dnf";
      if (filtro === "puntos") return p.estado !== "dnf";
      return true;
    });

    visibles.forEach((p, i) => {
      tbody.append(el("tr", {
        class: p.estado === "dnf" ? "row-dnf" : "",
        onClick: () => (location.href = `/pages/piloto.html?id=${encodeURIComponent(id)}&dorsal=${p.dorsal}`),
      },
        el("td", { style: "font-weight:700", text: String(filtro === "abandonos" ? i + 1 : (p.posicion || i + 1)) }),
        el("td", { text: `${dorsalFmt(p.dorsal)} ${p.nombre}` }),
        el("td", { class: "muted", text: String(p.vuelta ?? "-") }),
        el("td", { class: "muted", text: p.mejor_vuelta ? formatoTiempoVuelta(p.mejor_vuelta) : "--" }),
        el("td", { class: "cyan", style: "font-weight:700", text: String(p.puntos ?? 0) }),
        el("td", { style: "text-align:right" },
          p.estado === "dnf"
            ? el("span", { class: "blood", style: "font-weight:700", text: "DNF" })
            : el("span", { class: "ice", text: "F.CO" }))));
    });

    cuerpo.append(el("div", { class: "caption", text: "// ORDEN DE LLEGADA Y ESTADISTICAS" }));
    tablaBox.append(tabs,
      el("div", { style: "overflow-x:auto" },
        el("table", { class: "data-table" },
          el("thead", {}, el("tr", {},
            ...["POS", "PILOTO", "VUELTAS", "MEJOR", "PUNTOS", "ESTADO"].map((t, i) =>
              el("th", { style: i === 5 ? "text-align:right" : "", text: t })))),
          tbody)));
    cuerpo.append(tablaBox);

    // Liquidación: balance neto (ganancia/pérdida real tras devolver el importe)
    const netoTotal = boletos.reduce((acc, b) => {
      if (b.estado === "ganado") return acc + ((b.pago ?? 0) - (b.importe || 0));
      if (b.estado === "perdido") return acc - (b.importe || 0);
      return acc; // anulado (reembolso) y abierto no mueven el neto
    }, 0);

    const liq = el("div", { class: "card cut-tl", style: "display:flex;flex-direction:column;gap:14px" },
      el("div", { style: "display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap;border-bottom:1px solid var(--border-grid);padding-bottom:12px" },
        el("h3", { class: "panel-title", style: "display:flex;gap:8px;align-items:center" },
          icono("wallet", "icon magenta"), "LIQUIDACIÓN DE APUESTAS"),
        boletos.length
          ? el("div", { style: "display:flex;flex-direction:column;align-items:flex-end;gap:2px" },
              el("span", { class: "muted lbl-sm up", text: "Balance neto" }),
              el("span", { class: netoTotal >= 0 ? "txt-exito" : "txt-fallo", style: "font-family:var(--font-mono);font-weight:700;font-size:18px" },
                `${netoTotal >= 0 ? "+" : ""}${formatoDinero(netoTotal)}`))
          : null));

    if (boletos.length === 0) {
      liq.append(el("div", { class: "muted body-sm mono", style: "text-align:center;padding:20px" }, "Sin boletos en esta carrera."));
    } else {
      liq.append(resumenOficial(dato, clasif));
      boletos.forEach((b) => liq.append(tarjetaBoleto(b, dato, clasif)));
    }
    cuerpo.append(liq);
  }

  function descargar(formato, dato) {
    if (!dato) return;
    let contenido, mime, ext;
    if (formato === "csv") {
      const filas = (dato.clasificacion || []).map((p) =>
        [p.posicion ?? "", p.dorsal, p.nombre, p.vuelta ?? "", p.mejor_vuelta ?? "", p.puntos ?? 0, p.estado].join(","));
      contenido = "pos,dorsal,nombre,vuelta,mejor_vuelta,puntos,estado\n" + filas.join("\n");
      mime = "text/csv";
      ext = "csv";
    } else {
      contenido = JSON.stringify(dato, null, 2);
      mime = "application/json";
      ext = "json";
    }
    const blob = new Blob([contenido], { type: mime });
    const url = URL.createObjectURL(blob);
    const a = el("a", { href: url, download: `neogp_resultado_${id}.${ext}` });
    document.body.append(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
  }

  suscribir(render);
  render();
}
