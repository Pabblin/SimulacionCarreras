// Crónica de eventos con filtros y aria-live limitado (Plan §9)
import { el, clear, icono } from "./ui.js";
import { horaLocal } from "../utils/format.js";

const FILTROS = [
  { id: "todos", label: "TODOS" },
  { id: "adelantamiento", label: "SWAPS" },
  { id: "incidente", label: "INCIDENTES" },
  { id: "apuestas", label: "APUESTAS" },
];

function pasarFiltro(e, filtro) {
  if (filtro === "todos") return true;
  if (filtro === "adelantamiento") return e.tipo === "adelantamiento";
  if (filtro === "incidente") {
    return ["abandono", "aceite_en_pista", "bandera_amarilla", "colision"].includes(e.tipo);
  }
  if (filtro === "apuestas") return ["boleto_liquidado", "cobro"].includes(e.tipo);
  return true;
}

function iconoTipo(tipo) {
  if (tipo === "adelantamiento") return icono("zap", "icon cyan");
  if (tipo === "abandono" || tipo === "aceite_en_pista") return icono("alert", "icon blood");
  if (tipo === "bandera_amarilla" || tipo === "bandera_verde") return icono("flag", "icon acid");
  if (tipo === "boleto_liquidado" || tipo === "cobro") return icono("wallet", "icon magenta");
  return icono("bolt", "icon muted");
}

function textoEvento(e) {
  switch (e.tipo) {
    case "adelantamiento":
      return [`#${e.adelantador} adelantó a `, document.createTextNode(`#${e.adelantado}`)];
    case "abandono":
      return `¡DNF! Piloto #${e.dorsal} abandona (${String(e.causa || "FALLO").toUpperCase()})`;
    case "vuelta_completada":
      return `Piloto #${e.dorsal} completó vuelta ${e.vuelta}`;
    case "vuelta_rapida":
      return `¡Vuelta rápida del piloto #${e.dorsal}!`;
    case "aceite_en_pista":
      return "¡Alerta de aceite detectado en asfalto!";
    case "bandera_amarilla":
      return "¡BANDERA AMARILLA EN PISTA!";
    case "bandera_verde":
      return "¡BANDERA VERDE! Pista reanudada.";
    case "cambio_clima":
      return `Cambio de clima: ${String(e.clima || "").toUpperCase()}`;
    case "boleto_liquidado":
      return `Boleto ${e.boleto_id || ""} liquidado`;
    default:
      return e.mensaje || e.tipo;
  }
}

export function crearFeed(eventosRef, onLimpiar) {
  let filtroActivo = "todos";
  const lista = el("div", { class: "feed-list", "aria-live": "polite" });

  const tabs = el(
    "div",
    { class: "tabs" },
    ...FILTROS.map((f) =>
      el("button", {
        text: f.label,
        "aria-selected": String(f.id === filtroActivo),
        onClick: (ev) => {
          filtroActivo = f.id;
          tabs.querySelectorAll("button").forEach((b) =>
            b.setAttribute("aria-selected", String(b.textContent === f.label))
          );
          render();
        },
      })
    )
  );

  const cont = el(
    "div",
    { class: "feed" },
    el(
      "div",
      { class: "card", style: "border:none;border-bottom:1px solid var(--border-grid);display:flex;justify-content:space-between;align-items:center;padding:10px 12px" },
      el("span", { class: "caption", text: "// CRÓNICA TÁCTICA // EVENTOS" }),
      onLimpiar
        ? el("button", { class: "btn-ghost btn", style: "padding:4px 10px" }, icono("trash"), "LIMPIAR")
        : null
    ),
    tabs,
    lista
  );

  if (onLimpiar) cont.querySelector("button").addEventListener("click", onLimpiar);

  function render() {
    const eventos = (typeof eventosRef === "function" ? eventosRef() : eventosRef) || [];
    const visibles = eventos.filter((e) => pasarFiltro(e, filtroActivo));
    clear(lista);
    if (visibles.length === 0) {
      lista.append(el("div", { class: "empty", text: "Sin eventos registrados en la sesión actual." }));
      return;
    }
    visibles.forEach((e) => {
      lista.append(
        el(
          "div",
          { class: "feed-item" },
          iconoTipo(e.tipo),
          el("div", { style: "flex:1" }, textoEvento(e)),
          el("span", { class: "hora", text: horaLocal(e.tiempo) })
        )
      );
    });
  }

  return { nodo: cont, render };
}
