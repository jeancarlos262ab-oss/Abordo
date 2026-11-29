import assert from "node:assert/strict";
import { after, before, describe, it } from "node:test";
import { createHmac } from "node:crypto";
import { createApp } from "../src/app.js";
import { clabeControlDigit, isValidClabe } from "../src/lib/clabe.js";
import { namesMatch } from "../src/lib/names.js";
import { AppError } from "../src/lib/errors.js";
import { MockPeyClient } from "../src/pey/MockPeyClient.js";
import { loadConfig } from "../src/config.js";
import { createTestDatabase } from "./helpers/db.js";
import { dayRangeUtc, hourMx, monthRangeUtc, todayMx } from "../src/lib/time.js";

process.env.NODE_ENV = "test";
const config = loadConfig({ NODE_ENV: "test", PEY_MOCK_PAY_DELAY_SECONDS: "0" });

let server, base, db;
const call = async (method, path, { token, body, at = base } = {}) => {
  const res = await fetch(at + path, {
    method,
    headers: { "content-type": "application/json", ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  return { status: res.status, body: res.status === 204 ? null : await res.json() };
};

/** Da de alta un chofer del dueño y le abre turno en la unidad (sin chofer en ruta no se puede pagar el pasaje). */
const openShift = async (ownerToken, unitId, login, at = base) => {
  const d = await call("POST", "/api/owner/drivers", { at, token: ownerToken, body: { name: `Chofer ${login}`, login, pin: "1234" } });
  assert.equal(d.status, 201);
  const token = (await call("POST", "/api/auth/login", { at, body: { login: d.body.login, secret: "1234", role: "driver" } })).body.token;
  assert.equal((await call("POST", "/api/driver/shift", { at, token, body: { unitId } })).status, 201);
  return token;
};

before(async () => {
  db = await createTestDatabase();
  server = createApp({ config, db, log: { error() {} } }).listen(0);
  base = `http://127.0.0.1:${server.address().port}`;
});
after(async () => { server.close(); await db.close(); });

describe("time", () => {
  it("calcula el día en hora de México", () => {
    assert.deepEqual(dayRangeUtc("2026-11-14"), { from: "2026-11-14T06:00:00.000Z", to: "2026-11-15T06:00:00.000Z" });
    assert.equal(hourMx("2026-11-14T06:30:00.000Z"), 0);
    assert.equal(todayMx(new Date("2026-11-20T03:00:00Z")), "2026-11-19");
    assert.deepEqual(monthRangeUtc(new Date("2026-12-15T12:00:00Z")), { from: "2026-12-01T06:00:00.000Z", to: "2027-01-01T06:00:00.000Z" });
    assert.deepEqual(monthRangeUtc(new Date("2026-12-01T03:00:00Z")), { from: "2026-11-01T06:00:00.000Z", to: "2026-12-01T06:00:00.000Z" }); // aún es 30-nov en México
  });
});

describe("flujo completo ABORDO", () => {
  let owner, driver, unit;

  it("registra dueño y configura cuenta", async () => {
    const r = await call("POST", "/api/auth/register-owner", { body: { name: "Lucía Romero", login: "lucia", secret: "contraseña-segura" } });
    assert.equal(r.status, 201);
    owner = r.body.token;
    const s = await call("PUT", "/api/owner/settings", { token: owner, body: { businessName: "Combis Lucía", clabe: "012180000000000015", peyApiKey: "pey_key_abcdef1234", peyApiSecret: "pey_secret_123456" } });
    assert.equal(s.status, 200);
    assert.deepEqual([s.body.peyConfigured, s.body.peyKeyHint], [true, "••••1234"]);
    assert.ok(!JSON.stringify(s.body).includes("abcdef"), "no debe regresar la llave");
    const raw = (await db.query("SELECT pey_api_key_enc FROM owner_settings")).rows[0].pey_api_key_enc;
    assert.ok(!raw.includes("abcdef"), "la llave debe estar cifrada en la base");
  });

  it("crea unidad y chofer; valida datos", async () => {
    const u = await call("POST", "/api/owner/units", { token: owner, body: { label: "Unidad 14", route: "Ruta 52", fareCents: 1200 } });
    assert.equal(u.status, 201);
    unit = u.body;
    assert.match(unit.code, /^\d{6}$/);
    assert.equal((await call("POST", "/api/owner/units", { token: owner, body: { label: "", route: "x" } })).status, 400);
    const d = await call("POST", "/api/owner/drivers", { token: owner, body: { name: "Marcos Peña", login: "marcos", pin: "1234" } });
    assert.equal(d.status, 201);
    assert.equal((await call("POST", "/api/owner/drivers", { token: owner, body: { name: "Otro", login: "MARCOS", pin: "1234" } })).status, 409);
  });

  it("separa permisos por rol", async () => {
    const l = await call("POST", "/api/auth/login", { body: { login: "marcos", secret: "1234", role: "driver" } });
    assert.equal(l.status, 200);
    driver = l.body.token;
    assert.equal((await call("GET", "/api/owner/units", { token: driver })).status, 403);
    assert.equal((await call("GET", "/api/driver/shift", { token: owner })).status, 403);
    assert.equal((await call("GET", "/api/driver/shift")).status, 401);
    assert.equal((await call("POST", "/api/auth/login", { body: { login: "marcos", secret: "0000", role: "driver" } })).status, 401);
  });

  it("cada entrada solo acepta a los usuarios de su rol", async () => {
    // El chofer "marcos" con su PIN correcto, pero por la entrada del dueño o del pasajero: rechazado.
    for (const role of ["owner", "passenger"]) {
      const r = await call("POST", "/api/auth/login", { body: { login: "marcos", secret: "1234", role } });
      assert.equal(r.status, 401);
      assert.equal(r.body.error.message, "Usuario o contraseña incorrectos.");
    }
    // Sin indicar la entrada tampoco se puede entrar.
    assert.equal((await call("POST", "/api/auth/login", { body: { login: "marcos", secret: "1234" } })).status, 400);
  });

  it("el chofer abre turno y el pasajero paga", async () => {
    const units = await call("GET", "/api/driver/units", { token: driver });
    assert.equal(units.body.units.length, 1);
    assert.equal((await call("POST", "/api/driver/shift", { token: driver, body: { unitId: unit.id } })).status, 201);
    assert.equal((await call("POST", "/api/driver/shift", { token: driver, body: { unitId: unit.id } })).status, 409);

    const info = await call("GET", `/api/public/units/${unit.code}`);
    assert.deepEqual([info.body.label, info.body.fareCents, info.body.acceptsPayments], ["Unidad 14", 1200, true]);

    const c = await call("POST", `/api/public/units/${unit.code}/charges`, { body: {} });
    assert.equal(c.status, 201);
    assert.equal(c.body.amountCents, 1200);
    const polled = await call("GET", `/api/public/charges/${c.body.id}`);
    assert.equal(polled.body.status, "paid"); // el mock paga al instante con delay 0
    assert.equal((await call("GET", `/api/public/charges/${c.body.id}`)).body.status, "paid"); // idempotente

    const news = await call("GET", "/api/driver/shift/payments?afterSeq=0", { token: driver });
    assert.equal(news.body.payments.length, 1);
    assert.equal((await call("GET", `/api/driver/shift/payments?afterSeq=${news.body.latestSeq}`, { token: driver })).body.payments.length, 0);
    const shift = await call("GET", "/api/driver/shift", { token: driver });
    assert.deepEqual(shift.body.totals, { count: 1, amountCents: 1200 });
  });

  it("sin chofer en ruta no se puede pagar el pasaje, y la app lo sabe", async () => {
    const other = (await call("POST", "/api/owner/units", { token: owner, body: { label: "Unidad 15", route: "Ruta 52", fareCents: 1200 } })).body;
    const info = await call("GET", `/api/public/units/${other.code}`);
    assert.deepEqual([info.body.inService, info.body.acceptsPayments], [false, false]);
    const c = await call("POST", `/api/public/units/${other.code}/charges`, { body: {} });
    assert.equal(c.status, 409);
    assert.equal(c.body.error.code, "unit_not_in_service");
    assert.equal((await db.query("SELECT COUNT(*)::int AS n FROM charges WHERE unit_id = $1", [other.id])).rows[0].n, 0, "no debe quedar ningún cobro");
    assert.equal((await call("GET", `/api/public/units/${unit.code}`)).body.inService, true);
  });

  it("el dueño ve el cuadre del día", async () => {
    const s = await call("GET", "/api/owner/reports/summary", { token: owner });
    assert.equal(s.body.totalCents, 1200);
    assert.equal(s.body.byDriver[0].name, "Marcos Peña");
    assert.equal(s.body.byUnit[0].name, "Unidad 14");
    assert.equal(s.body.hourly.length, 24);
    const h = await call("GET", "/api/owner/charges", { token: owner });
    assert.equal(h.body.total, 1);
  });

  it("al cerrar el turno la unidad deja de recibir pagos", async () => {
    const end = await call("DELETE", "/api/driver/shift", { token: driver });
    assert.equal(end.body.totals.amountCents, 1200);
    const info = await call("GET", `/api/public/units/${unit.code}`);
    assert.deepEqual([info.body.inService, info.body.acceptsPayments], [false, false]);
    const c = await call("POST", `/api/public/units/${unit.code}/charges`, { body: {} });
    assert.equal(c.status, 409);
    assert.equal(c.body.error.code, "unit_not_in_service");
    const s = await call("GET", "/api/owner/reports/summary", { token: owner });
    assert.equal(s.body.totalCents, 1200); // nada se cobró sin chofer
  });

  it("rechaza unidades inexistentes y desactivadas", async () => {
    assert.equal((await call("GET", "/api/public/units/999999")).status, 404);
    await call("PATCH", `/api/owner/units/${unit.id}`, { token: owner, body: { active: false } });
    assert.equal((await call("POST", `/api/public/units/${unit.code}/charges`, { body: {} })).status, 404);
  });
});

describe("webhook de pey (modo mock)", () => {
  it("ignora referencias desconocidas", async () => {
    const res = await fetch(`${base}/api/webhooks/pey`, { method: "POST", body: JSON.stringify({ peyRef: "x", status: "paid" }) });
    assert.equal(res.status, 204);
  });
});

describe("webhook de pey (modo live)", () => {
  it("exige firma válida", async () => {
    const liveCfg = loadConfig({ NODE_ENV: "test", PEY_MODE: "live", PEY_WEBHOOK_SECRET: "s3cret" });
    const liveDb = await createTestDatabase();
    const srv = createApp({ config: liveCfg, db: liveDb, log: { error() {} } }).listen(0);
    const url = `http://127.0.0.1:${srv.address().port}/api/webhooks/pey`;
    const body = JSON.stringify({ id: "abc", estatus: "PAID" });
    try {
      assert.equal((await fetch(url, { method: "POST", body, headers: { "x-pey-signature": "mala" } })).status, 401);
      const sig = createHmac("sha256", "s3cret").update(body).digest("hex");
      assert.equal((await fetch(url, { method: "POST", body, headers: { "x-pey-signature": sig } })).status, 204);
    } finally { srv.close(); await liveDb.close(); }
  });
});

describe("concurrencia y bordes (Postgres)", () => {
  let owner, d1, d2, u1, u2;
  const sql = async (q, p) => (await db.query(q, p)).rows;

  before(async () => {
    owner = (await call("POST", "/api/auth/register-owner", { body: { name: "Dueño Dos", login: "dueno2", secret: "contraseña-segura" } })).body.token;
    await call("PUT", "/api/owner/settings", { token: owner, body: { clabe: "012180000000000028", peyApiKey: "pey_key_abcdef1234", peyApiSecret: "pey_secret_123456" } });
    u1 = (await call("POST", "/api/owner/units", { token: owner, body: { label: "U1", route: "R1", fareCents: 1000 } })).body;
    u2 = (await call("POST", "/api/owner/units", { token: owner, body: { label: "U2", route: "R2", fareCents: 2000 } })).body;
    for (const login of ["cho1", "cho2"]) await call("POST", "/api/owner/drivers", { token: owner, body: { name: `Chofer ${login}`, login, pin: "1234" } });
    d1 = (await call("POST", "/api/auth/login", { body: { login: "cho1", secret: "1234", role: "driver" } })).body.token;
    d2 = (await call("POST", "/api/auth/login", { body: { login: "cho2", secret: "1234", role: "driver" } })).body.token;
  });

  it("registros simultáneos con el mismo usuario: uno gana, el otro recibe 409 (no 500)", async () => {
    const body = { name: "Carrera", login: "Carrera", secret: "contraseña-segura" };
    const rs = await Promise.all([1, 2, 3, 4].map(() => call("POST", "/api/auth/register-owner", { body })));
    assert.deepEqual(rs.map((r) => r.status).sort(), [201, 409, 409, 409]);
    assert.equal((await call("POST", "/api/auth/login", { body: { login: "CARRERA", secret: "contraseña-segura", role: "owner" } })).status, 200); // login sin distinguir mayúsculas
  });

  it("turnos simultáneos: un chofer no abre dos y una unidad no tiene dos choferes", async () => {
    const same = await Promise.all([1, 2, 3].map(() => call("POST", "/api/driver/shift", { token: d1, body: { unitId: u1.id } })));
    assert.deepEqual(same.map((r) => r.status).sort(), [201, 409, 409]);
    const rival = await Promise.all([call("POST", "/api/driver/shift", { token: d2, body: { unitId: u1.id } }), call("POST", "/api/driver/shift", { token: d2, body: { unitId: u1.id } })]);
    assert.ok(rival.every((r) => r.status === 409));
    assert.equal((await sql("SELECT COUNT(*)::int AS n FROM shifts WHERE ended_at IS NULL AND unit_id = $1", [u1.id]))[0].n, 1);
  });

  it("pagos simultáneos: consecutivos únicos y sin saltos; un mismo cobro se paga una sola vez", async () => {
    const created = await Promise.all(Array.from({ length: 12 }, () => call("POST", `/api/public/units/${u1.code}/charges`, { body: {} })));
    assert.ok(created.every((c) => c.status === 201));
    const ids = created.map((c) => c.body.id);
    // 3 consultas simultáneas por cobro: webhook y sondeo "a la vez"
    const polled = await Promise.all(ids.flatMap((id) => [1, 2, 3].map(() => call("GET", `/api/public/charges/${id}`))));
    assert.ok(polled.every((r) => r.body.status === "paid"));
    const seqs = (await sql("SELECT paid_seq FROM charges WHERE status='paid' ORDER BY paid_seq")).map((r) => r.paid_seq);
    assert.equal(new Set(seqs).size, seqs.length, "paid_seq repetido");
    assert.deepEqual(seqs, Array.from({ length: seqs.length }, (_, i) => i + 1), "paid_seq con huecos");
    const mine = await call("GET", "/api/driver/shift/payments?afterSeq=0", { token: d1 });
    assert.equal(mine.body.payments.length, 12);
  });

  it("ids fuera de rango dan 400/404, no 500", async () => {
    assert.equal((await call("POST", "/api/driver/shift", { token: d2, body: { unitId: 99999999999 } })).status, 400);
    assert.equal((await call("GET", "/api/driver/shift/payments?afterSeq=99999999999", { token: d1 })).status, 400);
    assert.equal((await call("PATCH", "/api/owner/units/99999999999", { token: owner, body: { active: false } })).status, 400);
    assert.equal((await call("PATCH", "/api/owner/units/987654", { token: owner, body: { active: false } })).status, 404);
    assert.equal((await call("GET", "/api/owner/charges?offset=99999999999", { token: owner })).status, 400);
    assert.equal((await call("GET", "/api/public/units/99999999")).status, 404);
  });

  it("fechas imposibles dan 400, no 500", async () => {
    assert.equal((await call("GET", "/api/owner/reports/summary?date=2026-02-31", { token: owner })).status, 400);
    assert.equal((await call("GET", "/api/owner/reports/summary?date=2026-13-01", { token: owner })).status, 400);
  });

  it("historial: filtros y paginación en SQL conservan el total", async () => {
    const today = todayMx();
    const all = await call("GET", `/api/owner/charges?date=${today}`, { token: owner });
    assert.equal(all.body.total, 12);
    const page = await call("GET", `/api/owner/charges?date=${today}&limit=5&offset=10`, { token: owner });
    assert.deepEqual([page.body.total, page.body.items.length], [12, 2]);
    const beyond = await call("GET", `/api/owner/charges?date=${today}&offset=500`, { token: owner });
    assert.deepEqual([beyond.body.total, beyond.body.items.length], [12, 0]);
    assert.equal((await call("GET", `/api/owner/charges?date=${today}&unitId=${u2.id}`, { token: owner })).body.total, 0);
    assert.equal((await call("GET", `/api/owner/charges?date=${today}&unitId=${u1.id}`, { token: owner })).body.total, 12);
    const items = all.body.items;
    assert.ok(items.every((i, k) => k === 0 || items[k - 1].paidAt >= i.paidAt), "orden descendente");
    assert.match(items[0].paidAt, /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/); // sigue siendo ISO-8601 UTC
  });
});

describe("pasajero con cuenta", () => {
  let owner, unit, pax, drv;

  before(async () => {
    owner = (await call("POST", "/api/auth/register-owner", { body: { name: "Dueña Pax", login: "duenapax", secret: "contraseña-segura" } })).body.token;
    await call("PUT", "/api/owner/settings", { token: owner, body: { clabe: "012180000000000031", peyApiKey: "pey_key_abcdef1234", peyApiSecret: "pey_secret_123456" } });
    unit = (await call("POST", "/api/owner/units", { token: owner, body: { label: "Unidad 7", route: "Ruta 9", fareCents: 1500 } })).body;
    drv = await openShift(owner, unit.id, "choferpax"); // sin chofer en ruta no se puede pagar
  });

  it("se registra, entra y no puede usar rutas de dueño ni chofer", async () => {
    const body = { name: "Ana Pasajera", login: "ana", secret: "contraseña-segura" };
    const r = await call("POST", "/api/auth/register-passenger", { body });
    assert.equal(r.status, 201);
    assert.equal(r.body.user.role, "passenger");
    pax = r.body.token;
    assert.equal((await call("POST", "/api/auth/register-passenger", { body: { ...body, login: "ANA" } })).status, 409);
    assert.equal((await call("POST", "/api/auth/register-passenger", { body: { ...body, login: "ana2", secret: "corta" } })).status, 400);
    assert.equal((await call("POST", "/api/auth/login", { body: { login: "ana", secret: body.secret, role: "passenger" } })).status, 200);
    assert.equal((await call("GET", "/api/auth/me", { token: pax })).body.user.role, "passenger");
    assert.equal((await call("GET", "/api/owner/units", { token: pax })).status, 403);
    assert.equal((await call("GET", "/api/driver/shift", { token: pax })).status, 403);
  });

  it("/passenger exige sesión de pasajero", async () => {
    assert.equal((await call("GET", "/api/passenger/me")).status, 401);
    assert.equal((await call("GET", "/api/passenger/me", { token: owner })).status, 403);
    assert.equal((await call("GET", "/api/passenger/payments", { token: owner })).status, 403);
  });

  it("vincula, enmascara y quita la cuenta", async () => {
    assert.deepEqual((await call("GET", "/api/passenger/me", { token: pax })).body, { name: "Ana Pasajera", login: "ana", account: null });
    assert.equal((await call("PUT", "/api/passenger/account", { token: pax, body: { holder: "Ana", phone: "55123", bank: "BBVA" } })).status, 400);
    const put = await call("PUT", "/api/passenger/account", { token: pax, body: { holder: "Ana Pasajera", phone: "5512345678", bank: "BBVA" } });
    assert.equal(put.status, 200);
    assert.deepEqual(put.body.account, { holder: "Ana Pasajera", phone: "••••••5678", bank: "BBVA" });
    // cambiar de banco reemplaza, no duplica
    await call("PUT", "/api/passenger/account", { token: pax, body: { holder: "Ana Pasajera", phone: "5512345678", bank: "Nu" } });
    assert.equal((await call("GET", "/api/passenger/me", { token: pax })).body.account.bank, "Nu");
    assert.equal((await db.query("SELECT COUNT(*)::int AS n FROM passenger_accounts")).rows[0].n, 1);
    assert.ok(!JSON.stringify((await call("GET", "/api/passenger/me", { token: pax })).body).includes("5512345678"), "el celular no debe salir completo");
    assert.equal((await call("DELETE", "/api/passenger/account", { token: pax })).status, 204);
    assert.equal((await call("GET", "/api/passenger/me", { token: pax })).body.account, null);
    await call("PUT", "/api/passenger/account", { token: pax, body: { holder: "Ana Pasajera", phone: "5512345678", bank: "Nu" } });
  });

  it("sus pagos quedan en el historial y suman al mes; los anónimos no", async () => {
    const mine = await call("POST", `/api/public/units/${unit.code}/charges`, { token: pax, body: {} });
    assert.equal(mine.status, 201);
    await call("GET", `/api/public/charges/${mine.body.id}`); // el mock paga al instante
    const anon = await call("POST", `/api/public/units/${unit.code}/charges`, { body: {} });
    await call("GET", `/api/public/charges/${anon.body.id}`);
    // el dueño con su propio token tampoco cuenta como pasajero
    await call("POST", `/api/public/units/${unit.code}/charges`, { token: owner, body: {} });

    const h = await call("GET", "/api/passenger/payments?limit=100", { token: pax });
    assert.equal(h.status, 200);
    assert.equal(h.body.payments.length, 1);
    assert.deepEqual(
      [h.body.payments[0].id, h.body.payments[0].status, h.body.payments[0].amountCents, h.body.payments[0].unitLabel, h.body.payments[0].route],
      [mine.body.id, "paid", 1500, "Unidad 7", "Ruta 9"],
    );
    assert.match(h.body.payments[0].createdAt, /^\d{4}-\d{2}-\d{2}T/);
    assert.equal(h.body.monthCents, 1500);
    assert.equal((await call("GET", "/api/passenger/payments?limit=0", { token: pax })).status, 400);
  });

  it("tras pagar, el viaje queda en curso en su cuenta hasta que lo marca como finalizado", async () => {
    await db.query("UPDATE charges SET trip_finished_at = now() WHERE status = 'paid'"); // viajes de pruebas anteriores
    assert.equal((await call("GET", "/api/passenger/trip", { token: pax })).body.trip, null);
    const c = await call("POST", `/api/public/units/${unit.code}/charges`, { token: pax, body: {} });
    // pendiente: todavía no hay viaje, y no se puede finalizar
    assert.equal((await call("GET", "/api/passenger/trip", { token: pax })).body.trip, null);
    await call("GET", `/api/public/charges/${c.body.id}`); // el mock paga al instante
    const t = (await call("GET", "/api/passenger/trip", { token: pax })).body.trip;
    assert.equal(t.id, c.body.id);
    assert.equal(t.tripFinishedAt, null);
    assert.equal((await call("GET", "/api/passenger/payments", { token: pax })).body.payments.find((p) => p.id === c.body.id).tripStatus, "active");
    assert.equal((await call("GET", "/api/passenger/trip", { token: owner })).status, 403);

    const fin = await call("POST", `/api/public/charges/${c.body.id}/finish`);
    assert.equal(fin.status, 200);
    assert.ok(fin.body.tripFinishedAt);
    assert.equal((await call("POST", `/api/public/charges/${c.body.id}/finish`)).status, 200); // idempotente
    assert.equal((await call("GET", "/api/passenger/trip", { token: pax })).body.trip, null);
    assert.equal((await call("GET", "/api/passenger/payments", { token: pax })).body.payments.find((p) => p.id === c.body.id).tripStatus, "finished");
  });

  it("si el chofer termina su turno, el viaje del pasajero se cierra y queda libre para pagar otra vez", async () => {
    await db.query("UPDATE charges SET trip_finished_at = now() WHERE status = 'paid'"); // viajes de pruebas anteriores

    const c = await call("POST", `/api/public/units/${unit.code}/charges`, { token: pax, body: {} });
    await call("GET", `/api/public/charges/${c.body.id}`); // el mock paga al instante
    const before = await call("GET", `/api/public/charges/${c.body.id}`);
    assert.equal(before.body.tripFinishedAt, null);
    assert.equal(before.body.tripEndReason, null);
    assert.equal((await call("GET", "/api/passenger/trip", { token: pax })).body.trip.id, c.body.id);

    assert.equal((await call("DELETE", "/api/driver/shift", { token: drv })).status, 200);

    const after = await call("GET", `/api/public/charges/${c.body.id}`);
    assert.ok(after.body.tripFinishedAt);
    assert.equal(after.body.tripEndReason, "driver_shift_ended");
    assert.equal((await call("GET", "/api/passenger/trip", { token: pax })).body.trip, null); // vuelve "Pagar mi pasaje"
    const item = (await call("GET", "/api/passenger/payments", { token: pax })).body.payments.find((p) => p.id === c.body.id);
    assert.equal(item.tripStatus, "finished");
    assert.equal(item.tripEndReason, "driver_shift_ended");
    // sin chofer en ruta ya no se puede pagar otra vez...
    assert.equal((await call("POST", `/api/public/units/${unit.code}/charges`, { token: pax, body: {} })).status, 409);
    // ...hasta que un chofer vuelve a abrir turno
    assert.equal((await call("POST", "/api/driver/shift", { token: drv, body: { unitId: unit.id } })).status, 201);
  });

  it("al cerrar el turno, un cobro pendiente vence y ya no se puede pagar", async () => {
    const c = await call("POST", `/api/public/units/${unit.code}/charges`, { token: pax, body: {} });
    assert.equal(c.status, 201); // pendiente: nadie lo ha consultado, el mock aún no lo paga
    assert.equal((await call("DELETE", "/api/driver/shift", { token: drv })).status, 200);
    assert.equal((await call("GET", `/api/public/charges/${c.body.id}`)).body.status, "expired");
    assert.equal((await call("POST", `/api/public/units/${unit.code}/charges`, { token: pax, body: {} })).status, 409);
    assert.equal((await call("POST", "/api/driver/shift", { token: drv, body: { unitId: unit.id } })).status, 201); // vuelve a abrir para las siguientes pruebas
  });

  it("no se puede finalizar un viaje que no se pagó", async () => {
    const c = await call("POST", `/api/public/units/${unit.code}/charges`, { token: pax, body: {} });
    await db.query("UPDATE charges SET status = 'failed' WHERE id = $1", [c.body.id]);
    assert.equal((await call("POST", `/api/public/charges/${c.body.id}/finish`)).status, 409);
  });

  it("un token vencido o ajeno en el cobro público no lo rompe; y un cobro vencido se ve como tal", async () => {
    assert.equal((await call("POST", `/api/public/units/${unit.code}/charges`, { token: "basura", body: {} })).status, 201);
    const c = await call("POST", `/api/public/units/${unit.code}/charges`, { token: pax, body: {} });
    await db.query("UPDATE charges SET expires_at = now() - interval '1 minute' WHERE id = $1", [c.body.id]);
    const h = await call("GET", "/api/passenger/payments", { token: pax });
    assert.equal(h.body.payments.find((p) => p.id === c.body.id).status, "expired");
  });
});

describe("foto de perfil", () => {
  let tok, other;
  // PNG real de 1x1 píxel.
  const png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";

  before(async () => {
    tok = (await call("POST", "/api/auth/register-passenger", { body: { name: "Foto Uno", login: "fotouno", secret: "contraseña-segura" } })).body.token;
    other = (await call("POST", "/api/auth/register-passenger", { body: { name: "Foto Dos", login: "fotodos", secret: "contraseña-segura" } })).body.token;
  });

  it("sin foto devuelve null; guarda, lee y quita la suya", async () => {
    assert.equal((await call("GET", "/api/auth/avatar", { token: tok })).body.avatar, null);
    const put = await call("PUT", "/api/auth/avatar", { token: tok, body: { image: png } });
    assert.equal(put.status, 200);
    assert.equal(put.body.avatar, png);
    assert.equal((await call("GET", "/api/auth/avatar", { token: tok })).body.avatar, png);
    assert.equal((await call("GET", "/api/auth/avatar", { token: other })).body.avatar, null); // cada quien la suya
    assert.equal((await call("DELETE", "/api/auth/avatar", { token: tok })).status, 204);
    assert.equal((await call("GET", "/api/auth/avatar", { token: tok })).body.avatar, null);
  });

  it("rechaza lo que no es imagen, el tipo falso y a quien no inició sesión", async () => {
    const fakeText = "data:image/png;base64," + Buffer.from("esto no es una imagen").toString("base64");
    assert.equal((await call("PUT", "/api/auth/avatar", { token: tok, body: { image: fakeText } })).status, 400);
    assert.equal((await call("PUT", "/api/auth/avatar", { token: tok, body: { image: png.replace("image/png", "image/jpeg") } })).status, 400); // PNG disfrazado de JPEG
    assert.equal((await call("PUT", "/api/auth/avatar", { token: tok, body: { image: "data:text/html;base64,PGI+" } })).status, 400);
    assert.equal((await call("PUT", "/api/auth/avatar", { body: { image: png } })).status, 401);
  });
});

describe("verificación automática de dueños", () => {
  const CLABES = {4: "012180000000000044", 5: "012180000000000057", 6: "012180000000000060", 7: "012180000000000073", 8: "012180000000000086", 9: "012180000000000099"};
  const keys = { peyApiKey: "pey_key_abcdef1234", peyApiSecret: "pey_secret_123456" };
  const register = async (login, name, at = base) =>
    (await call("POST", "/api/auth/register-owner", { at, body: { name, login, secret: "contraseña-segura" } })).body.token;

  it("valida la CLABE: dígito de control, longitud y ejemplos reales", () => {
    assert.ok(isValidClabe("002010077777777771")); // ejemplos públicos de CLABE válidas
    assert.ok(isValidClabe("032180000118359719"));
    assert.ok(!isValidClabe("002010077777777772")); // dígito de control mal
    assert.ok(!isValidClabe("012345678901234567"));
    assert.ok(!isValidClabe("00201007777777777")); // 17 dígitos
    assert.ok(!isValidClabe("00201007777777777a"));
  });

  it("compara nombres sin importar orden, acentos ni tipo de sociedad", () => {
    assert.ok(namesMatch("Lucía Romero", "ROMERO GARCIA LUCIA"));
    assert.ok(namesMatch("Combis Lucía S.A. de C.V.", "COMBIS LUCIA SA DE CV"));
    assert.ok(!namesMatch("Lucía Romero", "PEDRO LOPEZ"));
    assert.ok(!namesMatch("Juan", "JUAN PEREZ")); // una sola palabra no basta
    assert.ok(!namesMatch("", "ROMERO GARCIA"));
  });

  it("una cuenta de dueño recién creada es inerte: no puede dar de alta unidades ni choferes", async () => {
    const t = await register("nuevo1", "Nuevo Dueño");
    const s = await call("GET", "/api/owner/settings", { token: t });
    assert.equal(s.body.verification.status, "incomplete");
    for (const [path, body] of [["/api/owner/units", { label: "U1", route: "R1" }], ["/api/owner/drivers", { name: "Chofer Uno", login: "chofer.nuevo1", pin: "1234" }]]) {
      const r = await call("POST", path, { token: t, body });
      assert.equal(r.status, 403);
      assert.equal(r.body.error.code, "owner_not_verified");
    }
    assert.equal((await call("GET", "/api/owner/units", { token: t })).status, 200); // sí puede entrar y ver
  });

  it("rechaza una CLABE con dígito de control incorrecto antes de llamar a pey", async () => {
    const t = await register("nuevo2", "Nuevo Dos");
    const r = await call("PUT", "/api/owner/settings", { token: t, body: { clabe: "012345678901234567", ...keys } });
    assert.equal(r.status, 400);
  });

  it("con datos correctos pey los verifica solo y se desbloquea todo", async () => {
    const t = await register("nuevo3", "Nuevo Tres");
    const s = await call("PUT", "/api/owner/settings", { token: t, body: { clabe: CLABES[4], ...keys } });
    assert.equal(s.status, 200);
    assert.equal(s.body.verification.status, "verified");
    const u = await call("POST", "/api/owner/units", { token: t, body: { label: "U1", route: "R1" } });
    assert.equal(u.status, 201);
    assert.equal((await call("GET", `/api/public/units/${u.body.code}`)).body.acceptsPayments, false); // aún sin chofer en ruta
    await openShift(t, u.body.id, "chofernuevo3");
    assert.equal((await call("GET", `/api/public/units/${u.body.code}`)).body.acceptsPayments, true);
  });

  it("llaves que pey no reconoce: rechazado, sin unidades y sin cobros", async () => {
    const t = await register("nuevo4", "Nuevo Cuatro");
    const s = await call("PUT", "/api/owner/settings", { token: t, body: { clabe: CLABES[5], peyApiKey: "pey_bad_key_0000", peyApiSecret: "pey_secret_123456" } });
    assert.equal(s.body.verification.status, "rejected");
    assert.equal(s.body.verification.reason, "invalid_credentials");
    assert.equal((await call("POST", "/api/owner/units", { token: t, body: { label: "U1", route: "R1" } })).status, 403);
  });

  it("una CLABE verificada no se puede usar en otra cuenta", async () => {
    const t = await register("nuevo5", "Nuevo Cinco");
    const s = await call("PUT", "/api/owner/settings", { token: t, body: { clabe: CLABES[4], ...keys } }); // ya verificada por "nuevo3"
    assert.equal(s.body.verification.status, "rejected");
    assert.equal(s.body.verification.reason, "clabe_in_use");
  });

  it("el titular que confirma pey debe coincidir con el nombre; al corregirlo se verifica solo", async () => {
    const pey = new MockPeyClient({ payDelayMs: 0, holderName: "GARCIA LOPEZ MARIA" });
    const srv = createApp({ config, db, log: { error() {} }, pey }).listen(0);
    try {
      const at = `http://127.0.0.1:${srv.address().port}`;
      const t = await register("maria", "María García López", at);
      const ok = await call("PUT", "/api/owner/settings", { at, token: t, body: { clabe: CLABES[6], ...keys } });
      assert.equal(ok.body.verification.status, "verified");
      assert.equal(ok.body.verification.holder, "GARCIA LOPEZ MARIA");

      const t2 = await register("impostor", "Pedro Ramírez", at); // mismas llaves, otro nombre
      const bad = await call("PUT", "/api/owner/settings", { at, token: t2, body: { clabe: CLABES[7], ...keys } });
      assert.equal(bad.body.verification.status, "rejected");
      assert.equal(bad.body.verification.reason, "holder_mismatch");
      assert.equal((await call("POST", "/api/owner/units", { at, token: t2, body: { label: "U1", route: "R1" } })).status, 403);

      // Si el titular real es una empresa, basta con poner el nombre del negocio.
      const fixed = await call("PUT", "/api/owner/settings", { at, token: t2, body: { businessName: "Ramírez García López" } });
      assert.equal(fixed.body.verification.status, "rejected"); // sigue sin coincidir (Pedro ≠ María)
      const biz = await call("PUT", "/api/owner/settings", { at, token: t2, body: { businessName: "María García López" } });
      assert.equal(biz.body.verification.status, "verified");
    } finally {
      srv.close();
    }
  });

  it("cambiar la CLABE o las llaves quita la verificación al instante; con pey caído queda pendiente y se recupera sola", async () => {
    let peyUp = true;
    const base_ = new MockPeyClient({ payDelayMs: 0 });
    const pey = Object.assign(Object.create(base_), {
      verifyAccount: async (a) => {
        if (!peyUp) throw new AppError(502, "pey_unreachable", "caído");
        return base_.verifyAccount(a);
      },
    });
    const app = createApp({ config, db, log: { error() {} }, pey });
    const srv = app.listen(0);
    try {
      const at = `http://127.0.0.1:${srv.address().port}`;
      const t = await register("rutas", "Rutas Unidas", at);
      assert.equal((await call("PUT", "/api/owner/settings", { at, token: t, body: { clabe: CLABES[8], ...keys } })).body.verification.status, "verified");
      const unit = (await call("POST", "/api/owner/units", { at, token: t, body: { label: "U1", route: "R1" } })).body;
      await openShift(t, unit.id, "choferrutas", at);
      assert.equal((await call("GET", `/api/public/units/${unit.code}`, { at })).body.acceptsPayments, true);

      peyUp = false; // pey se cae justo cuando el dueño cambia de CLABE
      const nueva = CLABES[9];
      const s = await call("PUT", "/api/owner/settings", { at, token: t, body: { clabe: nueva } });
      assert.equal(s.body.verification.status, "pending");
      assert.equal(s.body.verification.reason, "pey_unavailable");
      assert.equal((await call("GET", `/api/public/units/${unit.code}`, { at })).body.acceptsPayments, false); // el dinero ya no se desvía a la CLABE nueva sin verificar
      assert.equal((await call("POST", `/api/public/units/${unit.code}/charges`, { at, body: {} })).status, 409);
      assert.equal((await call("POST", "/api/owner/units", { at, token: t, body: { label: "U2", route: "R1" } })).status, 403);

      assert.equal(await app.locals.verifyPendingOwners(), 1); // pey sigue caído: lo intenta y no avanza
      assert.equal((await call("GET", "/api/owner/settings", { at, token: t })).body.verification.status, "pending");

      peyUp = true; // pey vuelve: el proceso periódico lo verifica sin que nadie haga nada
      await app.locals.verifyPendingOwners();
      assert.equal((await call("GET", "/api/owner/settings", { at, token: t })).body.verification.status, "verified");
      assert.equal((await call("GET", `/api/public/units/${unit.code}`, { at })).body.acceptsPayments, true);
    } finally {
      srv.close();
    }
  });
});

describe("anti-suplantación de ruta", () => {
  const CLABES = {10: "012180000000000109", 11: "012180000000000112", 12: "012180000000000125", 13: "012180000000000138", 14: "012180000000000141", 15: "012180000000000154", 16: "012180000000000167", 17: "012180000000000170"};
  const keys = { peyApiKey: "pey_key_abcdef1234", peyApiSecret: "pey_secret_123456" };
  const cfg = (extra = {}) => loadConfig({ NODE_ENV: "test", PEY_MOCK_PAY_DELAY_SECONDS: "0", ...extra });
  const open = (extra, pey) => {
    const srv = createApp({ config: cfg(extra), db, log: { error() {} }, ...(pey ? { pey } : {}) }).listen(0);
    return { srv, at: `http://127.0.0.1:${srv.address().port}` };
  };
  /** Dueño verificado con `units` unidades; devuelve su token y los códigos. */
  const owner = async (at, login, name, clabe, units = 1) => {
    const token = (await call("POST", "/api/auth/register-owner", { at, body: { name, login, secret: "contraseña-segura" } })).body.token;
    assert.equal((await call("PUT", "/api/owner/settings", { at, token, body: { clabe, ...keys } })).body.verification.status, "verified");
    const codes = [];
    for (let i = 1; i <= units; i++) {
      const u = (await call("POST", "/api/owner/units", { at, token, body: { label: `Unidad ${i}`, route: "Ruta 52" } })).body;
      await openShift(token, u.id, `${login}c${i}`, at); // con chofer en ruta, para poder pagar
      codes.push(u.code);
    }
    return { token, codes };
  };
  /** Un pasajero (sin cuenta) paga un pasaje; devuelve el id del cobro ya pagado. */
  const pay = async (at, code) => {
    const c = await call("POST", `/api/public/units/${code}/charges`, { at, body: {} });
    assert.equal(c.status, 201);
    assert.equal((await call("GET", `/api/public/charges/${c.body.id}`, { at })).body.status, "paid");
    return c.body.id;
  };
  const report = (at, chargeId, reason = "not_this_route") => call("POST", `/api/public/charges/${chargeId}/report`, { at, body: { reason } });
  const accepts = async (at, code) => (await call("GET", `/api/public/units/${code}`, { at })).body.acceptsPayments;

  it("solo reporta quien ya pagó; un cobro reporta una sola vez; el motivo se valida", async () => {
    const { srv, at } = open();
    try {
      const o = await owner(at, "anti1", "Anti Uno", CLABES[10]);
      const pending = (await call("POST", `/api/public/units/${o.codes[0]}/charges`, { at, body: {} })).body.id; // aún sin pagar
      const r = await report(at, pending);
      assert.equal(r.status, 409);
      assert.equal(r.body.error.code, "not_paid");
      const paid = await pay(at, o.codes[0]);
      assert.equal((await report(at, paid)).status, 204);
      assert.equal((await report(at, paid)).status, 204); // idempotente
      const n = (await db.query("SELECT COUNT(*)::int AS n FROM unit_reports")).rows[0].n;
      assert.ok(n >= 1);
      assert.equal((await call("POST", `/api/public/charges/${paid}/report`, { at, body: { reason: "porque sí" } })).status, 400);
      assert.equal((await report(at, "00000000-0000-4000-8000-000000000000")).status, 404);
    } finally { srv.close(); }
  });

  it("3 pasajeros distintos suspenden la unidad sola; con 2 reportes (o el mismo repetido) no", async () => {
    const { srv, at } = open();
    try {
      const o = await owner(at, "anti2", "Anti Dos", CLABES[11]);
      const code = o.codes[0];
      const [a, b, c] = [await pay(at, code), await pay(at, code), await pay(at, code)];
      await report(at, a); await report(at, a); await report(at, b);
      assert.equal(await accepts(at, code), true); // 2 reportes distintos: todavía cobra
      await report(at, c);
      assert.equal(await accepts(at, code), false);
      const r = await call("POST", `/api/public/units/${code}/charges`, { at, body: {} });
      assert.equal(r.status, 409);
      assert.equal(r.body.error.code, "unit_suspended");
      assert.equal((await call("GET", "/api/owner/settings", { at, token: o.token })).body.verification.status, "verified"); // la cuenta sigue
      const units = (await call("GET", "/api/owner/units", { at, token: o.token })).body.units;
      assert.equal(units[0].suspended, true);
    } finally { srv.close(); }
  });

  it("la reincidencia suspende al dueño, bloquea su CLABE y no se revierte guardando los ajustes de nuevo", async () => {
    const { srv, at } = open();
    try {
      const o = await owner(at, "anti3", "Anti Tres", CLABES[12], 2);
      for (const code of o.codes) {
        const ids = [await pay(at, code), await pay(at, code), await pay(at, code)];
        for (const id of ids) await report(at, id, "wrong_owner");
      }
      const s = await call("GET", "/api/owner/settings", { at, token: o.token });
      assert.equal(s.body.verification.status, "suspended");
      for (const code of o.codes) assert.equal(await accepts(at, code), false);
      assert.equal((await call("POST", "/api/owner/units", { at, token: o.token, body: { label: "U9", route: "R" } })).status, 403);

      // Reintentar con los mismos datos, o con otros, no lo reactiva.
      assert.equal((await call("PUT", "/api/owner/settings", { at, token: o.token, body: { clabe: CLABES[13], ...keys } })).body.verification.status, "suspended");
      assert.equal((await call("POST", "/api/owner/verification", { at, token: o.token })).body.verification.status, "suspended");

      // Su CLABE original no sirve en otra cuenta.
      const otro = (await call("POST", "/api/auth/register-owner", { at, body: { name: "Otra Persona", login: "anti3b", secret: "contraseña-segura" } })).body.token;
      const v = await call("PUT", "/api/owner/settings", { at, token: otro, body: { clabe: CLABES[12], ...keys } });
      assert.equal(v.body.verification.reason, "clabe_blocked");
    } finally { srv.close(); }
  });

  it("en una unidad con mucho movimiento hace falta una fracción de los pagos, no solo el mínimo", async () => {
    const { srv, at } = open({ TRUST_MIN_REPORTS: "2", TRUST_REPORT_RATIO: "0.5" });
    try {
      const o = await owner(at, "anti4", "Anti Cuatro", CLABES[14]);
      const ids = [];
      for (let i = 0; i < 6; i++) ids.push(await pay(at, o.codes[0])); // 6 pagos → hacen falta max(2, 3) = 3 reportes
      await report(at, ids[0]); await report(at, ids[1]);
      assert.equal(await accepts(at, o.codes[0]), true);
      await report(at, ids[2]);
      assert.equal(await accepts(at, o.codes[0]), false);
    } finally { srv.close(); }
  });

  it("una cuenta recién verificada tiene tope de unidades", async () => {
    const { srv, at } = open({ NEW_OWNER_MAX_UNITS: "2" });
    try {
      const o = await owner(at, "anti5", "Anti Cinco", CLABES[15], 2);
      const r = await call("POST", "/api/owner/units", { at, token: o.token, body: { label: "U3", route: "R" } });
      assert.equal(r.status, 409);
      assert.equal(r.body.error.code, "unit_limit");
      // Pasado el periodo de prueba, el tope se quita solo.
      await db.query("UPDATE owner_settings SET first_verified_at = now() - interval '30 days' WHERE first_verified_at IS NOT NULL AND owner_id = (SELECT id FROM users WHERE login = 'anti5')");
      assert.equal((await call("POST", "/api/owner/units", { at, token: o.token, body: { label: "U3", route: "R" } })).status, 201);
    } finally { srv.close(); }
  });

  it("el pasajero ve el titular que confirmó pey, no el nombre que escribió el dueño", async () => {
    const pey = new MockPeyClient({ payDelayMs: 0, holderName: "GARCIA LOPEZ MARIA" });
    const { srv, at } = open({}, pey);
    try {
      const token = (await call("POST", "/api/auth/register-owner", { at, body: { name: "María García López", login: "anti6", secret: "contraseña-segura" } })).body.token;
      await call("PUT", "/api/owner/settings", { at, token, body: { businessName: "Transportes Oficiales Ruta 52", clabe: CLABES[16], ...keys } });
      const unit = (await call("POST", "/api/owner/units", { at, token, body: { label: "U1", route: "Ruta 52" } })).body;
      const code = unit.code;
      await openShift(token, unit.id, "choferanti6", at); // el titular solo se muestra si la unidad está en ruta y cobra
      assert.equal((await call("GET", `/api/public/units/${code}`, { at })).body.payeeName, "GARCIA LOPEZ MARIA");
    } finally { srv.close(); }
  });
});

describe("usuarios de choferes por dueño", () => {
  const clabeN = (n) => {
    const first17 = `0121809000${String(n).padStart(7, "0")}`;
    return first17 + clabeControlDigit(first17);
  };
  const register = async (login, role = "owner") => {
    const path = role === "owner" ? "/api/auth/register-owner" : "/api/auth/register-passenger";
    const r = await call("POST", path, { body: { name: `Persona ${login}`, login, secret: "contraseña-segura" } });
    assert.equal(r.status, 201);
    return r.body.token;
  };
  // Un dueño con cuenta verificada (crear choferes lo exige).
  const verifiedOwner = async (login, clabe) => {
    const token = await register(login);
    const s = await call("PUT", "/api/owner/settings", { token, body: { businessName: `Negocio ${login}`, clabe, peyApiKey: "pey_key_abcdef1234", peyApiSecret: "pey_secret_123456" } });
    assert.equal(s.status, 200);
    assert.equal(s.body.verification.status, "verified");
    return token;
  };
  const newDriver = (token, login) => call("POST", "/api/owner/drivers", { token, body: { name: "Chofer Prueba", login, pin: "1234" } });
  const loginAs = (login) => call("POST", "/api/auth/login", { body: { login, secret: "1234", role: "driver" } });

  it("el mismo usuario de chofer en dos dueños distintos ya no se rechaza", async () => {
    const a = await verifiedOwner("duenoa", clabeN(1));
    const b = await verifiedOwner("duenob", clabeN(2));
    const da = await newDriver(a, "juan");
    const db2 = await newDriver(b, "juan");
    assert.equal(da.status, 201);
    assert.equal(db2.status, 201);
    assert.equal(da.body.login, "juan");
    assert.equal(db2.body.login, "juan.duenob"); // variante: el inicio de sesión sigue siendo global
    assert.equal((await loginAs("juan")).status, 200);
    assert.equal((await loginAs("juan.duenob")).status, 200);
  });

  it("si un pasajero ya usa ese usuario, el chofer recibe una variante en vez de un error", async () => {
    const o = await verifiedOwner("duenoc", clabeN(3));
    await register("pepe", "passenger");
    const d = await newDriver(o, "Pepe");
    assert.equal(d.status, 201);
    assert.equal(d.body.login, "Pepe.duenoc");
  });

  it("repetir un usuario dentro de los choferes del mismo dueño sí se rechaza, con un mensaje claro", async () => {
    const o = await verifiedOwner("duenod", clabeN(4));
    assert.equal((await newDriver(o, "lalo")).status, 201);
    const again = await newDriver(o, "LALO");
    assert.equal(again.status, 409);
    assert.match(again.body.error.message, /Ya tienes un chofer/);
  });

  it("dos altas simultáneas del mismo usuario por el mismo dueño: una gana y la otra recibe 409", async () => {
    const o = await verifiedOwner("duenoe", clabeN(5));
    const rs = await Promise.all([1, 2, 3].map(() => newDriver(o, "paralelo")));
    assert.deepEqual(rs.map((r) => r.status).sort(), [201, 409, 409]);
  });
});

describe("asignación de unidades por el dueño", () => {
  let owner, unitA, unitB, driver1, driver2, d1, d2;

  before(async () => {
    owner = (await call("POST", "/api/auth/register-owner", { body: { name: "Dueño Asigna", login: "duenoasigna", secret: "contraseña-segura" } })).body.token;
    await call("PUT", "/api/owner/settings", { token: owner, body: { clabe: "012180000000000905", peyApiKey: "pey_key_abcdef1234", peyApiSecret: "pey_secret_123456" } });
    unitA = (await call("POST", "/api/owner/units", { token: owner, body: { label: "Unidad A", route: "Ruta 1", fareCents: 1000 } })).body;
    unitB = (await call("POST", "/api/owner/units", { token: owner, body: { label: "Unidad B", route: "Ruta 2", fareCents: 1400 } })).body;
    d1 = (await call("POST", "/api/owner/drivers", { token: owner, body: { name: "Chofer Uno", login: "choferuno", pin: "1234" } })).body;
    d2 = (await call("POST", "/api/owner/drivers", { token: owner, body: { name: "Chofer Dos", login: "choferdos", pin: "1234" } })).body;
    driver1 = (await call("POST", "/api/auth/login", { body: { login: "choferuno", secret: "1234", role: "driver" } })).body.token;
    driver2 = (await call("POST", "/api/auth/login", { body: { login: "choferdos", secret: "1234", role: "driver" } })).body.token;
  });

  it("por defecto los choferes escogen, y el dueño puede cambiar el modo", async () => {
    assert.equal((await call("GET", "/api/owner/settings", { token: owner })).body.assignmentMode, "driver_choice");
    const a = await call("GET", "/api/driver/assignment", { token: driver1 });
    assert.deepEqual([a.body.mode, a.body.unit], ["driver_choice", null]);
    assert.equal((await call("GET", "/api/driver/units", { token: driver1 })).body.units.length, 2);
    assert.equal((await call("PUT", "/api/owner/assignment-mode", { token: owner, body: { mode: "otro" } })).status, 400);
    const r = await call("PUT", "/api/owner/assignment-mode", { token: owner, body: { mode: "owner_assigns" } });
    assert.equal(r.status, 200);
    assert.equal(r.body.assignmentMode, "owner_assigns");
    // cambiar el modo no quita la verificación de cobro
    assert.equal((await call("GET", "/api/owner/settings", { token: owner })).body.verification.status, "verified");
  });

  it("sin unidad asignada el chofer no puede empezar ni escoger", async () => {
    assert.deepEqual((await call("GET", "/api/driver/units", { token: driver1 })).body.units, []);
    assert.equal((await call("GET", "/api/driver/assignment", { token: driver1 })).body.unit, null);
    const s = await call("POST", "/api/driver/shift", { token: driver1, body: { unitId: unitA.id } });
    assert.equal(s.status, 409);
  });

  it("el dueño asigna desde el chofer o desde la unidad, y se ve en ambas listas", async () => {
    const r = await call("PUT", `/api/owner/drivers/${d1.id}/unit`, { token: owner, body: { unitId: unitA.id } });
    assert.equal(r.status, 200);
    assert.equal(r.body.assignedUnit.label, "Unidad A");
    assert.equal(r.body.assignedUnit.route, "Ruta 1");

    const drivers = (await call("GET", "/api/owner/drivers", { token: owner })).body.drivers;
    assert.equal(drivers.find((d) => d.id === d1.id).assignedUnit.id, unitA.id);
    assert.equal(drivers.find((d) => d.id === d2.id).assignedUnit, null);
    const units = (await call("GET", "/api/owner/units", { token: owner })).body.units;
    assert.equal(units.find((u) => u.id === unitA.id).assignedDriver.name, "Chofer Uno");
    assert.equal(units.find((u) => u.id === unitB.id).assignedDriver, null);

    // una unidad tiene un solo chofer: al asignársela a otro, se mueve
    assert.equal((await call("PUT", `/api/owner/drivers/${d2.id}/unit`, { token: owner, body: { unitId: unitA.id } })).status, 200);
    const after = (await call("GET", "/api/owner/drivers", { token: owner })).body.drivers;
    assert.equal(after.find((d) => d.id === d1.id).assignedUnit, null);
    assert.equal(after.find((d) => d.id === d2.id).assignedUnit.id, unitA.id);
    // y un dueño ajeno no puede asignar
    const other = (await call("POST", "/api/auth/register-owner", { body: { name: "Otro Dueño", login: "otrodueno1", secret: "contraseña-segura" } })).body.token;
    assert.equal((await call("PUT", `/api/owner/drivers/${d2.id}/unit`, { token: other, body: { unitId: unitA.id } })).status, 404);
  });

  it("el chofer asignado ve su unidad y solo puede empezar turno en ella", async () => {
    await call("PUT", `/api/owner/drivers/${d1.id}/unit`, { token: owner, body: { unitId: unitB.id } });
    const a = (await call("GET", "/api/driver/assignment", { token: driver1 })).body;
    assert.deepEqual([a.mode, a.unit.label, a.unit.route, a.unit.fareCents], ["owner_assigns", "Unidad B", "Ruta 2", 1400]);
    assert.deepEqual((await call("GET", "/api/driver/units", { token: driver1 })).body.units.map((u) => u.id), [unitB.id]);
    assert.equal((await call("POST", "/api/driver/shift", { token: driver1, body: { unitId: unitA.id } })).status, 403); // intenta otra
    const ok = await call("POST", "/api/driver/shift", { token: driver1, body: {} }); // sin elegir: usa la suya
    assert.equal(ok.status, 201);
    assert.equal(ok.body.shift.unit.id, unitB.id);
    assert.equal((await call("DELETE", "/api/driver/shift", { token: driver1 })).status, 200);
  });

  it("quitar la asignación, y volver al modo en que escogen los choferes", async () => {
    assert.equal((await call("PUT", `/api/owner/drivers/${d1.id}/unit`, { token: owner, body: { unitId: null } })).body.assignedUnit, null);
    assert.equal((await call("GET", "/api/driver/assignment", { token: driver1 })).body.unit, null);
    await call("PUT", "/api/owner/assignment-mode", { token: owner, body: { mode: "driver_choice" } });
    assert.equal((await call("GET", "/api/driver/units", { token: driver1 })).body.units.length, 2);
    assert.equal((await call("POST", "/api/driver/shift", { token: driver1, body: {} })).status, 400); // ahora sí debe escoger
    assert.equal((await call("POST", "/api/driver/shift", { token: driver1, body: { unitId: unitA.id } })).status, 201);
  });
});
