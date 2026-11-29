# ABORDO · Backend

Node.js ≥ 22.9 · Express · PostgreSQL (`pg`) · zod · JWT.

```bash
cp .env.example .env     # ajusta DATABASE_URL (ver "Base de datos")
npm install
npm start                # http://localhost:3000   (npm run dev recarga al editar); migra la BD al arrancar
npm test                 # pruebas de integración de punta a punta (no requiere instalar Postgres)
```

## Base de datos

PostgreSQL 14+ (probado en 16). Las tablas se crean/actualizan solas al arrancar (migraciones versionadas en
`src/db/migrations.js`, tabla `schema_migrations`, seguras con varias instancias a la vez).

| Dónde | `DATABASE_URL` |
|---|---|
| Local | `postgres://postgres:postgres@localhost:5432/abordo` (p. ej. `docker run -e POSTGRES_PASSWORD=postgres -p 5432:5432 postgres:16`) |
| **Neon** | La cadena **Pooled connection** del panel (`…-pooler…neon.tech/…?sslmode=require`). Si la BD está en reposo, la primera petición tarda unos segundos en despertarla. |
| **Render** | **Internal Database URL** si el servicio web está en Render (misma región); no necesita TLS. La *External* solo para conectarte desde tu máquina (usa TLS automáticamente). |

Variables: `DATABASE_SSL` (`auto` | `true` | `no-verify` | `false`; con `auto` manda el `?sslmode=` de la URL, si lo hay) y
`DATABASE_POOL_MAX` (default 10; mantenlo bajo con planes gratuitos). En producción `DATABASE_URL` es obligatoria.

**Pruebas.** Por defecto usan PGlite (Postgres real en WASM, en memoria). Para correrlas contra un Postgres de verdad:
`TEST_DATABASE_URL=postgres://… npm test` (crea un esquema temporal propio y lo borra al terminar; no toca tus tablas).

## Arquitectura

```
src/
├── config.js          variables de entorno validadas (zod)
├── app.js             composición de dependencias (único lugar donde se "cablea")
├── db/                pool de Postgres + migraciones versionadas (schema_migrations)
├── repositories/      SQL; nada de reglas de negocio
├── services/          reglas de negocio (auth, cobros, turnos, dueño, reportes)
├── routes/            HTTP: validación con zod + llamada al servicio
├── middleware/        autenticación por rol, manejo de errores
├── pey/               cliente del API de pey: Mock (demo) y Http (real)
└── lib/               errores, cifrado, fechas (hora de México), helpers HTTP
```

Decisiones clave:

- **Dinero en centavos enteros.** Nunca decimales.
- **Idempotencia:** un cobro solo cambia a `paid` una vez (y recibe su consecutivo `paid_seq`), aunque llegue el webhook
  y la consulta de respaldo a la vez. Con Postgres hay varias conexiones en paralelo, así que la asignación del consecutivo
  va en una transacción con `pg_advisory_xact_lock`: sin repetidos ni huecos, en el orden en que se confirman los pagos.
- **Aviso de voz sin sockets:** el chofer pide `GET /api/driver/shift/payments?afterSeq=N`; el consecutivo garantiza no perder
  ni repetir avisos aunque se vaya la señal.
- **Un turno abierto por chofer y por unidad** (índices únicos parciales). Los cobros se atribuyen al turno abierto al momento de generarse.
- **Credenciales de pey por dueño**, cifradas con AES-256-GCM (`ENCRYPTION_KEY`). La API nunca las regresa (solo `••••1234`).
- Seguridad: helmet, CORS configurable, rate limit en login y creación de cobros, bcrypt, respuestas de login que no revelan si el usuario existe.

## API

Todo bajo `/api`. Errores: `{ "error": { "code", "message", "details?" } }` con mensajes en español listos para mostrar.

