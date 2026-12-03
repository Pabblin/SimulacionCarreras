// Operador: supervisión e inyección de caos. Protegido por token admin en memoria.
// El token NO se incrusta en archivos públicos ni se persiste (Plan §7.6, §11, §13).
import { el, clear, icono, mostrarToast } from "../components/ui.js";
import { montarShell } from "../components/shell.js";
import { setCarreraActiva } from "../state/store.js";
import { getCarreras, getProcesos } from "../api/carreras.js";
import { inyectarCaos, inyectarEvento } from "../api/operador.js";

const KILLS = [
  { accion: "kill_piloto", label: "MATAR PROCESO PILOTO", necesitaDorsal: true },
  { accion: "kill_fsm", label: "MATAR FSM DE CARRERA" },
  { accion: "kill_pista", label: "MATAR PROCESO PISTA" },
  { accion: "kill_eventos", label: "MATAR PROCESO EVENTOS" },
  { accion: "kill_cuotas", label: "MATAR PROCESO CUOTAS" },
];

const EVENTOS = [
  { tipo: "bandera_amarilla", label: "BANDERA AMARILLA" },
  { tipo: "aceite", label: "ACEITE EN PISTA" },
  { tipo: "lluvia", label: "LLUVIA" },
  { tipo: "lluvia_acida", label: "LLUVIA ÁCIDA" },
];

