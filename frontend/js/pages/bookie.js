// Tablón de apuestas: selector de carreras activas + mercados + boleto.
// PROGRAMADA -> apostar + botón INICIAR (-> EN VIVO). EN CURSO -> apostar en vivo.
// TERMINADA -> cerrar apuestas y enlazar a resultados.
import { el, clear, icono, mostrarToast } from "../components/ui.js";
import { montarShell } from "../components/shell.js";
import { crearBoleto } from "../components/boleto.js";
import { get, suscribir, setCarreraActiva, agregarSeleccion,
  actualizarMercados, limpiarMercados } from "../state/store.js";
import { conectar, desconectar } from "../websocket/connection.js";
import { getMercados } from "../api/boletos.js";
import { getCarreras, forzarSalida } from "../api/carreras.js";
import { inicializarJugador } from "../state/jugador.js";
import { formatoCuota } from "../utils/format.js";
import { infoEstado, urlPara } from "../utils/estado.js";

const BADGE_MERCADO = { abierto: "badge-cyan-soft", suspendido: "badge-acid-soft", cerrado: "badge-blood-soft" };

function tendenciaIcono(t) {
  if (t === "up") return el("span", { class: "cyan" }, icono("up"));
  if (t === "down") return el("span", { class: "blood" }, icono("down"));
  return el("span", { class: "muted" }, icono("minus"));
}

// Referencias DOM vivas (evitan querySelector frágiles)
let selector, estadoBadge, acciones, alertaBox, grid, boletoHost;
let carrerasCache = [];
let carreraActual = "";
let estadoCarrera = "parrilla";
let iniciando = false;
let boletoObj = null;

export async function initBookie() {
  const main = montarShell("bookie");
  const params = new URLSearchParams(location.search);

  selector = el("select", { class: "select", style: "min-width:0;flex:1 1 200px;max-width:360px", "aria-label": "Carrera" });
  estadoBadge = el("span", { class: "badge" });
  acciones = el("div", { style: "display:flex;gap:8px;flex-wrap:wrap" });
  alertaBox = el("div", {});
  grid = el("div", { class: "grid-2 split-2", style: "gap:16px" });
  boletoHost = el("div", { style: "display:flex;flex-direction:column;gap:16px" });

  main.append(
    el("div", {},
      el("div", { class: "caption", text: "// TABLÓN DE APUESTAS // MERCADOS CLANDESTINOS" }),
      el("h2", { class: "h-md ice", style: "margin:4px 0 0", text: "BOOKIE" })),
    el("div", { class: "card", style: "display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap" },
      el("div", { style: "display:flex;gap:10px;align-items:center;flex-wrap:wrap" },
        el("span", { class: "caption", text: "CARRERA:" }), selector, estadoBadge),
      acciones),
    alertaBox,
    el("div", { class: "grid-2 split-8-4" }, grid, boletoHost)
  );

  const toggle = el("button", { class: "btn btn-magenta boleto-toggle-movil",
    style: "position:fixed;bottom:70px;right:16px;z-index:41;padding:12px 18px" }, icono("ticket"), "BOLETO");
  toggle.addEventListener("click", () => document.getElementById("boleto-panel")?.classList.toggle("abierto"));
  main.append(toggle);

  selector.addEventListener("change", () => elegirCarrera(selector.value));

  try {
    carrerasCache = (await getCarreras()).carreras || [];
  } catch (err) {
    alertaBox.append(el("div", { class: "alert alert-error" }, icono("alert"), err.message));
    return;
  }

  if (carrerasCache.length === 0) {
    selector.append(el("option", { value: "", text: "— SIN CARRERAS —" }));
    alertaBox.append(el("div", { class: "alert alert-warn" }, icono("info"),
      "No hay carreras activas. Crea una desde el tablero para abrir su tablón de apuestas."));
    return;
  }

  const orden = { programada: 0, en_curso: 1, terminada: 2 };
  carrerasCache.sort((a, b) => (orden[infoEstado(a.estado).clave] ?? 3) - (orden[infoEstado(b.estado).clave] ?? 3));
  clear(selector);
  carrerasCache.forEach((c) => {
    selector.append(el("option", { value: c.id,
      text: `#${c.id} · ${String(c.pista).toUpperCase()}` }));
  });

  await inicializarJugador();

  const pid = params.get("id");
  const inicial = (pid && carrerasCache.some((c) => c.id === pid))
    ? pid
    : (carrerasCache.find((c) => infoEstado(c.estado).clave === "programada")?.id
        || carrerasCache.find((c) => infoEstado(c.estado).clave === "en_curso")?.id
        || carrerasCache[0].id);
  selector.value = inicial;
  elegirCarrera(inicial);

  suscribir(pintarMercados);
}

