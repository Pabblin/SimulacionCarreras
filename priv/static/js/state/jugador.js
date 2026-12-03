import { get, setJugador } from "./store.js";
import { STORAGE_TOKEN } from "../config.js";
import { getJugadorMe, registrarJugador } from "../api/jugadores.js";

// Sesión de jugador en sessionStorage; el token se mantiene en memoria/sesión (Plan §11)
export async function inicializarJugador() {
  if (get().jugador) return get().jugador;
  const stored = sessionStorage.getItem(STORAGE_TOKEN);
  if (stored) {
    try {
      const j = await getJugadorMe(stored);
      setJugador(j);
      return j;
    } catch (err) {
      if (err.status === 401) sessionStorage.removeItem(STORAGE_TOKEN);
    }
  }
  try {
    const nuevo = await registrarJugador("Apostador Anónimo", 10000);
    sessionStorage.setItem(STORAGE_TOKEN, nuevo.token);
    setJugador(nuevo);
    return nuevo;
  } catch (err) {
    console.error("No se pudo iniciar sesión de jugador:", err);
    return null;
  }
}
