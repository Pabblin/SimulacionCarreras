import { request } from "./http.js";

export const getCatalogo = () => request("/catalogo");

export const getCarreras = () => request("/carreras");

export const getCarrera = (id) => request(`/carreras/${encodeURIComponent(id)}`);

export const crearCarrera = (params) =>
  request("/carreras", { method: "POST", body: params });

export const forzarSalida = (id) =>
  request(`/carreras/${encodeURIComponent(id)}/salida`, { method: "POST" });

export const getPiloto = (carreraId, dorsal) =>
  request(`/carreras/${encodeURIComponent(carreraId)}/pilotos/${dorsal}`);

export const getProcesos = (carreraId, adminToken) =>
  request(`/carreras/${encodeURIComponent(carreraId)}/procesos`, { token: adminToken });
