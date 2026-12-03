// Formato canónico: dinero en enteros N-yen, cuotas en centésimas (Plan §6)

export function formatoDinero(nYen) {
  if (typeof nYen !== "number" || isNaN(nYen)) return "0 ¥";
  const entero = Math.round(nYen).toString();
  const conSeparador = entero.replace(/\B(?=(\d{3})+(?!\d))/g, ".");
  return `${conSeparador} ¥`;
}

export function formatoCuota(cuotaCentesimas) {
  if (!cuotaCentesimas || cuotaCentesimas <= 0) return "0.00";
  return (cuotaCentesimas / 100).toFixed(2);
}

// (a*b + 50) div 100 — idéntico a mercados:multiplicar_cuotas/1 (Plan §6)
export function multiplicarCuotas(cuotas) {
  if (!cuotas || cuotas.length === 0) return 100;
  if (cuotas.length === 1) return cuotas[0];
  return cuotas.reduce((acc, curr) => Math.floor((acc * curr + 50) / 100));
}

export function calcularGanancia(importe, cuotaTotal) {
  if (!importe || !cuotaTotal) return 0;
  return Math.floor((importe * cuotaTotal) / 100);
}

export function formatoTiempoVuelta(segundos) {
  if (segundos === undefined || segundos === null || segundos <= 0) return "--:--.---";
  const mins = Math.floor(segundos / 60);
  const secs = segundos % 60;
  const secsStr = secs.toFixed(2).padStart(5, "0");
  return mins > 0 ? `${mins}:${secsStr}` : `${secsStr}s`;
}

export function formatoVelocidad(kmh) {
  if (typeof kmh !== "number" || isNaN(kmh)) return "0.0 KM/H";
  return `${kmh.toFixed(1)} KM/H`;
}

export function dorsalFmt(dorsal) {
  const n = Number(dorsal);
  return isNaN(n) ? `#${dorsal}` : `#${n < 10 ? "0" + n : n}`;
}

export function horaLocal(ms) {
  return new Date(ms).toLocaleTimeString("es-ES", {
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  });
}
