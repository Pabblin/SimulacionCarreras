import { API_BASE } from "../config.js";

// Envoltura nativa de fetch: cabeceras, token, parseo JSON y errores (Plan §5.1)
export async function request(path, options = {}) {
  const headers = new Headers(options.headers || {});
  if (options.body !== undefined && !headers.has("Content-Type")) {
    headers.set("Content-Type", "application/json");
  }
  if (options.token) {
    headers.set("Authorization", `Bearer ${options.token}`);
  }
  if (options.idempotencyKey) {
    headers.set("Idempotency-Key", options.idempotencyKey);
  }

  let res;
  try {
    res = await fetch(`${API_BASE}${path}`, {
      method: options.method || "GET",
      headers,
      body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
    });
  } catch {
    const err = new Error("Sin conexión con el servidor");
    err.status = 0;
    throw err;
  }

  let data = null;
  const texto = await res.text();
  try {
    data = texto ? JSON.parse(texto) : null;
  } catch {
    data = texto;
  }

  if (!res.ok) {
    const mensaje =
      (data && typeof data === "object" && (data.error || data.mensaje)) ||
      `Error ${res.status}`;
    const err = new Error(typeof mensaje === "string" ? mensaje : JSON.stringify(mensaje));
    err.status = res.status;
    err.data = data;
    throw err;
  }

  return data;
}