function elegirCarrera(id) {
  if (!id) return;
  if (carreraActual && carreraActual !== id) desconectar();
  carreraActual = id;
  const c = carrerasCache.find((x) => x.id === id);
  estadoCarrera = c ? c.estado : "parrilla";

  limpiarMercados();
  setCarreraActiva(id);
  conectar(id);

  // Recrear el panel de boleto para esta carrera
  clear(boletoHost);
  boletoObj = crearBoleto(id);
  boletoHost.append(boletoObj.nodo);

  pintarEstado();
  cargarMercados();
}

function pintarEstado() {
  const info = infoEstado(estadoCarrera);
  estadoBadge.className = `badge ${info.badge}`;
  estadoBadge.textContent = info.etiqueta;

  clear(acciones);
  if (info.clave === "programada") {
    const btn = el("button", { class: "btn btn-acid", disabled: iniciando },
      icono("play", "icon"), iniciando ? "LARGANDO..." : "INICIAR CARRERA");
    btn.addEventListener("click", iniciar);
    acciones.append(btn);
  } else if (info.clave === "en_curso") {
    acciones.append(el("a", { class: "btn btn-cyan", href: urlPara("live", carreraActual) }, "VER EN VIVO"));
  } else if (info.clave === "terminada") {
    acciones.append(el("a", { class: "btn btn-magenta", href: urlPara("resultado", carreraActual) }, "VER RESULTADOS"));
  }

  clear(alertaBox);
  if (info.clave === "terminada") {
    alertaBox.append(el("div", { class: "alert alert-warn" }, icono("lock"),
      "Carrera finalizada: apuestas cerradas. Consulta la liquidación en Resultados."));
  } else if (info.clave === "programada") {
    alertaBox.append(el("div", { class: "alert alert-ok" }, icono("info"),
      "Puedes apostar ahora. Inicia la carrera cuando estés listo; el mercado se cierra a la largada."));
  }
}

async function iniciar() {
  iniciando = true;
  pintarEstado();
  try {
    await forzarSalida(carreraActual);
    mostrarToast("Carrera iniciada · yendo a EN VIVO", "ok", 1500);
    setTimeout(() => { location.href = urlPara("live", carreraActual); }, 900);
  } catch (err) {
    mostrarToast(err.message || "No se pudo iniciar", "error");
    iniciando = false;
    pintarEstado();
  }
}

async function cargarMercados() {
  try {
    const m = await getMercados(carreraActual);
    actualizarMercados(m.mercados || []);
  } catch (err) {
    clear(grid);
    grid.append(el("div", { class: "empty", style: "grid-column:1/-1",
      text: err.status === 404 ? "Mercados aún no publicados para esta carrera" : err.message }));
  }
  pintarMercados();
}

function pintarMercados() {
  if (!grid) return;
  const mercados = get().bookie.mercados;
  const info = infoEstado(estadoCarrera);
  const sellable = info.clave !== "terminada";
  const selKeys = new Set(get().bookie.selecciones.map((s) => `${s.mercado_id}|${s.seleccion}`));

  if (mercados.length === 0) return; // no pisar el mensaje de error/vacío si aún no hay datos
  clear(grid);
  mercados.forEach((m) => {
    const cerrado = !sellable || m.estado !== "abierto";
    const cuerpo = el("div", { style: "display:flex;flex-direction:column;gap:6px;margin-top:10px" });
    (m.selecciones || []).forEach((sel) => {
      const activo = selKeys.has(`${m.id}|${sel.seleccion}`);
      const btn = el("button", { class: `odds-btn ${activo ? "activo" : ""}`,
        disabled: cerrado || sel.suspendida, "aria-pressed": String(activo) },
        tendenciaIcono(sel.tendencia), el("span", { class: "cuota", text: formatoCuota(sel.cuota) }));
      if (!cerrado && !sel.suspendida) btn.addEventListener("click", () => agregarSeleccion(m, sel));
      cuerpo.append(el("div", { class: "sel-row" },
        el("span", { class: "nombre" }, sel.nombre,
          activo ? el("span", { class: "magenta lbl-sm", style: "margin-left:8px", text: "EN BOLETO" }) : null),
        btn));
    });
    grid.append(el("div", { class: "mercado-card cut-br" },
      el("div", { class: "mercado-head" },
        el("span", { class: "panel-title", style: "display:flex;gap:8px;align-items:center;min-width:0" },
          m.estado !== "abierto" ? icono("lock", "icon blood") : null,
          el("span", { style: "overflow:hidden;text-overflow:ellipsis;white-space:nowrap", text: m.nombre })),
        el("span", { class: `badge ${BADGE_MERCADO[m.estado] || "badge-muted"}`, text: String(m.estado).toUpperCase() })),
      cuerpo));
  });
}
