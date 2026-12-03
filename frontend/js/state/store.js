// Estado centralizado con suscripción por eventos (Plan §2)
import { multiplicarCuotas, calcularGanancia } from "../utils/format.js";

const MAX_EVENTOS = 100;

const estado = {
  jugador: null,
  conexion: { estado: "sin_conexion", latencia: 0 },
  carrera: {
    carreraId: null,
    pistaId: "shinjuku-9",
    estado: "parrilla",
    bandera: "verde",
    vueltaLider: 1,
    vueltasTotal: 15,
    pilotos: [],
    eventos: [],
    aviso: null,
    resultadoFinal: null,
  },
  bookie: {
    mercados: [],
    cuotasPrevias: {},
    selecciones: [],
    importe: 1000,
    autoAceptar: true,
    boletosSellados: [],
    ultimoCobro: null,
  },
};

const listeners = new Set();

export function get() {
  return estado;
}

export function suscribir(fn) {
  listeners.add(fn);
  return () => listeners.delete(fn);
}

let notificarPendiente = false;
function notificar() {
  if (notificarPendiente) return;
  notificarPendiente = true;
  // Agrupación de avisos para 10 Hz (Plan §5.3)
  requestAnimationFrame(() => {
    notificarPendiente = false;
    listeners.forEach((fn) => {
      try {
        fn(estado);
      } catch (e) {
        console.error("Listener falló:", e);
      }
    });
  });
}

export function setConexion(nuevoEstado, latencia) {
  estado.conexion = { estado: nuevoEstado, latencia: latencia ?? estado.conexion.latencia };
  notificar();
}

// ---------------- Jugador ----------------

export function setJugador(jugador) {
  estado.jugador = jugador;
  notificar();
}

export function abonarSaldo(importe) {
  if (estado.jugador) {
    estado.jugador = { ...estado.jugador, saldo: estado.jugador.saldo + importe };
    notificar();
  }
}

export function descontarSaldo(importe) {
  if (estado.jugador) {
    estado.jugador = { ...estado.jugador, saldo: Math.max(0, estado.jugador.saldo - importe) };
    notificar();
  }
}

// ---------------- Carrera ----------------

export function setCarreraActiva(id, pista = "shinjuku-9", vueltasTotal = 15) {
  const mismo = estado.carrera.carreraId === id;
  estado.carrera = {
    ...estado.carrera,
    carreraId: id,
    pistaId: mismo ? (pista || estado.carrera.pistaId) : pista || estado.carrera.pistaId,
    vueltasTotal: mismo ? vueltasTotal || estado.carrera.vueltasTotal : vueltasTotal || 15,
    pilotos: mismo ? estado.carrera.pilotos : [],
    eventos: mismo ? estado.carrera.eventos : [],
    aviso: null,
    resultadoFinal: null,
    estado: "parrilla",
    bandera: "verde",
    vueltaLider: 1,
  };
  notificar();
}

export function aplicarSnapshot(datos) {
  if (!datos) return;
  const estadoInfo = datos.estado || {};
  const pistaInfo = datos.pista || {};
  const c = estado.carrera;
  c.estado = estadoInfo.estado || c.estado;
  c.bandera = estadoInfo.bandera || "verde";
  c.vueltasTotal =
    Number(estadoInfo.vueltas_total || pistaInfo.vueltas_default) || c.vueltasTotal;
  c.pistaId = pistaInfo.pista_id || c.pistaId;
  if (Array.isArray(datos.clasificacion)) c.pilotos = datos.clasificacion;
  if (Array.isArray(datos.mercados) && datos.mercados.length > 0) {
    actualizarMercados(datos.mercados);
  }
  notificar();
}

export function aplicarPosiciones(frame) {
  const c = estado.carrera;
  c.estado = frame.estado || c.estado;
  c.bandera = frame.bandera || c.bandera;
  if (frame.vuelta_lider !== undefined) c.vueltaLider = frame.vuelta_lider;
  if (frame.vueltas_total !== undefined) c.vueltasTotal = frame.vueltas_total;
  if (frame.pilotos) c.pilotos = frame.pilotos;
  notificar();
}