| Método y ruta | Rol | Descripción |
|---|---|---|
| `GET/PUT/DELETE /auth/avatar` (foto de perfil, JPG/PNG/WebP hasta 500 KB, se guarda en la base) · `POST /auth/login` (con `role`: `owner`, `driver` o `passenger`) · `POST /auth/register-owner` · `POST /auth/register-passenger` · `GET /auth/me` | — | Sesión (JWT) |
| `GET /public/units/:code` | público | Datos de la unidad y precio; `payeeName` = titular que confirmó pey; `routePath`/`stops` si la unidad está ligada a una ruta del mapa |
| `GET /public/routes` | público | Rutas con mapa de todos los dueños verificados: `{ routes: [{ id, name, routePath: [[lat,lng],…], stops: [{ name, lat, lng, kind }], units }] }` |
| `POST /public/units/:code/charges` | público | Genera el cobro CoDi (`payerPhone` opcional para push). Con token de pasajero el cobro queda en su historial y, si no manda `payerPhone`, usa el celular de su cuenta vinculada |
| `GET /public/charges/:id` | público | Estado del cobro (consulta a pey si sigue pendiente) |
| `POST /public/charges/:id/report` | público | Reporta la unidad (`reason`: `not_this_route`, `wrong_owner`, `other`). Solo con un cobro **ya pagado** |
| `GET /driver/units` · `GET/POST/DELETE /driver/shift` · `GET /driver/shift/payments` | chofer | Turno y pagos nuevos |
| `GET /passenger/me` · `PUT/DELETE /passenger/account` · `GET /passenger/payments?limit=` | pasajero | Perfil, cuenta vinculada (celular enmascarado `••••••1234`), historial y total pagado del mes |
| `GET/PUT /owner/settings` | dueño | CLABE y llaves de pey. Al guardar se verifican solas con pey; la respuesta trae `verification` |
| `POST /owner/verification` | dueño | Reintenta la verificación ahora (normalmente se reintenta sola) |
| `GET/POST/PATCH /owner/units` · `GET/POST/PATCH /owner/drivers` | dueño | Administración. Crear/editar exige cuenta verificada (`403 owner_not_verified`) Al crear un chofer, su `login` solo debe ser único entre los choferes de ese dueño; si otra cuenta ya lo usa, se le asigna `login.<negocio>` (o `login.<id del dueño>`) y la respuesta trae el `login` final |
| `GET/POST/PATCH/DELETE /owner/routes` | dueño | Rutas con mapa: `points: [{ lat, lng, name? }]` en orden (primero = inicio, último = fin, el resto paradas; 2–60 puntos dentro de México). `routePath: [[lat, lng], …]` (opcional, hasta 5000) es el camino por calles que calcula la app; se guarda y se devuelve igual a todos (si se cambian los puntos sin mandarlo, se descarta y se usan los puntos). Crear/editar exige cuenta verificada. Las unidades se ligan con `routeId` |
| `GET /owner/reports/summary?date=` · `GET /owner/charges?date=` | dueño | Cuadre e historial (día en hora de México) |
| `POST /webhooks/pey` | pey | Estatus del cobro; verifica `x-pey-signature` (HMAC-SHA256 del cuerpo) |

## Verificación automática de dueños

Cualquiera puede crear una cuenta de dueño, pero **nace inerte**: no puede dar de alta unidades ni choferes, y sus unidades no
aceptan pagos, hasta que pey valide sus datos de cobro. No interviene ninguna persona de tu lado.

1. El dueño guarda CLABE + llaves de pey (`PUT /owner/settings`). La CLABE se valida localmente (18 dígitos y dígito de control).
2. El backend le pregunta a pey (`pey.verifyAccount`): ¿las llaves son válidas?, ¿la CLABE es una cuenta destino suya? y ¿quién es el titular?
3. El titular debe coincidir con el nombre del dueño **o** con el nombre de su negocio (`src/lib/names.js`: sin importar orden,
   acentos ni "S.A. de C.V."; mínimo 2 palabras). Así un dueño no puede usar llaves de otra persona.
4. Si todo cuadra, `verified_at` se llena y se desbloquea todo. Si no, `verification.status = "rejected"` con el motivo
   (`invalid_clabe`, `invalid_credentials`, `holder_mismatch`, `clabe_in_use`, `holder_unknown`) y un mensaje para el dueño.

Reglas que mantienen la protección:

