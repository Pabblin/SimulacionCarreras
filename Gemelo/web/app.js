/* app.js — SOLO consulta y muestra. Las reglas del dominio viven en el
   gemelo (reglas.pl); aquí no hay ninguna decisión de negocio. */

/* ---------- cómo pintar lo que devuelve el gemelo ---------- */

const esc = (s) => String(s).replace(/[&<>"']/g, (c) =>
  ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

// un término Prolog llega como {tipo, args}; se muestra igual que en Prolog
function fmt(x) {
  if (x === null || x === undefined) return "";
  if (typeof x === "number") return x.toLocaleString("es");
  if (typeof x === "string") return x;
  if (Array.isArray(x)) return x.map(fmt).join(", ");
  if (x.tipo !== undefined) {
    const args = (x.args || []).map(fmt).join(", ");
    return args ? `${x.tipo}(${args})` : x.tipo;
  }
  if (typeof x === "object") {
    return Object.entries(x).map(([k, v]) => `${k}: ${fmt(v)}`).join(" · ");
  }
  return String(x);
}

// solo el color de la etiqueta; el veredicto lo dio Prolog
function claseDe(v) {
  const t = v && v.tipo !== undefined ? v.tipo : String(v);
  if (["si", "cuenta", "gana", "aceptada_pendiente", "sigue"].includes(t)) return "pill si";
  if (["no", "no_cuenta", "pierde", "rechazada_y_reembolsada", "abandono", "no_define_la_etapa"].includes(t)) return "pill no";
  if (["ambiguo", "no_se_sabe", "en_duda"].includes(t)) return "pill duda";
  return "pill neutro";
}

const pill = (v) => `<span class="${claseDe(v)}">${esc(fmt(v))}</span>`;
const vacio = (texto) => `<p class="vacio">${texto}</p>`;

function lista(items, textoVacio) {
  if (!items || !items.length) return vacio(textoVacio);
  return `<ul>${items.map((i) => `<li>${i}</li>`).join("")}</ul>`;
}

function tablaCabecera(filas) {
  const celdas = filas.map(([k, v]) => `<td><strong>${esc(k)}</strong></td><td>${esc(fmt(v))}</td>`).join("");
  return `<table><tbody>${celdas}</tbody></table>`;
}

function tabla(columnas, filas) {
  const th = columnas.map((c) => `<th>${c}</th>`).join("");
  const tr = filas.map((f) => `<tr>${f.map((c) => `<td>${c}</td>`).join("")}</tr>`).join("");
  return `<table><thead><tr>${th}</tr></thead><tbody>${tr}</tbody></table>`;
}

// evidencia larga: plegada, se abre al tocar
function detalles(titulo, items) {
  if (!items || !items.length) return "";
  return `<details><summary>${esc(titulo)}</summary><ol class="mono">${items.map((i) => `<li>${esc(fmt(i))}</li>`).join("")}</ol></details>`;
}

/* ---------- paneles ---------- */

function pintaDecision(d) {
  const det = d.detalle_accion ? ` — ${esc(fmt(d.detalle_accion))}` : "";
  document.querySelector("#decision").innerHTML =
    `<div class="etapa">${esc(fmt(d.etapa))}</div>
     <div>Decisión: <strong>${esc(fmt(d.accion))}</strong>${det}</div>
     <div class="mono">ahora = ${fmt(d.ahora)} ms · carrera ${esc(d.carrera)}</div>`;
}

function pintaFalta(f) {
  document.querySelector("#falta").innerHTML =
    lista((f || []).map((x) => `<strong>${esc(fmt(x.args[0]))}</strong><br>${esc(fmt(x.args[1]))}`),
          "No falta nada para la etapa en que está la carrera; la decisión cambia solo si cambian los hechos.");
}

function pintaClasificacion(c) {
  const el = document.querySelector("#clasificacion");
  if (Array.isArray(c)) {
    if (!c.length) { el.innerHTML = vacio("Sin llegadas a meta registradas."); return; }
    el.innerHTML = `<ol>${c.map((g) => (g.length > 1
      ? `<li>${esc(fmt(g))} <span class="pill duda">empate explícito</span></li>`
      : `<li>${esc(fmt(g))}</li>`)).join("")}</ol>
      <p class="mono">Clasificación final: por tiempo de llegada a meta.</p>`;
    return;
  }
  const orden = c && c.args && c.args[0] ? c.args[0].args[0] : [];
  const fuera = c && c.args && c.args[1] ? c.args[1].args[0] : [];
  el.innerHTML =
    `${orden.length ? `<ol>${orden.map((p) => `<li>${esc(fmt(p))}</li>`).join("")}</ol>` : vacio("Sin pilotos con posición.")}
     <p class="mono">Clasificación provisional: por el último reporte de vuelta.</p>
     <p>Fuera (declarado por la dirección): ${fuera.length ? esc(fmt(fuera)) : "nadie"}</p>`;
}

function pintaPilotos(ps) {
  document.querySelector("#pilotos").innerHTML =
    lista((ps || []).map((p) =>
      `<div class="fila"><strong>${esc(p.piloto)}</strong> ${pill(p.estado)}</div>
       ${detalles("razones", p.evidencia)}`),
      "Sin pilotos.");
}

function pintaApuestas(as) {
  document.querySelector("#apuestas").innerHTML =
    lista((as || []).map((a) =>
      `<div><strong>${esc(a.apuesta)}</strong> · ${esc(a.apostador)} → ${esc(a.piloto)} · ${fmt(a.fichas)} fichas</div>
       <div>¿Cuenta? ${pill(a.ventana)} &nbsp; Destino: ${pill(a.destino)}</div>
       ${detalles("razones", a.razones)}`),
      "Sin apuestas.");
}

function pintaPago(p) {
  const el = document.querySelector("#pago");
  if (!p || p === "sin_resultado") { el.innerHTML = vacio("Todavía no hay resultado válido sobre el que pagar."); return; }
  const pagos = (p.pagos || []).map((x) => {
    const [ap, apostador, piloto, fichas, pago] = x.args;
    return [esc(ap), esc(apostador), esc(piloto), fmt(fichas), fmt(pago)];
  });
  el.innerHTML =
    tablaCabecera([["Pozo (total apostado)", p.pozo], ["Comisión de la casa", p.comision],
                   ["Pozo neto", p.neto], ["Repartido", p.repartido],
                   ["Residuo (para la casa)", p.residuo], ["Destino", p.destino],
                   ["Ganadores", p.ganadores], ["Según", p.fuente]]) +
    (pagos.length ? tabla(["Apuesta", "Apostador", "Piloto", "Fichas", "Le toca"], pagos)
                  : vacio("Sin pagos.")) +
    `<p class="mono">Lo repartido + residuo + comisión = pozo.</p>`;
}

function pintaEventos(evs) {
  document.querySelector("#eventos").innerHTML =
    lista((evs || []).map((e) =>
      `${pill(e.validez)} <span class="mono">${fmt(e.instante)}</span>
       <strong>${esc(e.evento)}</strong> · ${esc(e.sujeto)}
       <span class="mono">(${esc(e.fuente)} · etapa ${esc(fmt(e.etapa))})</span>`),
      "Sin eventos.");
}

function pintaSecuencias(secs) {
  document.querySelector("#secuencias").innerHTML =
    lista((secs || []).map((s) =>
      `<span class="mono">${fmt(s.instante)}</span> — ${fmt(s.resultado)}
       ${detalles("eventos y evidencia", (s.eventos || []).concat(s.evidencia || []))}`),
      "No hay instantes con varios eventos.");
}

function pintaPreguntas(ps) {
  document.querySelector("#preguntas").innerHTML =
    lista((ps || []).map((p) =>
      `<strong>${esc(p.pregunta)}</strong><br>${pill(p.respuesta)}
       ${detalles("evidencia", p.evidencia)}`),
      "Sin preguntas.");
}

function pintaSituaciones(ss) {
  document.querySelector("#situaciones").innerHTML =
    lista((ss || []).map((s) => {
      const [ent, sit] = s.args;
      return `<span class="mono">${esc(fmt(ent))}</span> → ${esc(fmt(sit))}`;
    }), "Sin situaciones deducidas.");
}

function pintaExplicacion(ev) {
  document.querySelector("#explicacion").innerHTML =
    `<ol class="mono">${(ev || []).map((e) => `<li>${esc(fmt(e))}</li>`).join("")}</ol>`;
}

/* ---------- carga ---------- */

let carreraActual = "c1";
let ahoraActual = null; // null = el hecho ahora/1 del gemelo

async function j(url) {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
  return r.json();
}

function query() {
  const q = [`carrera=${encodeURIComponent(carreraActual)}`];
  if (ahoraActual !== null) q.push(`ahora=${ahoraActual}`);
  return q.join("&");
}

async function cargarTodo() {
  const caja = document.querySelector("#decision");
  caja.innerHTML = `<p class="vacio">Consultando al gemelo…</p>`;
  try {
    const estado = await j(`/api/estado?${query()}`);
    const d = estado.decision;
    pintaDecision(d);
    pintaFalta(d.que_falta);
    pintaClasificacion(d.clasificacion);
    pintaPilotos(d.pilotos);
    pintaApuestas(d.apuestas);
    pintaPago(d.pago);
    pintaSituaciones(estado.situaciones);
    pintaExplicacion(estado.explicacion);

    const ev = await j(`/api/eventos?${query()}`);
    pintaEventos(ev.eventos);

    const seq = await j(`/api/secuencias?${query()}`);
    pintaSecuencias(seq.secuencias);

    const pre = await j(`/api/preguntas?${query()}`);
    pintaPreguntas(pre.preguntas);
  } catch (e) {
    caja.innerHTML = `<p class="pill no">Error consultando el gemelo</p><pre class="mono">${esc(e.message)}</pre>`;
  }
}

async function cargarCarreras() {
  const r = await j("/api/carreras");
  const sel = document.querySelector("#carrera");
  sel.innerHTML = r.carreras.map((c) => `<option value="${esc(c.id)}">${esc(c.id)} (${c.vueltas} vueltas)</option>`).join("");
  sel.value = carreraActual;
  sel.addEventListener("change", () => { carreraActual = sel.value; cargarTodo(); });
}

document.querySelector("#aplicar").addEventListener("click", () => {
  const v = document.querySelector("#ahora").value;
  ahoraActual = v === "" ? null : Number(v);
  cargarTodo();
});
document.querySelector("#ahora-hecho").addEventListener("click", () => {
  document.querySelector("#ahora").value = "";
  ahoraActual = null;
  cargarTodo();
});

cargarCarreras().then(cargarTodo).catch((e) => {
  document.querySelector("#decision").innerHTML =
    `<p class="pill no">No se pudo conectar con el gemelo</p><pre class="mono">${esc(e.message)}</pre>`;
});
