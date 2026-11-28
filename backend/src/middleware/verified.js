import { AppError } from "../lib/errors.js";

/**
 * Un dueño sin verificar puede entrar a la app y completar sus datos de cobro, pero no dar de alta unidades ni
 * choferes. Se consulta la base en cada petición (no va en el token) para que un cambio de CLABE o llaves surta
 * efecto al instante.
 */
export const requireVerifiedOwner = (ownerService) => async (req, _res, next) => {
  try {
    if (await ownerService.isVerified(req.user.id)) return next();
    next(new AppError(403, "owner_not_verified", "Primero verifica tu cuenta de cobro en Ajustes."));
  } catch (err) {
    next(err);
  }
};
