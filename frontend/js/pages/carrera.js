// Carrera en vivo: radar, torre de tiempos y crónica a 10 Hz (Plan §5.3, §7.2)
import { el, clear, icono, mostrarToast } from "../components/ui.js";
import { montarShell, carreraActiva } from "../components/shell.js";
import { crearRadar } from "../components/radar.js";
import { crearTorre } from "../components/torre.js";
import { crearFeed } from "../components/feed.js";
import { get, suscribir, setCarreraActiva, limpiarEventos } from "../state/store.js";
import { conectar, desconectar } from "../websocket/connection.js";
import { getCarrera, forzarSalida } from "../api/carreras.js";
import { inicializarJugador } from "../state/jugador.js";

function banderaLabel(b, estado) {
  if (estado === "final") return "BANDERA A CUADROS";
  if (b === "amarilla") return "BANDERA AMARILLA";
  if (b === "cuadros") return "BANDERA A CUADROS";
  return "PISTA VERDE";
}

export async function initEnVivo() {
  const main = montarShell("carrera");
  const id = carreraActiva();

  if (!id) {
    main.append(
      el("div", { class: "empty", style: "padding:60px" }, "No hay carrera activa seleccionada."),
      el("a", { class: "btn btn-cyan", href: "/index.html", style: "align-self:center" }, "IR AL LOBBY")
    );
    return;
  }

  const info = el("div", { style: "display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:12px" });
  const alertas = el("div", {});
  const radar = crearRadar("shinjuku-9");
  const torre = crearTorre(id);
  const feed = crearFeed(() => get().carrera.eventos, limpiarEventos);

  main.append(
    info,
    alertas,
    el("div", { class: "grid-2 split-6-6" },
      el("div", { style: "display:flex;flex-direction:column;gap:16px" }, radar.nodo, torre.nodo),
      feed.nodo)
  );

  let largando = false;
  let error = null;

  function pintarInfo() {
    const c = get().carrera;
    clear(info);
    info.append(
      el("div", { style: "display:flex;gap:12px;align-items:center" },
        el("a", { class: "btn btn-ghost", href: "/index.html", "aria-label": "Volver al lobby", style: "padding:8px" }, icono("back")),
        el("div", {},
          el("div", { class: "caption", text: `// TRANSMISIÓN EN VIVO // #${String(id).slice(0, 12)}` }),
          el("h2", { class: "h-sm ice", text: String(c.pistaId || "").toUpperCase() || "EN CARRERA" }))),
      el("div", { style: "display:flex;gap:12px;align-items:center;flex-wrap:wrap" },
        el("span", { class: "card-elevated lbl-md ice", style: "padding:6px 12px" },
          "VUELTA ", el("span", { class: "cyan", text: String(Math.min(c.vueltaLider, c.vueltasTotal)) }, `/${c.vueltasTotal}`)),
        el("span", {
          class: `badge ${c.estado === "final" ? "badge-ice" : c.bandera === "amarilla" ? "badge-acid" : "badge-cyan"}`,
          text: banderaLabel(c.bandera, c.estado)
        }),
        c.estado === "parrilla"
          ? el("button", {
              class: "btn btn-acid",
              disabled: largando,
              onClick: async (ev) => {
                largando = true;
                ev.currentTarget.textContent = "LARGANDO...";
                try {
                  await forzarSalida(id);
                } catch (err) {
                  mostrarToast(err.message || "No se pudo iniciar", "error");
                  largando = false;
                  pintarInfo();
                }
              },
            }, icono("play", "icon"), largando ? "LARGANDO..." : "INICIAR")
          : c.estado === "final"
          ? el("a", { class: "btn btn-cyan", href: `/pages/resultado.html?id=${encodeURIComponent(id)}` }, "VER RESULTADOS")
          : null)
    );

    clear(alertas);
    const conn = get().conexion.estado;
    if (conn !== "en_vivo") {
      const textos = {
        reconectando: "RECONECTANDO CON EL SINACOPTER...",
        conectando: "SINCRONIZANDO TELEMETRÍA...",
        sin_conexion: "SIN CONEXIÓN A LA SEÑAL",
      };
      alertas.append(el("div", { class: "alert alert-warn" }, icono("radio"), textos[conn] || conn));
    }
    if (error) {
      alertas.append(el("div", { class: "alert alert-error" }, icono("alert"), error));
    }
  }

  let ultimoAviso = null;
  let pendientes = false;
  let redirigido = false;
  function renderFrames() {
    if (pendientes) return;
    pendientes = true;
    requestAnimationFrame(() => {
      pendientes = false;
      const c = get().carrera;
      radar.actualizar(c.pilotos);
      torre.actualizar(c.pilotos);
      feed.render();
      pintarInfo();
      if (c.aviso && c.aviso.tiempo !== ultimoAviso) {
        ultimoAviso = c.aviso.tiempo;
        mostrarToast(c.aviso.mensaje);
      }
      // Al terminar la carrera en vivo, redirigir al tablón de resultados
      // (donde se cuadran las liquidaciones de la apuesta).
      if (c.estado === "final" && !redirigido) {
        redirigido = true;
        mostrarToast("Carrera finalizada · calculando liquidación...", "ok", 3000);
        setTimeout(() => {
          window.location.href = `/pages/resultado.html?id=${encodeURIComponent(id)}`;
        }, 2600);
      }
    });
  }

  suscribir(renderFrames);
  pintarInfo();

  setCarreraActiva(id);
  conectar(id);
  window.addEventListener("pagehide", desconectar);

  getCarrera(id)
    .then((res) => {
      setCarreraActiva(id, String(res.pista || "shinjuku-9"), res.vueltas_total || res.vueltas || 15);
    })
    .catch((err) => { error = err.message || "Carrera no encontrada"; pintarInfo(); });

  await inicializarJugador();
}
