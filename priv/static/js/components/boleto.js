// Panel de boleto persistente con sellado e idempotencia (Plan §5.1, §6, §7.3)
import { el, clear, icono, mostrarToast } from "./ui.js";
import { formatoCuota, formatoDinero } from "../utils/format.js";
import { importeValido, generarIdempotencyKey } from "../utils/validation.js";
import {
  get, suscribir, setImporte, setAutoAceptar, removerSeleccion, limpiarBoleto,
  cuotaTotalBoleto, retornoEstimado, agregarBoletoSellado, descontarSaldo,
} from "../state/store.js";
import { sellarBoleto } from "../api/boletos.js";

const CHIPS = [100, 500, 1000, 2500, 5000];

export function crearBoleto(carreraId) {
  const listaSel = el("div", { style: "display:flex;flex-direction:column;gap:10px" });
  const inputImporte = el("input", {
    class: "input magenta", type: "number", min: "100", step: "100", "aria-label": "Importe en N-yen",
  });
  const checkAuto = el("input", { type: "checkbox", checked: true });
  const totalCuota = el("span", { class: "cyan", style: "font-weight:700" });
  const totalRetorno = el("span", { class: "magenta", style: "font-weight:700" });
  const tipoLey = el("span", { class: "ice", style: "font-weight:600" });
  const btnSellar = el("button", { class: "btn btn-magenta cut-br", style: "width:100%" }, "SELLAR BOLETO");
  const chipsRow = el("div", { style: "display:flex;gap:6px;justify-content:space-between;flex-wrap:wrap" });

  CHIPS.forEach((amt) => {
    chipsRow.append(
      el("button", {
        class: "chip-amount",
        text: `¥${amt.toLocaleString("es-ES")}`,
        onClick: () => setImporte(amt),
      })
    );
  });

  const cont = el(
    "div",
    { class: "boleto-panel", id: "boleto-panel" },
    el(
      "div",
      { style: "display:flex;flex-direction:column;gap:16px" },
      el(
        "div",
        { style: "display:flex;justify-content:space-between;align-items:center;border-bottom:1px solid var(--border-grid);padding-bottom:12px" },
        el("div", { style: "display:flex;gap:8px;align-items:center" }, icono("ticket", "icon magenta"),
          el("h3", { class: "panel-title", text: "BOLETO CLANDESTINO" })),
        el("button", { class: "btn btn-ghost", text: "LIMPIAR", onClick: () => limpiarBoleto() })
      ),
      listaSel
    ),
    el(
      "div",
      { style: "display:flex;flex-direction:column;gap:14px;border-top:1px solid var(--border-grid);padding-top:14px" },
      chipsRow,
      el(
        "div",
        { class: "field" },
        el("label", {}, el("span", { text: "IMPORTE (N-YEN)" }), el("span", { class: "muted", text: "MÍN 100" })),
        inputImporte
      ),
      el("label", { style: "display:flex;gap:8px;align-items:center;font-family:var(--font-mono);font-size:11px;color:var(--text-muted);cursor:pointer" },
        checkAuto, "AUTO-ACEPTAR CAMBIOS DE CUOTA"),
      el(
        "div",
        { class: "card-elevated", style: "display:flex;flex-direction:column;gap:6px;font-family:var(--font-mono);font-size:12px" },
        el("div", { style: "display:flex;justify-content:space-between" }, el("span", { class: "muted", text: "TIPO:" }), tipoLey),
        el("div", { style: "display:flex;justify-content:space-between" }, el("span", { class: "muted", text: "CUOTA TOTAL:" }), totalCuota),
        el("div", { style: "display:flex;justify-content:space-between;border-top:1px solid rgba(36,36,54,.6);padding-top:4px" },
          el("span", { class: "muted", text: "RETORNO ESTIMADO:" }), totalRetorno)
      ),
      btnSellar
    )
  );

  inputImporte.addEventListener("input", () => setImporte(parseInt(inputImporte.value, 10)));
  checkAuto.addEventListener("change", () => setAutoAceptar(checkAuto.checked));
  btnSellar.addEventListener("click", () => sellar());

  let ultimoImporte = null;
  function pintar() {
    const g = get();
    const sel = g.bookie.selecciones;
    if (inputImporte.value !== String(g.bookie.importe)) inputImporte.value = g.bookie.importe;
    checkAuto.checked = g.bookie.autoAceptar;

    chipsRow.querySelectorAll(".chip-amount").forEach((b, i) =>
      b.classList.toggle("activo", CHIPS[i] === g.bookie.importe)
    );

    if (sel.length === 0) {
      clear(listaSel);
      listaSel.append(el("div", { class: "empty", text: "Selecciona cuotas en el Bookie para añadir al ticket." }));
    } else if (sel.length !== listaSel.children.length) {
      clear(listaSel);
      sel.forEach((item) => {
        listaSel.append(
          el("div", { class: "boleto-item" },
            el("button", { class: "quitar", "aria-label": "Quitar selección" }, icono("x")),
            el("div", { class: "magenta lbl-sm up", text: item.nombre_mercado || "" }),
            el("div", { class: "ice", style: "font-family:var(--font-headline);font-weight:700;margin-top:2px",
              text: item.nombre_seleccion || `#${item.seleccion}` }),
            el("div", { style: "display:flex;justify-content:space-between;margin-top:8px;padding-top:8px;border-top:1px solid rgba(36,36,54,.6)" },
              el("span", { class: "muted lbl-sm", text: "CUOTA:" }),
              el("span", { class: "cyan", style: "font-weight:700", text: formatoCuota(item.cuota) }))
          )
        );
        listaSel.lastChild.querySelector(".quitar").addEventListener("click", () =>
          removerSeleccion(item.mercado_id, item.seleccion)
        );
      });
    } else {
      // Refrescar valores por cambio de cuota
      sel.forEach((item, i) => {
        const nodo = listaSel.children[i];
        if (!nodo) return;
        const cuotaNodo = nodo.lastElementChild?.lastElementChild;
        if (cuotaNodo) cuotaNodo.textContent = formatoCuota(item.cuota);
      });
    }

    tipoLey.textContent = sel.length > 1 ? `COMBINADA (${sel.length})` : "SIMPLE";
    totalCuota.textContent = formatoCuota(cuotaTotalBoleto());
    totalRetorno.textContent = formatoDinero(retornoEstimado());
    btnSellar.disabled = sel.length === 0 || vendiendo;
  }

  let vendiendo = false;

  async function sellar(confirmar409 = false) {
    const g = get();
    if (!g.jugador) {
      mostrarToast("No hay sesión de jugador activa", "error");
      return;
    }
    if (g.bookie.selecciones.length === 0) {
      mostrarToast("Selecciona al menos una apuesta", "error");
      return;
    }
    if (!importeValido(g.bookie.importe)) {
      mostrarToast("Importe mínimo 100 N-yen", "error");
      return;
    }

    vendiendo = true;
    btnSellar.disabled = true;
    btnSellar.textContent = "SELLANDO TICKET...";

    const idempKey = generarIdempotencyKey();
    try {
      const boleto = await sellarBoleto(
        g.jugador.token,
        {
          carrera: carreraId,
          importe: g.bookie.importe,
          auto_aceptar: confirmar409 ? true : g.bookie.autoAceptar,
          selecciones: g.bookie.selecciones.map((s) => ({
            mercado: s.mercado_id,
            seleccion: s.seleccion,
            cuota: s.cuota,
          })),
        },
        idempKey
      );
      descontarSaldo(g.bookie.importe);
      agregarBoletoSellado(boleto);
      mostrarToast(`Boleto sellado: ${boleto.id}`, "ok");
    } catch (err) {
      if (err.status === 409 && !confirmar409) {
        const nuevaCuota = err.data?.cuota_actual;
        // Pedir confirmación explícita del cambio de cuota (Plan §7.3)
        const ok = window.confirm(
          `El bookie cambió una cuota${nuevaCuota ? ` a ${formatoCuota(Number(nuevaCuota))}` : ""}. ¿Reintentar con la cuota actual?`
        );
        if (ok) {
          vendiendo = false;
          pintar();
          await sellar(true);
          return;
        }
      } else if (err.status === 402) {
        mostrarToast(err.message || "Saldo insuficiente", "error");
      } else if (err.status === 422) {
        mostrarToast(err.message || "Selección inválida en mercados", "error");
      } else if (err.status === 429) {
        mostrarToast("Demasiados intentos; espera antes de reintentar", "error");
      } else {
        mostrarToast(err.message || "Error al sellar boleto", "error");
      }
    } finally {
      vendiendo = false;
      pintar();
    }
  }

  suscribir(pintar);
  pintar();

  return { nodo: cont, refrescar: pintar };
}
