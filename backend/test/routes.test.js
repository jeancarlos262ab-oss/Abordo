import assert from "node:assert/strict";
import { after, before, describe, it } from "node:test";
import { createApp } from "../src/app.js";
import { loadConfig } from "../src/config.js";
import { createTestDatabase } from "./helpers/db.js";

process.env.NODE_ENV = "test";
const config = loadConfig({ NODE_ENV: "test", PEY_MOCK_PAY_DELAY_SECONDS: "0" });

let server, base, db;
const call = async (method, path, { token, body } = {}) => {
  const res = await fetch(base + path, {
    method,
    headers: { "content-type": "application/json", ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  return { status: res.status, body: res.status === 204 ? null : await res.json() };
};

before(async () => {
  db = await createTestDatabase();
  server = createApp({ config, db, log: { error() {} } }).listen(0);
  base = `http://127.0.0.1:${server.address().port}`;
});
after(async () => { server.close(); await db.close(); });

const points = [
  { lat: 19.4326, lng: -99.1332, name: "Zócalo" },
  { lat: 19.4352, lng: -99.1412, name: "Bellas Artes" },
  { lat: 19.4204, lng: -99.1819, name: "Chapultepec" },
];

describe("rutas con mapa", () => {
  let owner, other, route;

  it("un dueño sin verificar no puede crear rutas", async () => {
    const r = await call("POST", "/api/auth/register-owner", { body: { name: "Lucía Romero", login: "lucia", secret: "contraseña-segura" } });
    owner = r.body.token;
    assert.equal((await call("POST", "/api/owner/routes", { token: owner, body: { name: "Ruta 5", points } })).status, 403);
    const s = await call("PUT", "/api/owner/settings", { token: owner, body: { businessName: "Combis Lucía", clabe: "012180000000000015", peyApiKey: "pey_key_abcdef1234", peyApiSecret: "pey_secret_123456" } });
    assert.equal(s.status, 200);
  });

  it("crea una ruta con inicio, paradas y fin", async () => {
    const r = await call("POST", "/api/owner/routes", { token: owner, body: { name: "Ruta 5", points } });
    assert.equal(r.status, 201);
    route = r.body;
    assert.deepEqual(route.stops.map((s) => s.kind), ["start", "stop", "end"]);
    assert.deepEqual(route.routePath[0], [19.4326, -99.1332]);
    assert.equal(route.ownerId, undefined);
  });

  it("guarda el trazo por calles y lo devuelve tal cual; sin trazo usa los puntos", async () => {
    // Trazo denso (como el que calcula la app siguiendo las calles), mucho más pesado que 50 kb.
    const dense = Array.from({ length: 3000 }, (_, i) => [19.4326 - i * 0.00001, -99.1332 - i * 0.00001]);
    const r = await call("POST", "/api/owner/routes", { token: owner, body: { name: "Ruta calles", points, routePath: dense } });
    assert.equal(r.status, 201);
    assert.equal(r.body.routePath.length, 3000);
    assert.deepEqual(r.body.routePath[1], dense[1]);
    const id = r.body.id;
    // Renombrar conserva el trazo.
    const renamed = await call("PATCH", `/api/owner/routes/${id}`, { token: owner, body: { name: "Ruta calles 2" } });
    assert.equal(renamed.body.routePath.length, 3000);
    // Cambiar los puntos sin mandar trazo nuevo lo descarta: vuelve a los puntos.
    const moved = await call("PATCH", `/api/owner/routes/${id}`, { token: owner, body: { points: points.slice(0, 2) } });
    assert.equal(moved.body.routePath.length, 2);
    // Un trazo fuera de México o demasiado largo se rechaza.
    assert.equal((await call("POST", "/api/owner/routes", { token: owner, body: { name: "Y", points, routePath: [[51.5, -0.12], [51.6, -0.13]] } })).status, 400);
    assert.equal((await call("DELETE", `/api/owner/routes/${id}`, { token: owner })).status, 204);
  });

  it("valida los puntos y el nombre repetido", async () => {
    const bad = (p) => call("POST", "/api/owner/routes", { token: owner, body: { name: "X", points: p } });
    assert.equal((await bad([points[0]])).status, 400); // un solo punto
    assert.equal((await bad([points[0], { lat: 51.5, lng: -0.12 }])).status, 400); // fuera de México
    assert.equal((await call("POST", "/api/owner/routes", { token: owner, body: { name: "ruta 5", points } })).status, 409);
  });

  it("liga una unidad a la ruta y toma su nombre", async () => {
    const u = await call("POST", "/api/owner/units", { token: owner, body: { label: "Unidad 14", routeId: route.id, fareCents: 1200 } });
    assert.equal(u.status, 201);
    assert.equal(u.body.route, "Ruta 5");
    assert.equal(u.body.routeId, route.id);
    assert.equal((await call("POST", "/api/owner/units", { token: owner, body: { label: "Sin ruta" } })).status, 400);
    const info = await call("GET", `/api/public/units/${u.body.code}`);
    assert.equal(info.body.routePath.length, 3);
    const list = await call("GET", "/api/owner/routes", { token: owner });
    assert.equal(list.body.routes[0].units, 1);
  });

  it("el mapa público lista las rutas de dueños verificados", async () => {
    const pub = await call("GET", "/api/public/routes");
    assert.equal(pub.status, 200);
    assert.equal(pub.body.routes.length, 1);
    assert.equal(pub.body.routes[0].name, "Ruta 5");
    assert.equal(pub.body.routes[0].units, 1);
    assert.equal(pub.body.routes[0].ownerId, undefined);
  });

  it("otro dueño no puede tocar la ruta; renombrar actualiza las unidades", async () => {
    const o = await call("POST", "/api/auth/register-owner", { body: { name: "Pedro Gómez", login: "pedro", secret: "contraseña-segura" } });
    other = o.body.token;
    await call("PUT", "/api/owner/settings", { token: other, body: { businessName: "Pedro Gómez", clabe: "012180000000000028", peyApiKey: "pey_key_zzzzzz9999", peyApiSecret: "pey_secret_999999" } });
    assert.equal((await call("PATCH", `/api/owner/routes/${route.id}`, { token: other, body: { name: "Hackeada" } })).status, 404);
    assert.equal((await call("PATCH", `/api/owner/routes/${route.id}`, { token: owner, body: { name: "Ruta 5 Express" } })).status, 200);
    const units = await call("GET", "/api/owner/units", { token: owner });
    assert.equal(units.body.units[0].route, "Ruta 5 Express");
  });

  it("al borrar la ruta desaparece del mapa y la unidad conserva su nombre", async () => {
    assert.equal((await call("DELETE", `/api/owner/routes/${route.id}`, { token: owner })).status, 204);
    assert.equal((await call("GET", "/api/public/routes")).body.routes.length, 0);
    const units = await call("GET", "/api/owner/units", { token: owner });
    assert.equal(units.body.units[0].route, "Ruta 5 Express");
    assert.equal(units.body.units[0].routeId, null);
  });
});
