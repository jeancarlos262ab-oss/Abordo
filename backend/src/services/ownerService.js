import { uniqueViolationOf } from "../db/errors.js";
import { isValidClabe } from "../lib/clabe.js";
import { AppError, badRequest, conflict, notFound } from "../lib/errors.js";
import { namesMatch } from "../lib/names.js";

const DRIVER_TAKEN = "Ya tienes un chofer con ese usuario. Elige otro.";

/** Marca corta y segura del dueño para armar usuarios de choferes: "Combis Lucía" → "combislucia". */
const ownerTag = (login) =>
  String(login ?? "")
    .normalize("NFD")
    .replace(/\p{M}/gu, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "")
    .slice(0, 15);

/** Por qué una cuenta no pasó la verificación, en palabras para el dueño. */
const REASON_TEXT = {
  invalid_clabe: "La CLABE no es válida. Revisa los 18 dígitos.",
  invalid_credentials: "pey no reconoció tus llaves. Cópialas otra vez desde tu cuenta de pey.",
  holder_mismatch: "El titular de la cuenta en pey no coincide con tu nombre ni con el nombre de tu negocio. Corrige alguno de los dos.",
  holder_unknown: "pey no nos confirmó quién es el titular de la cuenta, así que no pudimos verificarla.",
  clabe_in_use: "Esa CLABE ya está verificada en otra cuenta.",
  clabe_blocked: "Esa CLABE no se puede usar en ABORDO.",
  pey_unavailable: "No pudimos comunicarnos con pey. Lo volvemos a intentar solos en unos minutos.",
};

/** Estado de verificación que ve la app. `pending` y `rejected` bloquean el cobro igual; cambia lo que se le dice al dueño. */
const verificationView = (s) => {
  if (s.suspendedAt) return { status: "suspended", message: "Suspendimos tu cuenta porque varios pasajeros reportaron tus unidades. Si crees que es un error, contáctanos." };
  if (s.verifiedAt) return { status: "verified", holder: s.verifiedHolder, verifiedAt: s.verifiedAt };
  if (!s.clabe || !s.peyKeyEnc) return { status: "incomplete" };
  const reason = s.verificationReason;
  if (!reason || reason === "pey_unavailable") return { status: "pending", reason: reason ?? undefined, message: reason ? REASON_TEXT[reason] : "Estamos verificando tus datos con pey." };
  return { status: "rejected", reason, message: REASON_TEXT[reason] ?? "No pudimos verificar tu cuenta." };
};

