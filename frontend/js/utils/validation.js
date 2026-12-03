// Validaciones de entrada en cliente (el servidor es la fuente de verdad)

export function importeValido(n) {
  return Number.isInteger(n) && n >= 100;
}

export function dorsalValido(n) {
  return Number.isInteger(n) && n >= 1 && n <= 99;
}

export function clampEntero(valor, min, max, porDefecto) {
  const n = parseInt(valor, 10);
  if (isNaN(n)) return porDefecto;
  return Math.max(min, Math.min(max, n));
}

export function generarIdempotencyKey() {
  return `idemp_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`;
}
