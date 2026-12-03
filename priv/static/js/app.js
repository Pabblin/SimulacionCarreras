// Punto de entrada por página: dispatch según data-page
import { inicializarJugador } from "./state/jugador.js";

const PAGINAS = {
  lobby: () => import("./pages/lobby.js").then((m) => m.initLobby),
  carrera: () => import("./pages/carrera.js").then((m) => m.initEnVivo),
  bookie: () => import("./pages/bookie.js").then((m) => m.initBookie),
  piloto: () => import("./pages/piloto.js").then((m) => m.initPiloto),
  resultado: () => import("./pages/resultado.js").then((m) => m.initResultado),
};

async function arrancar() {
  const pagina = document.body.dataset.page || "lobby";
  await inicializarJugador();
  const factory = PAGINAS[pagina];
  if (!factory) {
    console.error("Página desconocida:", pagina);
    return;
  }
  const init = await factory();
  init();
}

arrancar();