export function initOperador() {
  const main = montarShell("operador");
  const logs = [];
  let adminToken = "";
  let pendiente = null;

  function log(linea) {
    logs.unshift(`[${new Date().toLocaleTimeString("es-ES")}] ${linea}`);
    if (logs.length > 80) logs.pop();
    renderLog();
  }

  const selectCarrera = el("select", { class: "select", "aria-label": "Carrera objetivo" });
  const inpDorsal = el("input", { class: "input", type: "number", min: "1", max: "99", value: "7", "aria-label": "Dorsal objetivo" });
  const inpToken = el("input", { class: "input", type: "password", placeholder: "TOKEN DE ADMINISTRADOR", "aria-label": "Token admin" });
  inpToken.addEventListener("input", () => { adminToken = inpToken.value; });

  const gridProcesos = el("div", { class: "card", style: "display:flex;flex-direction:column;gap:8px" });
  const terminal = el("div", { class: "terminal" });

  function renderLog() {
    clear(terminal);
    if (logs.length === 0) {
      terminal.append(el("p", { class: "muted", text: "Esperando órdenes del operador..." }));
      return;
    }
    logs.forEach((l) => terminal.append(el("p", { text: "> " + l })));
  }
  renderLog();

  async function refrescarProcesos() {
    const id = selectCarrera.value;
    if (!id || !adminToken) return;
    try {
      const p = await getProcesos(id, adminToken);
      clear(gridProcesos);
      gridProcesos.append(el("h3", { class: "panel-title", text: "SUPERVISIÓN OTP" }),
        ...[["ESTRATEGIA SUP.", p.estrategia, "cyan"], ["LÍMITE REINICIOS", p.max_restarts, "ice"],
          ["FSM", p.fsm, "ice"], ["PISTA", p.pista, "ice"], ["CUOTAS", p.cuotas, "ice"]].map(([k, v, c]) =>
          el("div", { style: "display:flex;justify-content:space-between;font-family:var(--font-mono);font-size:12px" },
            el("span", { class: "muted", text: k }), el("span", { class: c, style: "overflow:hidden;text-overflow:ellipsis;max-width:55%", text: v || "—" }))),
        el("div", { style: "font-family:var(--font-mono);font-size:12px" },
          el("span", { class: "muted", text: "PILOTOS VIVOS: " }), el("b", { class: "ice", text: String(p.pilotos?.length ?? 0) })),
        ...(p.pilotos || []).map((pp) =>
          el("div", { style: "display:flex;justify-content:space-between;font-family:var(--font-mono);font-size:11px;padding:4px 8px;background:var(--surface-elevated)" },
            el("span", { class: "muted", text: `#${pp.dorsal ?? "?"} · ${String(pp.estado || "en_pista").toUpperCase()}` }),
            el("span", { class: "cyan", text: `${pp.reinicios ?? 0} RETRY` })));
    } catch (err) {
      if (err.status === 401) mostrarToast("Token de administrador inválido", "error");
    }
  }

  async function ejecutar(fn, descripcion) {
    if (pendiente !== descripcion) {
      pendiente = descripcion;
      mostrarToast(`Confirma la acción: ${descripcion}`, "", 4000);
      setTimeout(() => { pendiente = null; }, 4000);
      return;
    }
    pendiente = null;
    try {
      await fn();
      log(descripcion);
      refrescarProcesos();
    } catch (err) {
      mostrarToast(err.message || "Acción rechazada", "error");
      log(`ERROR ${descripcion}: ${err.message}`);
    }
  }

  main.append(
    el("div", {},
      el("div", { class: "caption", text: "// CANAL OPERADOR // ACCESO RESTRINGIDO" }),
      el("h2", { class: "h-md ice", style: "display:flex;gap:8px;align-items:center" }, icono("skull", "icon-lg blood"), "INYECTOR DE CAOS"),
      el("p", { class: "blood body-sm mono", style: "margin-top:4px" }, "⚠ MODO CAOS ACTIVO: las acciones afectan a la carrera en curso.")),
    el("div", { class: "grid-2 split-2" },
      el("div", { class: "card", style: "display:flex;flex-direction:column;gap:14px" },
        el("h3", { class: "panel-title", style: "display:flex;gap:8px" }, icono("cpu", "icon blood"), "FALLOS DE PROCESO"),
        el("div", { class: "grid-2 split-2" },
          el("div", { class: "field" }, el("label", { text: "CARRERA" }), selectCarrera),
          el("div", { class: "field" }, el("label", { text: "DORSAL OBJETIVO" }), inpDorsal)),
        el("div", { class: "field" }, el("label", { text: "TOKEN ADMIN (memoria, no se guarda)" }), inpToken),
        ...KILLS.map((k) => el("button", {
          class: "btn btn-blood",
          text: k.label,
          onClick: () => ejecutar(() =>
            inyectarCaos(selectCarrera.value, k.accion,
              k.necesitaDorsal ? parseInt(inpDorsal.value, 10) : undefined, adminToken)
              .then(() => log(`${k.accion} → ${selectCarrera.value}`)), k.label),
        }))),
      el("div", { class: "card", style: "display:flex;flex-direction:column;gap:14px" },
        el("h3", { class: "panel-title", style: "display:flex;gap:8px" }, icono("radio", "icon acid"), "DISPARADORES DE EVENTOS"),
        ...EVENTOS.map((ev) => el("button", {
          class: "btn btn-ghost",
          style: "justify-content:flex-start",
          text: ev.label,
          onClick: () => ejecutar(() =>
            inyectarEvento(selectCarrera.value, { tipo: ev.tipo }, adminToken)
              .then(() => log(`evento ${ev.tipo} inyectado`)), ev.label),
        }))))
    ,
    el("div", { class: "grid-2 split-2" }, gridProcesos,
      el("div", { class: "card", style: "display:flex;flex-direction:column;gap:12px" },
        el("h3", { class: "panel-title", style: "display:flex;gap:8px" }, icono("terminal", "icon cyan"), "STREAM LOG"),
        terminal))
  );

  getCarreras().then((res) => {
    clear(selectCarrera);
    (res.carreras || []).forEach((c) =>
      selectCarrera.append(el("option", { value: c.id, text: `#${c.id}` })));
    if (selectCarrera.value) setCarreraActiva(selectCarrera.value);
  });

  selectCarrera.addEventListener("change", () => setCarreraActiva(selectCarrera.value));
  setInterval(refrescarProcesos, 5000);
}
