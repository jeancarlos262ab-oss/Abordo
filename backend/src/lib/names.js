/** Palabras que no identifican a nadie (artículos y tipos de sociedad). */
const NOISE = new Set(["DE", "DEL", "LA", "LAS", "LOS", "EL", "Y", "E", "SA", "CV", "SAPI", "SAS", "RL", "SC", "AC", "SPR", "SOFOM", "ENR"]);

/** MAYÚSCULAS, sin acentos ni signos, sin ruido; solo palabras de 2+ letras. */
export function nameTokens(name) {
  return new Set(
    String(name ?? "")
      .normalize("NFD")
      .replace(/\p{M}/gu, "")
      .toUpperCase()
      .replace(/[^A-Z0-9]+/g, " ")
      .split(" ")
      .filter((t) => t.length >= 2 && !NOISE.has(t)),
  );
}

/**
 * ¿Es el mismo nombre? Todas las palabras del nombre más corto deben estar en el más largo, así
 * "Lucía Romero" coincide con "ROMERO GARCIA LUCIA" sin importar el orden. Exige 2+ palabras para que
 * un nombre de una sola palabra ("Juan") no coincida con cualquiera.
 */
export function namesMatch(a, b) {
  const x = nameTokens(a);
  const y = nameTokens(b);
  const [small, large] = x.size <= y.size ? [x, y] : [y, x];
  return small.size >= 2 && [...small].every((t) => large.has(t));
}
