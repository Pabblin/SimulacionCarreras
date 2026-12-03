// AppShell común: header, sidebar, navegación móvil e indicador de conexión (Plan §4)
import { el, icono, clear } from "./ui.js";
import { get, suscribir } from "../state/store.js";
import { formatoDinero } from "../utils/format.js";
import { wsUrl } from "../config.js";

const NAV = [
  { id: "lobby", label: "LOBBY", sub: "Próximas carreras", icon: "calendar", href: () => "/index.html" },
  { id: "carrera", label: "EN VIVO", sub: "Circuito y telemetría", icon: "radio", href: (id) => `/pages/carrera.html?id=${encodeURIComponent(id)}` },
  { id: "bookie", label: "BOOKIE", sub: "Mercados clandestinos", icon: "wallet", href: (id) => `/pages/bookie.html?id=${encodeURIComponent(id)}` },
  { id: "piloto", label: "PILOTOS", sub: "Telemetría de unidad", icon: "users", href: (id) => `/pages/piloto.html?id=${encodeURIComponent(id)}&dorsal=7` },
  { id: "resultado", label: "RESULTADOS", sub: "Podio y liquidación", icon: "trophy", href: (id) => `/pages/resultado.html?id=${encodeURIComponent(id)}` },
];

function banderolaBadge() {
  const c = get().carrera;
  if (c.estado === "bandera" || c.bandera === "amarilla") {
    return el("span", { class: "badge badge-acid" }, el("span", {}, "⚠"), "BANDERA AMARILLA");
  }
  if (c.estado === "en_curso") return el("span", { class: "badge badge-cyan" }, "PISTA VERDE");
  if (c.estado === "final") return el("span", { class: "badge badge-ice" }, "FINALIZADA");
  return el("span", { class: "badge badge-muted" }, "PARRILLA");
}

function connPill() {
  const { estado, latencia } = get().conexion;
  const textos = {
    en_vivo: latencia > 0 ? `LIVE ${latencia}MS` : "LIVE SYNC",
    conectando: "SINCRONIZANDO...",
    reconectando: "RECONECTANDO...",
    sin_conexion: "OFFLINE",
  };
  return el("span", { class: `conn-pill ${estado}` }, el("span", { class: "conn-dot " + estado }), textos[estado] || estado);
}

export function carreraActiva() {
  const urlId = new URLSearchParams(location.search).get("id");
  return urlId || get().carrera.carreraId || "";
}

export function montarShell(paginaActiva) {
  const root = document.getElementById("app");
  clear(root);

  const saldoBox = el("div", { class: "wallet", hidden: true });
  const saldoValor = el("span", { class: "wallet-value" });
  saldoBox.append(
    icono("wallet", "icon magenta"),
    el("div", { class: "flex-col" }, el("span", { class: "wallet-label", text: "SALDO" }), saldoValor)
  );

  const connSlot = el("div", {});
  const banderaSlot = el("div", { class: "hidden-xxs" });

  const header = el(
    "header",
    { class: "shell-header" },
    el(
      "div",
      { class: "shell-header-inner" },
      el(
        "div",
        { class: "brand" },
        el("div", { class: "brand-mark" }),
        el(
          "div",
          {},
          el("div", { class: "brand-title", text: "NEO-TOKYO GP" }),
          el("div", { class: "brand-sub", text: "CYBERNETIC TELEMETRY & HIGH-VOLTAGE BOOKIE" })
        )
      ),
      el("div", { class: "header-right" }, banderaSlot, saldoBox, connSlot)
    )
  );

  const sidebar = el("aside", { class: "shell-sidebar" });
  const mobileNav = el("nav", { class: "mobile-nav", "aria-label": "Navegación principal" });

  const main = el("main", { class: "shell-main", id: "contenido" });

  root.append(
    header,
    el("div", { class: "shell-body" }, sidebar, main),
    mobileNav
  );

  function pintarNav() {
    const id = carreraActiva();
    clear(sidebar);
    clear(mobileNav);

    sidebar.append(
      el(
        "div",
        {},
        el("div", { class: "sidebar-caption", text: "// NAVEGACIÓN TÁCTICA" }),
        el(
          "nav",
          { class: "sidebar-nav" },
          ...NAV.map((item) =>
            el(
              "a",
              {
                href: item.href(id),
                class: item.admin ? "admin" : "",
                "aria-current": item.id === paginaActiva ? "page" : null,
              },
              icono(item.icon, "icon"),
              el("div", {}, el("div", { class: "nav-label", text: item.label }), el("div", { class: "nav-sub", text: item.sub }))
            )
          )
        )
      ),
      el(
        "div",
        { class: "sidebar-footer" },
        el("div", { class: "row" }, el("span", { text: "SUPERVISIÓN:" }), el("span", { class: "cyan", text: "rest_for_one" })),
        el("div", { class: "row" }, el("span", { text: "OTP RUNTIME:" }), el("span", { class: "ice", text: "BEAM 29" })),
        el("div", { class: "reboot-bar" }, el("span", {}))
      )
    );

    mobileNav.append(
      el(
        "div",
        { class: "mobile-nav-inner" },
        ...NAV.map((item) =>
          el(
            "a",
            { href: item.href(id), "aria-current": item.id === paginaActiva ? "page" : null },
            icono(item.icon, "icon"),
            item.label
          )
        )
      )
    );
  }

  function pintarDinamico() {
    const g = get();
    if (g.jugador) {
      saldoBox.hidden = false;
      saldoValor.textContent = formatoDinero(g.jugador.saldo);
    } else {
      saldoBox.hidden = true;
    }
    clear(connSlot);
    connSlot.append(connPill());
    clear(banderaSlot);
    banderaSlot.append(banderolaBadge());
  }

  suscribir(() => {
    pintarDinamico();
  });

  let ultimoId = null;
  const revisarId = () => {
    const id = carreraActiva();
    if (id !== ultimoId) {
      ultimoId = id;
      pintarNav();
    }
  };
  suscribir(revisarId);

  // Mantener la navegación si cambia la carrera activa en store
  setTimeout(revisarId, 0);
  window.addEventListener("hashchange", revisarId);

  pintarNav();
  pintarDinamico();
  return main;
}
