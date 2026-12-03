import { request } from "./http.js";

export const getMercados = (carreraId) =>
  request(`/carreras/${encodeURIComponent(carreraId)}/mercados`);

// Errores esperados: 401, 402, 409 (cuota cambiada), 422, 429 (Plan §6)
export const sellarBoleto = (token, boletoReq, idempotencyKey) =>
  request("/boletos", {
    method: "POST",
    token,
    idempotencyKey,
    body: boletoReq,
  });

export const getBoletos = (token) => request("/boletos", { token });

export const getBoleto = (id, token) =>
  request(`/boletos/${encodeURIComponent(id)}`, { token });