export function aplicarClasificacion(pilotos) {
  estado.carrera.pilotos = pilotos;
  estado.carrera.aviso = {
    tiempo: Date.now(),
    mensaje: "Ajuste de supervisión OTP: clasificación reordenada en vivo.",
  };
  notificar();
}

export function agregarEvento(raw) {
  const evento = {
    id: `${Date.now()}_${Math.random().toString(36).slice(2, 7)}`,
    tiempo: raw.tiempo || Date.now(),
    tipo: raw.tipo || "info",
    ...raw,
  };
  estado.carrera.eventos = [evento, ...estado.carrera.eventos].slice(0, MAX_EVENTOS);
  notificar();
}

export function limpiarEventos() {
  estado.carrera.eventos = [];
  notificar();
}

export function setResultadoFinal(resultado) {
  estado.carrera.estado = "final";
  estado.carrera.resultadoFinal = resultado;
  notificar();
}

// ---------------- Bookie ----------------

export function actualizarMercados(nuevosMercados) {
  const prevMap = estado.bookie.cuotasPrevias;
  const nuevoMap = { ...prevMap };
  const mercados = (nuevosMercados || []).map((m) => {
    const selecciones = (m.selecciones || []).map((s) => {
      const key = `${m.id}_${s.seleccion}`;
      const prev = prevMap[key];
      let tendencia = "same";
      const cuota = Number(s.cuota) || 0;
      if (prev !== undefined) {
        if (cuota > prev) tendencia = "up";
        else if (cuota < prev) tendencia = "down";
      }
      nuevoMap[key] = cuota;
      const susp = s.suspendida === true || s.suspendida === "true";
      return { ...s, cuota, suspendida: susp, tendencia };
    });
    return { ...m, selecciones };
  });
  estado.bookie.mercados = mercados;
  estado.bookie.cuotasPrevias = nuevoMap;
  notificar();
}

export function limpiarMercados() {
  estado.bookie.mercados = [];
  estado.bookie.cuotasPrevias = {};
  notificar();
}

export function agregarSeleccion(mercado, sel) {
  const filtrado = estado.bookie.selecciones.filter((s) => s.mercado_id !== mercado.id);
  estado.bookie.selecciones = [
    ...filtrado,
    {
      mercado_id: mercado.id,
      tipo_mercado: mercado.tipo,
      seleccion: sel.seleccion,
      cuota: sel.cuota,
      nombre_mercado: mercado.nombre,
      nombre_seleccion: sel.nombre,
    },
  ];
  notificar();
}

export function removerSeleccion(mercadoId, seleccion) {
  estado.bookie.selecciones = estado.bookie.selecciones.filter(
    (s) => !(s.mercado_id === mercadoId && s.seleccion === seleccion)
  );
  notificar();
}

export function limpiarBoleto() {
  estado.bookie.selecciones = [];
  notificar();
}

export function setImporte(monto) {
  estado.bookie.importe = Math.max(100, Math.round(monto) || 100);
  notificar();
}

export function setAutoAceptar(val) {
  estado.bookie.autoAceptar = Boolean(val);
  notificar();
}

export function agregarBoletoSellado(boleto) {
  estado.bookie.boletosSellados = [boleto, ...estado.bookie.boletosSellados];
  estado.bookie.selecciones = [];
  notificar();
}

export function setBoletosSellados(boletos) {
  estado.bookie.boletosSellados = boletos;
  notificar();
}

export function actualizarBoletoLiquidado(boletoId, pago) {
  estado.bookie.boletosSellados = estado.bookie.boletosSellados.map((b) =>
    b.id === boletoId
      ? { ...b, estado: pago > 0 ? "ganado" : "perdido", pago, liquidado: Date.now() / 1000 }
      : b
  );
  estado.bookie.ultimoCobro = pago > 0 ? { boletoId, pago } : null;
  notificar();
}

export function cuotaTotalBoleto() {
  const sel = estado.bookie.selecciones;
  if (sel.length === 0) return 100;
  return multiplicarCuotas(sel.map((s) => s.cuota));
}

export function retornoEstimado() {
  return calcularGanancia(estado.bookie.importe, cuotaTotalBoleto());
}
