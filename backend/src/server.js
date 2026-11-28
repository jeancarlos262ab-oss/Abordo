import { createApp } from "./app.js";
import { loadConfig } from "./config.js";
import { openDatabase } from "./db/index.js";

const config = loadConfig();

let db;
try {
  db = await openDatabase({ url: config.database.url, ssl: config.database.ssl, poolMax: config.database.poolMax });
} catch (err) {
  console.error("No se pudo conectar o migrar la base de datos:", err.message);
  process.exit(1);
}

const app = createApp({ config, db });
const server = app.listen(config.port, () => console.log(`ABORDO API en :${config.port} (pey: ${config.pey.mode})`));

// Verificación automática de dueños: reintenta a quienes quedaron pendientes (pey caído, cuentas anteriores a la
// verificación). Es idempotente, así que varias instancias corriéndolo a la vez no se estorban.
let sweeping = false;
const sweep = async () => {
  if (sweeping) return;
  sweeping = true;
  try {
    await app.locals.verifyPendingOwners();
  } catch (err) {
    console.error("Verificación automática de dueños:", err.message);
  } finally {
    sweeping = false;
  }
};
const sweepTimer = config.ownerVerifyIntervalMs > 0 ? setInterval(sweep, config.ownerVerifyIntervalMs) : null;
sweepTimer?.unref();
if (sweepTimer) setTimeout(sweep, 5_000).unref(); // primera vuelta poco después de arrancar

let closing = false;
const shutdown = (signal) => {
  if (closing) return;
  closing = true;
  if (sweepTimer) clearInterval(sweepTimer);
  console.log(`${signal}: cerrando…`);
  setTimeout(() => process.exit(1), 10_000).unref(); // por si algo se queda colgado
  server.close(async () => {
    await db.close().catch(() => {});
    process.exit(0);
  });
  server.closeIdleConnections(); // conexiones keep-alive ociosas no deben retrasar el apagado
};
process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));
