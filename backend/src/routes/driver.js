import { Router } from "express";
import { z } from "zod";
import { INT4_MAX, validate, wrap } from "../lib/http.js";

export function driverRoutes({ shiftService }) {
  const r = Router();
  r.get("/units", wrap(async (req, res) => res.json({ units: await shiftService.availableUnits(req.user) })));
  // Modo de asignación del dueño y, si él asigna, la unidad de este chofer (para mostrar "Empezar" sin elegir).
  r.get("/assignment", wrap(async (req, res) => {
    res.set("Cache-Control", "no-store");
    res.json(await shiftService.assignment(req.user));
  }));
  r.get("/shift", wrap(async (req, res) => res.json(await shiftService.current(req.user))));
  r.post("/shift", validate({ body: z.object({ unitId: z.number().int().max(INT4_MAX).optional() }) }), wrap(async (req, res) => res.status(201).json(await shiftService.start(req.user, req.valid.body.unitId))));
  r.delete("/shift", wrap(async (req, res) => res.json(await shiftService.end(req.user))));
  // Posición GPS del teléfono (cada pocos segundos mientras hay turno). Dentro de México, con holgura.
  r.post("/shift/position", validate({ body: z.object({
    lat: z.number().min(14).max(33.5),
    lng: z.number().min(-119).max(-86),
    heading: z.number().min(0).max(360).optional(),
    speed: z.number().min(0).max(80).optional(),
  }) }), wrap(async (req, res) => res.json(await shiftService.reportPosition(req.user, req.valid.body))));
  r.get("/shift/payments", validate({ query: z.object({ afterSeq: z.coerce.number().int().min(0).max(INT4_MAX).default(0) }) }), wrap(async (req, res) =>
    res.json(await shiftService.newPayments(req.user, req.valid.query.afterSeq)),
  ));
  return r;
}