export function ownerService({ users, units, routes, settings, vault, auth, config, pey }) {
  const view = (s) => ({
    businessName: s.businessName,
    clabe: s.clabe,
    peyConfigured: !!s.peyKeyEnc,
    peyKeyHint: s.peyKeyHint,
    verification: verificationView(s),
    assignmentMode: s.assignmentMode,
  });
  const unitBrief = (u) => (u ? { id: u.id, label: u.label, route: u.route, routeId: u.routeId, fareCents: u.fareCents } : null);
  const driverView = ({ id, name, login, active }, assignedUnit = null) => ({ id, name, login, active, assignedUnit: unitBrief(assignedUnit) });
  const routeView = ({ ownerId, ...r }) => r;
  const unitView = (u, assignedDriver = null) => ({
    ...u,
    ownerId: undefined,
    qrContent: `${config.publicBaseUrl}/u/${u.code}`,
    assignedDriver: assignedDriver ? { id: assignedDriver.id, name: assignedDriver.name } : null,
  });

  // Helpers sobre un `settings` ya leído: permiten consultar la base UNA vez por operación.
  // Cobrar exige datos completos Y que pey los haya verificado (cualquier cambio de CLABE o llaves quita la verificación).
  const canChargeWith = (s) => !!s.clabe && !!s.peyKeyEnc && !!s.verifiedAt && !s.suspendedAt;
  const credentialsOf = (s) => ({
    apiKey: s.peyKeyEnc ? vault.decrypt(s.peyKeyEnc) : null,
    apiSecret: s.peySecretEnc ? vault.decrypt(s.peySecretEnc) : null,
  });

  /** Revisa los datos de cobro contra pey. Devuelve el resultado; no escribe nada. */
  async function check(owner, s) {
    const fail = (reason) => ({ ok: false, reason });
    if (!isValidClabe(s.clabe)) return fail("invalid_clabe");
    if (await settings.isClabeBlocked(s.clabe)) return fail("clabe_blocked"); // CLABE de una cuenta suspendida por reportes
    let r;
    try {
      r = await pey.verifyAccount({ credentials: credentialsOf(s), clabe: s.clabe });
    } catch (e) {
      if (e instanceof AppError) return fail("pey_unavailable"); // pey caído o lento: no es culpa del dueño, se reintenta
      throw e;
    }
    if (!r.valid) return fail(r.reason === "invalid_clabe" ? "invalid_clabe" : "invalid_credentials");
    if (r.holderName == null) {
      // El demo no conoce al titular. En producción un titular sin confirmar NO es verificación.
      return config.pey.mode === "live" ? fail("holder_unknown") : { ok: true, holder: null };
    }
    if (!namesMatch(r.holderName, owner.name) && !namesMatch(r.holderName, s.businessName)) return fail("holder_mismatch");
    return { ok: true, holder: r.holderName };
  }

  /** Verifica si hace falta (datos completos y aún sin verificar) y guarda el resultado. Idempotente y seguro en paralelo. */
  async function verify(ownerId) {
    const s = await settings.get(ownerId);
    if (s.verifiedAt || s.suspendedAt || !s.clabe || !s.peyKeyEnc) return s;
    const owner = await users.findById(ownerId);
    if (!owner?.active || owner.role !== "owner") return s;
    const outcome = await check(owner, s);
    try {
      return (await settings.recordVerification(ownerId, s.credRev, outcome)) ?? (await settings.get(ownerId));
    } catch (err) {
      if (uniqueViolationOf(err) !== "uq_verified_clabe") throw err;
      return (await settings.recordVerification(ownerId, s.credRev, { ok: false, reason: "clabe_in_use" })) ?? (await settings.get(ownerId));
    }
  }

  const MAX_ROUTES = 30;

  /** Si la unidad se liga a una ruta (`routeId`), el nombre de la ruta se guarda como su texto de ruta. */
  async function withRoute(ownerId, data) {
    if (data.routeId === undefined || data.routeId === null) return data;
    const r = await routes.findOwned(ownerId, data.routeId);
    if (!r) throw notFound("No encontramos esa ruta.");
    return { ...data, route: r.name };
  }

  return {
    canChargeWith,
    credentialsOf,
    getSettings: (ownerId) => settings.get(ownerId),
    async settingsView(ownerId) {
      return view(await settings.get(ownerId));
    },
    async saveSettings(ownerId, { businessName, clabe, peyApiKey, peyApiSecret }) {
      await settings.save(ownerId, {
        businessName,
        clabe,
        peyKeyEnc: peyApiKey ? vault.encrypt(peyApiKey) : undefined,
        peySecretEnc: peyApiSecret ? vault.encrypt(peyApiSecret) : undefined,
        peyKeyHint: peyApiKey ? `••••${peyApiKey.slice(-4)}` : undefined,
      });
      return view(await verify(ownerId)); // verificación automática al guardar: sin aprobación manual de nadie
    },
    /** Reintenta ahora la verificación (por si pey no respondía o el dueño corrigió algo fuera de los ajustes). */
    async verifyNow(ownerId) {
      return view(await verify(ownerId));
    },
    /** Para el proceso periódico: verifica a los dueños pendientes. Un fallo en uno no detiene a los demás. */
    async verifyPending(limit = 20) {
      let done = 0;
      for (const id of await settings.listPendingVerification(limit)) {
        try {
          await verify(id);
          done++;
        } catch {
          /* se reintenta en la siguiente vuelta */
        }
      }
      return done;
    },
    /** Lo que el pasajero necesita saber de a quién le va a pagar: si la unidad cobra y el titular que confirmó pey. */
    async payee(ownerId) {
      const s = await settings.get(ownerId);
      return { canCharge: canChargeWith(s), holder: s.verifiedHolder };
    },
    async isVerified(ownerId) {
      return !!(await settings.get(ownerId)).verifiedAt;
    },
    async getPeyCredentials(ownerId) {
      return credentialsOf(await settings.get(ownerId));
    },
    /** Un dueño puede cobrar si tiene CLABE y llaves y pey ya las verificó. */
    async canCharge(ownerId) {
      return canChargeWith(await settings.get(ownerId));
    },

    async listUnits(ownerId) {
      const [list, drivers] = await Promise.all([units.list(ownerId), users.listDrivers(ownerId)]);
      const byUnit = new Map(drivers.filter((d) => d.assignedUnitId != null).map((d) => [d.assignedUnitId, d]));
      return list.map((u) => unitView(u, byUnit.get(u.id)));
    },
    async createUnit(ownerId, data) {
      // Periodo de prueba: una cuenta recién verificada tiene tope de unidades, y se amplía sola con el tiempo.
      const { newOwnerMaxUnits: max, newOwnerDays: days } = config.trust;
      const since = (await settings.get(ownerId)).firstVerifiedAt;
      if (since && Date.now() - Date.parse(since) < days * 86_400_000 && (await units.list(ownerId)).length >= max) {
        throw new AppError(409, "unit_limit", `Tu cuenta es nueva y por ahora puede tener hasta ${max} unidades. El límite se quita solo con el tiempo.`);
      }
      return unitView(await units.create(ownerId, await withRoute(ownerId, data)));
    },
    async updateUnit(ownerId, id, data) {
      if (!(await units.findOwned(ownerId, id))) throw notFound("No encontramos esa unidad.");
      const saved = await units.update(id, await withRoute(ownerId, data));
      const holder = (await users.listDrivers(ownerId)).find((d) => d.assignedUnitId === saved.id);
      return unitView(saved, holder);
    },

    // Rutas con mapa: inicio, paradas y fin los marca el dueño.
    async listRoutes(ownerId) {
      return (await routes.list(ownerId)).map(routeView);
    },
    async createRoute(ownerId, data) {
      if ((await routes.count(ownerId)) >= MAX_ROUTES) throw new AppError(409, "route_limit", `Puedes tener hasta ${MAX_ROUTES} rutas.`);
      try {
        return routeView(await routes.create(ownerId, data));
      } catch (err) {
        if (uniqueViolationOf(err) === "uq_routes_owner_name") throw conflict("Ya tienes una ruta con ese nombre.");
        throw err;
      }
    },
    async updateRoute(ownerId, id, data) {
      const r = await routes.findOwned(ownerId, id);
      if (!r) throw notFound("No encontramos esa ruta.");
      if (data.name === undefined && data.points === undefined && data.routePath === undefined) throw badRequest("No hay nada que cambiar.");
      try {
        const saved = routeView(await routes.update(id, data));
        // Las unidades ligadas guardan el nombre como texto: si la ruta cambia de nombre, se actualizan.
        if (data.name && data.name !== r.name) await units.renameRoute(id, data.name);
        return saved;
      } catch (err) {
        if (uniqueViolationOf(err) === "uq_routes_owner_name") throw conflict("Ya tienes una ruta con ese nombre.");
        throw err;
      }
    },
    async deleteRoute(ownerId, id) {
      if (!(await routes.findOwned(ownerId, id))) throw notFound("No encontramos esa ruta.");
      await routes.remove(id);
    },
    /** Mapa público: las rutas de todos los dueños verificados. */
    async publicRoutes() {
      return (await routes.listPublic()).map(({ ownerId, active, ...r }) => r);
    },

    async listDrivers(ownerId) {
      const [drivers, list] = await Promise.all([users.listDrivers(ownerId), units.list(ownerId)]);
      const byId = new Map(list.map((u) => [u.id, u]));
      return drivers.map((d) => driverView(d, byId.get(d.assignedUnitId)));
    },
    /** Quién escoge la unidad: los choferes ('driver_choice') o el dueño ('owner_assigns'). */
    async setAssignmentMode(ownerId, mode) {
      return view(await settings.setAssignmentMode(ownerId, mode));
    },
    /** Asigna una unidad a un chofer (o se la quita con `unitId` null). Una unidad solo tiene un chofer: si ya era de otro, se mueve. */
    async assignUnit(ownerId, driverId, unitId) {
      const driver = await users.findDriver(ownerId, driverId);
      if (!driver) throw notFound("No encontramos a ese chofer.");
      if (unitId == null) return driverView(await users.setAssignedUnit(driverId, null));
      if (!driver.active) throw conflict("Ese chofer no tiene acceso. Actívalo para asignarle una unidad.");
      const unit = await units.findOwned(ownerId, unitId);
      if (!unit) throw notFound("No encontramos esa unidad.");
      if (!unit.active) throw conflict("Esa unidad está apagada. Enciéndela para asignarla.");
      return driverView(await users.setAssignedUnit(driverId, unit.id), unit);
    },
    /**
     * El usuario del chofer solo tiene que ser único entre SUS choferes: que otro dueño (o un pasajero) ya use
     * "juan" no es asunto de este dueño. Como el inicio de sesión sigue siendo global, si el usuario ya lo tiene
     * otra cuenta se le asigna una variante ("juan.combislucia", y en último caso "juan.<id del dueño>") y se
     * devuelve el usuario final para que el dueño se lo dé al chofer.
     */
    async createDriver(ownerId, { name, login, pin }) {
      const owner = await users.findById(ownerId);
      const tag = ownerTag(owner?.login);
      const candidates = [login, ...(tag ? [`${login}.${tag}`] : []), `${login}.${ownerId}`];
      const ownDriver = (u) => u?.role === "driver" && u.ownerId === ownerId;
      const secretHash = await auth.hash(pin);
      for (const candidate of candidates) {
        const holder = await users.findByLogin(candidate);
        if (holder) {
          if (ownDriver(holder)) throw conflict(DRIVER_TAKEN);
          continue; // lo usa otra cuenta: se prueba la siguiente variante
        }
        try {
          return driverView(await users.create({ role: "driver", ownerId, name, login: candidate, secretHash }));
        } catch (err) {
          if (uniqueViolationOf(err) !== "uq_users_login") throw err;
          // Alguien lo tomó justo ahora. Si fue otra petición de este mismo dueño es un repetido; si no, siguiente variante.
          if (ownDriver(await users.findByLogin(candidate))) throw conflict(DRIVER_TAKEN);
        }
      }
      throw conflict("Ese usuario ya existe. Prueba con otro.");
    },
    async updateDriver(ownerId, id, { name, active, pin }) {
      if (!(await users.findDriver(ownerId, id))) throw notFound("No encontramos a ese chofer.");
      if (name === undefined && active === undefined && pin === undefined) throw badRequest("No hay nada que cambiar.");
      const saved = await users.update(id, { name, active, secretHash: pin ? await auth.hash(pin) : undefined });
      return driverView(saved, saved.assignedUnitId ? await units.findById(saved.assignedUnitId) : null);
    },
  };
}
