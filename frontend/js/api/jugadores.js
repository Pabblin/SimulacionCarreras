import { request } from "./http.js";

export const registrarJugador = (nombre, saldoInicial = 10000) =>
  request("/jugadores", {
    method: "POST",
    body: { nombre, saldo_inicial: saldoInicial },
  });

export const getJugadorMe = (token) => request("/jugadores/me", { token });
