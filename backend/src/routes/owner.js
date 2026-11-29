import { Router } from "express";
import rateLimit from "express-rate-limit";
import { z } from "zod";
import { isValidClabe } from "../lib/clabe.js";
import { INT4_MAX, dateStr, pesosCents, validate, wrap } from "../lib/http.js";
import { todayMx } from "../lib/time.js";
import { requireVerifiedOwner } from "../middleware/verified.js";

const id = z.object({ id: z.coerce.number().int().positive().max(INT4_MAX) });
const unitFields = { label: z.string().trim().min(1).max(40), route: z.string().trim().min(1).max(40), fareCents: pesosCents };
const routeId = z.number().int().positive().max(INT4_MAX);
// Un punto del mapa (dentro de México, con holgura). Orden: primero = inicio, último = fin, el resto = paradas.
const point = z.object({
  lat: z.number().min(14).max(33.5),
  lng: z.number().min(-119).max(-86),
  name: z.string().trim().max(60).optional(),
});
// Camino por calles que calcula la app entre los puntos: [[lat, lng], ...] (ya simplificado; opcional).
const pathPoint = z.tuple([z.number().min(14).max(33.5), z.number().min(-119).max(-86)]);
const routeFields = {
  name: z.string().trim().min(1).max(40),
  points: z.array(point).min(2, "Marca al menos el inicio y el fin.").max(60, "Máximo 60 puntos por ruta."),
  routePath: z.array(pathPoint).min(2).max(5000, "El trazo de la ruta es demasiado largo.").optional(),
};
const driverFields = {
  name: z.string().trim().min(2).max(80),
  pin: z.string().regex(/^\d{4,6}$/, "El PIN debe tener de 4 a 6 números"),
};

