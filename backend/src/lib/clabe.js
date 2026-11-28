/**
 * Validación local de una CLABE (18 dígitos): el último es un dígito de control que se calcula con los
 * primeros 17 (pesos 3-7-1 repetidos, cada producto módulo 10). Detecta errores de captura, no prueba
 * que la cuenta exista ni de quién es: eso lo confirma pey (ver ownerService.verify).
 */
const WEIGHTS = [3, 7, 1];

export function clabeControlDigit(first17) {
  let sum = 0;
  for (let i = 0; i < 17; i++) sum += (Number(first17[i]) * WEIGHTS[i % 3]) % 10;
  return (10 - (sum % 10)) % 10;
}

export function isValidClabe(clabe) {
  return typeof clabe === "string" && /^\d{18}$/.test(clabe) && clabeControlDigit(clabe) === Number(clabe[17]);
}
