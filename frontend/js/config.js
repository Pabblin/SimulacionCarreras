// Configuración de comunicación — rutas relativas, mismo origen (Plan §11)
export const API_BASE = "/api";

export function wsUrl(carreraId) {
  const protocolo = location.protocol === "https:" ? "wss:" : "ws:";
  return `${protocolo}//${location.host}/ws/carreras/${encodeURIComponent(carreraId)}`;
}

export const STORAGE_TOKEN = "neogp_jugador_token";
