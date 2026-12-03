import { request } from "./http.js";

// Acciones de caos de procesos: kill_piloto | kill_fsm | kill_pista | kill_eventos | kill_cuotas
export const inyectarCaos = (carreraId, accion, dorsal, adminToken) =>
  request(`/carreras/${encodeURIComponent(carreraId)}/caos`, {
    method: "POST",
    token: adminToken,
    body: dorsal === undefined ? { accion } : { accion, dorsal },
  });

// Eventos de pista: bandera_amarilla | aceite | lluvia | lluvia_acida | colision
export const inyectarEvento = (carreraId, evento, adminToken) =>
  request(`/carreras/${encodeURIComponent(carreraId)}/eventos`, {
    method: "POST",
    token: adminToken,
    body: evento,
  });

export const getResultados = () => request("/resultados");

export const getResultado = (carreraId) =>
  request(`/resultados/${encodeURIComponent(carreraId)}`);
