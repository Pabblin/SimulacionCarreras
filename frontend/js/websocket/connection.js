// WebSocket nativo con reconexión exponencial + jitter y snapshot (Plan §5.2)
import { wsUrl } from "../config.js";
import { get, setConexion, aplicarSnapshot, aplicarPosiciones, aplicarClasificacion,
  agregarEvento, setResultadoFinal, actualizarMercados, actualizarBoletoLiquidado,
  abonarSaldo, setJugador } from "../state/store.js";
import { getJugadorMe } from "../api/jugadores.js";

let socket = null;
let carreraId = null;
let intentos = 0;
let timerReconexion = null;
let timerPing = null;
let ultimoPingTime = 0;
let cerradaPorUsuario = true;

function procesarMensaje(msg) {
  const activa = get().carrera.carreraId;
  switch (msg.tipo) {
    case "snapshot_inicial":
      // No mezclar datos de carreras distintas (Plan §5.2)
      if (msg.carrera_id === activa && msg.datos) aplicarSnapshot(msg.datos);
      break;
    case "posiciones":
      if (msg.carrera_id === activa) aplicarPosiciones(msg);
      break;
    case "clasificacion_reordenada":
      if (msg.clasificacion) aplicarClasificacion(msg.clasificacion);
      break;
    case "cuotas":
      if (msg.carrera_id === activa && msg.mercados) actualizarMercados(msg.mercados);
      break;
    case "evento":
      if (msg.evento) agregarEvento(msg.evento);
      break;
    case "estado_cambiado":
      if (msg.estado) aplicarPosiciones({ estado: msg.estado });
      break;
    case "final":
      if (msg.resultado) setResultadoFinal(msg.resultado);
      break;
    case "boleto_liquidado":
    case "cobro":
      if (msg.boleto_id && msg.pago !== undefined) {
        actualizarBoletoLiquidado(msg.boleto_id, msg.pago);
        abonarSaldo(msg.pago);
        refrescarSaldoServidor();
      }
      break;
    case "pong":
      if (ultimoPingTime > 0) {
        setConexion("en_vivo", Math.max(1, Date.now() - ultimoPingTime));
      }
      break;
    default:
      break;
  }
}

let timerSaldo = null;
function refrescarSaldoServidor() {
  // El servidor es la fuente de verdad del saldo (Plan §6)
  clearTimeout(timerSaldo);
  timerSaldo = setTimeout(async () => {
    const token = get().jugador?.token;
    if (!token) return;
    try {
      setJugador(await getJugadorMe(token));
    } catch {
      /* se reintenta en el siguiente cobro */
    }
  }, 800);
}

function abrir() {
  if (!carreraId) return;
  setConexion(intentos === 0 ? "conectando" : "reconectando");

  try {
    socket = new WebSocket(wsUrl(carreraId));
  } catch {
    programarReconexion();
    return;
  }

  socket.onopen = () => {
    intentos = 0;
    setConexion("en_vivo", 0);
    iniciarPing();
    const token = get().jugador?.token;
    if (token && socket.readyState === WebSocket.OPEN) {
      socket.send(JSON.stringify({ tipo: "auth", token }));
    }
  };

  socket.onmessage = (event) => {
    try {
      procesarMensaje(JSON.parse(event.data));
    } catch {
      console.error("Mensaje WebSocket inválido");
    }
  };

  socket.onerror = () => setConexion("sin_conexion");

  socket.onclose = () => {
    detenerPing();
    if (!cerradaPorUsuario) programarReconexion();
  };
}

function programarReconexion() {
  setConexion("reconectando");
  clearTimeout(timerReconexion);
  const base = Math.min(10000, 500 * 2 ** intentos);
  const espera = base * (0.5 + Math.random() / 2);
  intentos += 1;
  timerReconexion = setTimeout(abrir, espera);
}

function iniciarPing() {
  detenerPing();
  timerPing = setInterval(() => {
    if (socket && socket.readyState === WebSocket.OPEN) {
      ultimoPingTime = Date.now();
      socket.send(JSON.stringify({ tipo: "ping" }));
    }
  }, 5000);
}

function detenerPing() {
  clearInterval(timerPing);
  timerPing = null;
}

export function conectar(id) {
  if (carreraId === id && socket && (socket.readyState === WebSocket.OPEN || socket.readyState === WebSocket.CONNECTING)) {
    return;
  }
  desconectar();
  carreraId = id;
  intentos = 0;
  cerradaPorUsuario = false;
  abrir();
}

export function desconectar() {
  cerradaPorUsuario = true;
  clearTimeout(timerReconexion);
  detenerPing();
  if (socket) {
    socket.onclose = null;
    socket.close();
    socket = null;
  }
  carreraId = null;
  setConexion("sin_conexion");
}
