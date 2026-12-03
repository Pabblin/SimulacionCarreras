import { request } from "./http.js";

export const getResultados = () => request("/resultados");

export const getResultado = (carreraId) =>
  request(`/resultados/${encodeURIComponent(carreraId)}`);