- **Cambiar la CLABE o las llaves quita la verificación en la misma operación** (`cred_rev`): no se puede verificar con unas llaves y
  luego desviar el dinero a otra cuenta. Un resultado de pey que llega después de un cambio se descarta.
- **Una CLABE verificada pertenece a un solo dueño** (índice único parcial `uq_verified_clabe`). Solo cuenta entre verificadas, así nadie
  puede "apartar" la CLABE de otra persona escribiéndola antes.
- **Si pey no responde** el dueño queda `pending` (no rechazado) y `server.js` reintenta cada `OWNER_VERIFY_INTERVAL_SECONDS` (300 por
  defecto, 0 = apagado). Ese mismo proceso verifica a los dueños anteriores a esta función. Los rechazados no se reintentan solos hasta
  que corrijan algo, para no golpear a pey con llaves malas.
- El registro de dueño tiene su propio límite por IP (10/hora) y cada intento de verificación se limita por dueño (20/hora).
- En modo demo (`PEY_MODE=mock`) se acepta cualquier llave salvo las que empiezan con `pey_bad`, y no se compara el titular.
  En `live`, un titular que pey no confirme **no** verifica.

## Anti-suplantación de ruta

La verificación de arriba prueba que el dueño es titular de *una cuenta pey*, no que sea el concesionario de la "Ruta 52": no hay una
fuente pública que lo confirme, así que se automatiza lo que sí se puede:

1. **El pasajero ve a quién le paga.** `GET /public/units/:code` devuelve `payeeName`, el titular que confirmó pey (nunca el "nombre de
   negocio" que escribió el dueño). La app lo muestra en "Confirma tu pasaje".
2. **Solo reporta quien ya pagó.** `POST /public/charges/:id/report` exige un cobro pagado de esa unidad (un reporte por cobro): suplantar
   a un competidor cuesta pagarle pasajes reales.
3. **La unidad se suspende sola** (`TRUST_SUSPEND_HOURS`, 48 h) cuando hay al menos `TRUST_MIN_REPORTS` pasajeros distintos y, si tiene
   mucho movimiento, `TRUST_REPORT_RATIO` de sus pagos en `TRUST_WINDOW_DAYS` días. Después de una suspensión solo cuentan reportes nuevos.
4. **La reincidencia sanciona al dueño**: si `TRUST_OWNER_UNIT_LIMIT` unidades distintas suyas se suspenden en `TRUST_OWNER_WINDOW_DAYS` días,
   el dueño queda suspendido (no se reactiva solo, ni cambiando CLABE o llaves) y su CLABE se bloquea (`blocked_clabes`) para cualquier otra cuenta.
5. **Cuentas nuevas con tope**: `NEW_OWNER_MAX_UNITS` unidades durante `NEW_OWNER_DAYS` días desde su primera verificación; luego se quita solo.

Límites que conviene conocer: un rival con ganas puede pagar pasajes para reportar a un competidor (la razón proporcional y el costo de pagar
cada reporte lo encarecen, pero no lo eliminan); y una cuenta suspendida por error no tiene apelación automática. Para levantar una suspensión:

```sql
UPDATE owner_settings SET suspended_at = NULL, suspended_reason = NULL WHERE owner_id = <id>;
DELETE FROM blocked_clabes WHERE clabe = '<su CLABE>';
-- la verificación con pey se repite sola en la siguiente vuelta del proceso periódico
```

## Conectar el API real de pey

1. Ajusta `src/pey/HttpPeyClient.js` a la documentación (rutas, nombres de campos, firma del webhook). Es el único archivo que lo conoce.
   Incluye `verifyAccount` (validar llaves + CLABE + titular): si pey no ofrece algo equivalente, la verificación automática no es posible y hay que decidir otra vía.
2. `.env`: `PEY_MODE=live`, `PEY_API_BASE_URL`, `PEY_WEBHOOK_SECRET`, y en producción `JWT_SECRET` + `ENCRYPTION_KEY`.
3. Registra `https://TU_DOMINIO/api/webhooks/pey` como webhook de estatus en el Panel de pey.
4. Recuerda: el ambiente productivo de pey requiere validación de la persona/empresa titular; solicítalo con tiempo (regla 8 del Hackatón).
