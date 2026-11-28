const R = 6_371_000; // radio de la Tierra, metros
const rad = (d) => (d * Math.PI) / 180;

/** Distancia en metros entre dos coordenadas. */
export function haversineM(lat1, lng1, lat2, lng2) {
  const dLat = rad(lat2 - lat1);
  const dLng = rad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(a));
}

/** Rumbo (0-360°, 0 = norte, sentido del reloj) de la recta que va del punto 1 al 2. */
export function bearingDeg(lat1, lng1, lat2, lng2) {
  const y = Math.sin(rad(lng2 - lng1)) * Math.cos(rad(lat2));
  const x = Math.cos(rad(lat1)) * Math.sin(rad(lat2)) - Math.sin(rad(lat1)) * Math.cos(rad(lat2)) * Math.cos(rad(lng2 - lng1));
  return ((Math.atan2(y, x) * 180) / Math.PI + 360) % 360;
}

/**
 * Distancia mínima en metros de un punto a un trazo `[[lat, lng], ...]`.
 * Proyección plana local (equirectangular): sobra de exacta para distancias de decenas o cientos de metros.
 */
export function distanceToPathM(lat, lng, path) {
  if (!Array.isArray(path) || path.length === 0) return null;
  const kx = 111_320 * Math.cos(rad(lat)); // metros por grado de longitud en esta latitud
  const ky = 110_540; // metros por grado de latitud
  const px = (lng) => (lng - lng0) * kx;
  const py = (lt) => (lt - lat) * ky;
  const lng0 = lng;
  let best = Infinity;
  for (let i = 0; i < path.length; i++) {
    const ax = px(path[i][1]);
    const ay = py(path[i][0]);
    if (i === path.length - 1 && path.length > 1) break;
    const bx = i + 1 < path.length ? px(path[i + 1][1]) : ax;
    const by = i + 1 < path.length ? py(path[i + 1][0]) : ay;
    const dx = bx - ax;
    const dy = by - ay;
    const len2 = dx * dx + dy * dy;
    // El punto está en (0,0): t = proyección sobre el segmento, acotada a [0,1].
    const t = len2 === 0 ? 0 : Math.max(0, Math.min(1, -(ax * dx + ay * dy) / len2));
    best = Math.min(best, Math.hypot(ax + t * dx, ay + t * dy));
  }
  if (path.length === 1) best = Math.hypot(px(path[0][1]), py(path[0][0]));
  return best;
}
