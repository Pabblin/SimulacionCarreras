// Normalización de estado de carrera → etiqueta visual + destino de navegación.
// parrilla = PROGRAMADA (apostable, sin largar) | en_curso/bandera = EN CURSO | final = TERMINADA
export function infoEstado(estado) {
  switch (estado) {
    case "parrilla":
      return { clave: "programada", etiqueta: "PROGRAMADA", badge: "badge-acid", destino: "bookie" };
    case "en_curso":
    case "bandera":
      return { clave: "en_curso", etiqueta: "EN CURSO", badge: "badge-cyan", destino: "live" };
    case "final":
      return { clave: "terminada", etiqueta: "TERMINADA", badge: "badge-ice", destino: "resultado" };
    case "detenida":
      return { clave: "detenida", etiqueta: "DETENIDA", badge: "badge-blood-soft", destino: "live" };
    default:
      return { clave: estado || "?", etiqueta: String(estado || "?").toUpperCase(), badge: "badge-muted", destino: "live" };
  }
}

export function urlPara(clave, id, dorsal) {
  const q = encodeURIComponent(id);
  switch (clave) {
    case "bookie":
      return `/pages/bookie.html?id=${q}`;
    case "resultado":
      return `/pages/resultado.html?id=${q}`;
    case "piloto":
      return `/pages/piloto.html?id=${q}&dorsal=${dorsal}`;
    case "live":
    default:
      return `/pages/carrera.html?id=${q}`;
  }
}
