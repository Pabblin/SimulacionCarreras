// Lobby: tablero de carreras. Al crear, la carrera queda PROGRAMADA (no autolarga).
// Clic según etiqueta: PROGRAMADA→bookie, EN CURSO→en vivo, TERMINADA→resultados.
import { el, clear, icono } from "../components/ui.js";
import { montarShell } from "../components/shell.js";
import { getCarreras, crearCarrera } from "../api/carreras.js";
import { infoEstado, urlPara } from "../utils/estado.js";

const PISTAS_VALIDAS = ["shinjuku-9", "neo-shibuya", "minato"];

export function initLobby() {
  const main = montarShell("lobby");
  const lista = el("div", { class: "grid-2 split-2", style: "gap:12px" });
  const errorBox = el("div", { hidden: true });

  main.append(
    el(
      "div",
      { style: "display:flex;justify-content:space-between;align-items:flex-end;flex-wrap:wrap;gap:12px" },
      el("div", {},
        el("div", { class: "caption", text: "// TABLERO DE CARRERAS // CIRCUITO CERRADO" }),
        el("h2", { class: "h-md ice", style: "margin-top:4px", text: "LOBBY · CARRERAS" })),
      el("div", { style: "display:flex;gap:12px;align-items:center" },
        el("a", { class: "btn btn-magenta", href: "/pages/bookie.html" }, icono("wallet"), "TABLÓN DE APUESTAS"),
        el("button", { class: "btn btn-ghost", id: "btn-refresh" }, icono("refresh"), "ACTUALIZAR"))
    ),
    errorBox,
    lista,
    formCrear()
  );

  document.getElementById("btn-refresh").addEventListener("click", cargar);

  function mostrarError(msg) {
    clear(errorBox);
    if (!msg) { errorBox.hidden = true; return; }
    errorBox.hidden = false;
    errorBox.append(el("div", { class: "alert alert-error" }, icono("alert"), msg));
  }

  async function cargar() {
    if (lista.children.length === 0) {
      lista.append(el("div", { class: "loading", text: "CARGANDO TABLERO..." }));
    }
    try {
      const res = await getCarreras();
      const carreras = res.carreras || [];
      clear(lista);
      if (carreras.length === 0) {
        lista.append(el("div", { class: "empty", text: "No hay carreras. Organiza la primera más abajo." }));
        return;
      }
      // Orden: programadas → en curso → terminadas
      const orden = { programada: 0, en_curso: 1, terminada: 2 };
      carreras.sort((a, b) => (orden[infoEstado(a.estado).clave] ?? 3) - (orden[infoEstado(b.estado).clave] ?? 3));

      carreras.forEach((c) => {
        const info = infoEstado(c.estado);
        const creada = typeof c.creada === "number"
          ? new Date(c.creada * 1000).toLocaleTimeString("es-ES", { hour: "2-digit", minute: "2-digit" })
          : null;
        const accion = info.clave === "terminada" ? "VER RESULTADOS"
          : info.clave === "en_curso" ? "VER EN VIVO"
          : info.clave === "programada" ? "IR A APUESTAS" : "ABRIR";
        lista.append(
          el("a", { class: "race-card cut-br", href: urlPara(info.clave, c.id) },
            el("div", { style: "display:flex;justify-content:space-between;align-items:center;gap:8px" },
              el("span", { class: "lbl-sm muted", text: `CARRERA #${String(c.id).slice(0, 12)}` }),
              el("span", { class: `badge ${info.badge}`, text: info.etiqueta })),
            el("h3", { class: "h-sm ice", style: "display:flex;gap:8px;align-items:center;margin-top:8px" },
              icono("map", "icon cyan"), String(c.pista || "").toUpperCase()),
            el("div", { class: "muted body-sm mono", style: "display:flex;justify-content:space-between;gap:16px;margin-top:12px;flex-wrap:wrap" },
              el("span", {}, `${c.vueltas || 15} VUELTAS${creada ? " · " + creada : ""}`),
              el("span", { class: info.clave === "programada" ? "acid" : info.clave === "en_curso" ? "cyan" : "ice", text: accion })))
        );
      });
      mostrarError(null);
    } catch (err) {
      mostrarError(err.message || "No se pudo cargar el tablero");
    }
  }

  function formCrear() {
    const sel = el("select", { class: "select", "aria-label": "Pista" },
      ...PISTAS_VALIDAS.map((p) => el("option", { value: p, text: p.toUpperCase() })));
    const inpVueltas = el("input", { class: "input", type: "number", min: "1", max: "100", value: "15", "aria-label": "Vueltas" });
    const inpPilotos = el("input", { class: "input", type: "number", min: "2", max: "20", value: "5", "aria-label": "Pilotos" });
    const errBox = el("div", { hidden: true });
    const btn = el("button", { class: "btn btn-cyan cut-br" }, icono("bolt", "icon"), "CREAR CARRERA");

    btn.addEventListener("click", async () => {
      btn.disabled = true;
      btn.textContent = "CREANDO CIRCUITO...";
      clear(errBox); errBox.hidden = true;
      try {
        const nueva = await crearCarrera({
          pista: sel.value,
          vueltas: parseInt(inpVueltas.value, 10) || 15,
          pilotos: parseInt(inpPilotos.value, 10) || 5,
          inicio_automatico: false, // queda PROGRAMADA, no autolarga
        });
        // El flujo pedido: crear → ir al tablón de apuestas de esa carrera
        location.href = `/pages/bookie.html?id=${encodeURIComponent(nueva.id)}`;
      } catch (err) {
        errBox.hidden = false;
        errBox.append(el("div", { class: "alert alert-error" }, icono("alert"), err.message));
        btn.disabled = false; btn.textContent = "CREAR CARRERA";
      }
    });

    return el("div", { class: "card cut-tl", style: "display:flex;flex-direction:column;gap:16px;max-width:720px" },
      el("h3", { class: "panel-title", style: "display:flex;gap:8px;align-items:center" },
        icono("plus", "icon acid"), "ORGANIZAR NUEVA CARRERA"),
      el("p", { class: "body-sm muted" }, "La carrera quedará PROGRAMADA con mercados de apuestas abiertos. Se inicia manualmente desde el tablón de apuestas."),
      errBox,
      el("div", { class: "grid-3" },
        el("div", { class: "field" }, el("label", { text: "PISTA" }), sel),
        el("div", { class: "field" }, el("label", {}, el("span", { text: "VUELTAS" }), el("span", { class: "muted", text: "1–100" })), inpVueltas),
        el("div", { class: "field" }, el("label", {}, el("span", { text: "PILOTOS" }), el("span", { class: "muted", text: "2–20" })), inpPilotos)),
      btn);
  }

  cargar();
  setInterval(cargar, 12000);
}