export function ownerRoutes({ ownerService, reportService, config }) {
  const r = Router();
  const owner = (req) => req.user.id;
  const verified = requireVerifiedOwner(ownerService);
  // Cada intento de verificación llama a pey con llaves que escribió el usuario: se limita por dueño para que no sirva de tanteo.
  const verifyLimiter = rateLimit({
    windowMs: 60 * 60_000,
    limit: 20,
    keyGenerator: (req) => `owner:${req.user.id}`,
    standardHeaders: true,
    legacyHeaders: false,
    skip: () => process.env.NODE_ENV === "test",
  });

  r.get("/settings", wrap(async (req, res) => res.json(await ownerService.settingsView(owner(req)))));
  r.put(
    "/settings",
    verifyLimiter,
    validate({
      body: z.object({
        businessName: z.string().trim().max(120).optional(),
        clabe: z.string().regex(/^\d{18}$/, "La CLABE tiene 18 dígitos").refine(isValidClabe, "La CLABE no es válida. Revisa los 18 dígitos.").optional(),
        peyApiKey: z.string().trim().min(8).max(200).optional(),
        peyApiSecret: z.string().trim().min(8).max(200).optional(),
      }),
    }),
    wrap(async (req, res) => res.json(await ownerService.saveSettings(owner(req), req.valid.body))),
  );

  // Quién escoge la unidad del turno. No toca los datos de cobro, así que no reinicia la verificación.
  r.put("/assignment-mode", validate({ body: z.object({ mode: z.enum(["driver_choice", "owner_assigns"]) }) }), wrap(async (req, res) =>
    res.json(await ownerService.setAssignmentMode(owner(req), req.valid.body.mode)),
  ));

  // Reintenta la verificación sin cambiar nada (p. ej. si pey no respondía). Normalmente no hace falta: se reintenta sola.
  r.post("/verification", verifyLimiter, wrap(async (req, res) => res.json(await ownerService.verifyNow(owner(req)))));

  r.get("/units", wrap(async (req, res) => res.json({ units: await ownerService.listUnits(owner(req)) })));
  // La unidad se liga a una ruta del mapa (`routeId`, el nombre se toma de ella) o lleva la ruta escrita a mano (`route`).
  r.post("/units", verified, validate({ body: z.object({ ...unitFields, route: unitFields.route.optional(), routeId: routeId.optional(), fareCents: unitFields.fareCents.default(config.defaultFareCents) }).refine((b) => b.route || b.routeId, "Elige una ruta.") }), wrap(async (req, res) =>
    res.status(201).json(await ownerService.createUnit(owner(req), req.valid.body)),
  ));
  r.patch("/units/:id", verified, validate({ params: id, body: z.object({ ...unitFields, routeId: routeId.nullable(), active: z.boolean() }).partial() }), wrap(async (req, res) =>
    res.json(await ownerService.updateUnit(owner(req), req.valid.params.id, req.valid.body)),
  ));

  r.get("/routes", wrap(async (req, res) => res.json({ routes: await ownerService.listRoutes(owner(req)) })));
  r.post("/routes", verified, validate({ body: z.object(routeFields) }), wrap(async (req, res) => res.status(201).json(await ownerService.createRoute(owner(req), req.valid.body))));
  r.patch("/routes/:id", verified, validate({ params: id, body: z.object(routeFields).partial() }), wrap(async (req, res) =>
    res.json(await ownerService.updateRoute(owner(req), req.valid.params.id, req.valid.body)),
  ));
  r.delete("/routes/:id", verified, validate({ params: id }), wrap(async (req, res) => {
    await ownerService.deleteRoute(owner(req), req.valid.params.id);
    res.status(204).end();
  }));

  r.get("/drivers", wrap(async (req, res) => res.json({ drivers: await ownerService.listDrivers(owner(req)) })));
  r.post(
    "/drivers",
    verified,
    validate({ body: z.object({ ...driverFields, login: z.string().trim().min(3).max(40).regex(/^[\w.@-]+$/, "Usa letras, números, punto o guion") }) }),
    wrap(async (req, res) => res.status(201).json(await ownerService.createDriver(owner(req), req.valid.body))),
  );
  r.patch("/drivers/:id", verified, validate({ params: id, body: z.object({ ...driverFields, active: z.boolean() }).partial() }), wrap(async (req, res) =>
    res.json(await ownerService.updateDriver(owner(req), req.valid.params.id, req.valid.body)),
  ));

  // Asignar (o quitar con unitId null) la unidad de un chofer. Lo usan la pestaña de choferes y la de unidades.
  r.put("/drivers/:id/unit", validate({ params: id, body: z.object({ unitId: z.number().int().positive().max(INT4_MAX).nullable() }) }), wrap(async (req, res) =>
    res.json(await ownerService.assignUnit(owner(req), req.valid.params.id, req.valid.body.unitId)),
  ));

  // En vivo: choferes con turno abierto. La app lo consulta cada pocos segundos; nunca se cachea.
  r.get("/live", wrap(async (req, res) => {
    res.set("Cache-Control", "no-store");
    res.json(await reportService.live(owner(req)));
  }));
  r.get("/reports/summary", validate({ query: z.object({ date: dateStr.default(() => todayMx()) }) }), wrap(async (req, res) =>
    res.json(await reportService.summary(owner(req), req.valid.query.date)),
  ));
  r.get(
    "/charges",
    validate({
      query: z.object({
        date: dateStr.default(() => todayMx()),
        unitId: z.coerce.number().int().min(-INT4_MAX).max(INT4_MAX).optional(),
        driverId: z.coerce.number().int().min(-INT4_MAX).max(INT4_MAX).optional(),
        limit: z.coerce.number().int().min(1).max(100).default(50),
        offset: z.coerce.number().int().min(0).max(INT4_MAX).default(0),
      }),
    }),
    wrap(async (req, res) => {
      const { date, ...filters } = req.valid.query;
      res.json(await reportService.history(owner(req), date, filters));
    }),
  );
  return r;
}
