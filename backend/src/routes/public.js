import { Router } from "express";
import rateLimit from "express-rate-limit";
import { z } from "zod";
import { notFound } from "../lib/errors.js";
import { phoneMx, validate, wrap } from "../lib/http.js";

const code = z.object({ code: z.string().regex(/^\d{4,8}$/, "Código de la unidad inválido") });

/** Endpoints del pasajero: no requieren cuenta. */
export function publicRoutes({ units, routes, positions, shifts, ownerService, chargeService, trustService, optionalAuth }) {
  const r = Router();
  const limiter = rateLimit({ windowMs: 60_000, limit: 20, standardHeaders: true, legacyHeaders: false, skip: () => process.env.NODE_ENV === "test" });

  // Todas las rutas que los dueños verificados han trazado (inicio, paradas y fin), para el mapa de la app.
  r.get("/routes", wrap(async (_req, res) => res.json({ routes: await ownerService.publicRoutes() })));

  // Mapa en vivo. Solo unidades con turno abierto y señal de los últimos 60 s; nunca incluye nada del chofer.
  const LIVE_MAX_AGE_SEC = 60;
  const liveLimiter = rateLimit({ windowMs: 60_000, limit: 60, standardHeaders: true, legacyHeaders: false, skip: () => process.env.NODE_ENV === "test" });
  const busView = (p) => ({ unitId: p.unitId, unitLabel: p.unitLabel, routeId: p.routeId, lat: p.lat, lng: p.lng, heading: p.heading, speed: p.speed, updatedAt: p.updatedAt });

  r.get("/routes/live", liveLimiter, wrap(async (_req, res) => {
    res.set("Cache-Control", "no-store");
    res.json({ buses: (await positions.listPublicFresh(LIVE_MAX_AGE_SEC)).map(busView) });
  }));

  r.get("/units/:code/live", liveLimiter, validate({ params: code }), wrap(async (req, res) => {
    res.set("Cache-Control", "no-store");
    const u = await units.findByCode(req.valid.params.code);
    if (!u?.active) throw notFound("No encontramos esa unidad. Revisa el número.");
    const bus = (await positions.listPublicFresh(LIVE_MAX_AGE_SEC)).find((p) => p.unitId === u.id);
    res.json({ bus: bus ? busView(bus) : null });
  }));

  r.get("/units/:code", validate({ params: code }), wrap(async (req, res) => {
    const u = await units.findByCode(req.valid.params.code);
    if (!u?.active) throw notFound("No encontramos esa unidad. Revisa el número.");
    const payee = await ownerService.payee(u.ownerId);
    // `inService`: hay un chofer con turno abierto en la unidad. Sin él no se puede pagar el pasaje.
    const inService = !!(await shifts.findOpenByUnit(u.id));
    const acceptsPayments = payee.canCharge && !u.suspended && inService;
    // `payeeName`: el titular que confirmó pey (NO el nombre que el dueño escribió). Con él el pasajero puede notar a tiempo
    // que la unidad cobra a nombre de alguien que no es de la ruta.
    const route = u.routeId ? await routes.findById(u.routeId) : null;
    res.json({ code: u.code, label: u.label, route: u.route, routePath: route?.routePath, stops: route?.stops, fareCents: u.fareCents, acceptsPayments, inService, payeeName: acceptsPayments ? payee.holder : null });
  }));

  r.post(
    "/units/:code/charges",
    limiter,
    optionalAuth,
    validate({ params: code, body: z.object({ payerPhone: phoneMx.optional() }) }),
    wrap(async (req, res) => {
      // Con sesión de pasajero el cobro queda en su historial; cualquier otro rol (o nadie) paga como anónimo.
      const passengerId = req.user?.role === "passenger" ? req.user.id : undefined;
      res.status(201).json(await chargeService.create(req.valid.params.code, { ...req.valid.body, passengerId }));
    }),
  );

  // Solo quien ya pagó en la unidad puede reportarla (el id del cobro es su comprobante). Ver trustService.
  r.post(
    "/charges/:id/report",
    limiter,
    validate({ params: z.object({ id: z.string().uuid() }), body: z.object({ reason: z.enum(["not_this_route", "wrong_owner", "other"]) }) }),
    wrap(async (req, res) => {
      await trustService.report(req.valid.params.id, req.valid.body);
      res.status(204).end();
    }),
  );

  // Finalizar el viaje (el id del cobro pagado es el comprobante, como en el reporte).
  r.post("/charges/:id/finish", limiter, validate({ params: z.object({ id: z.string().uuid() }) }), wrap(async (req, res) => res.json(await chargeService.finishTrip(req.valid.params.id))));

  r.get("/charges/:id", validate({ params: z.object({ id: z.string().uuid() }) }), wrap(async (req, res) => res.json(await chargeService.getPublic(req.valid.params.id))));
  return r;
}
