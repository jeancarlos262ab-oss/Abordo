/**
 * Migraciones versionadas. Regla de oro: NUNCA edites una migración ya publicada;
 * agrega una nueva al final del arreglo. La versión aplicada se guarda en `schema_migrations`.
 */
export const MIGRATIONS = [
  /* 1 · esquema inicial */
  `
  CREATE TABLE users (
    id          INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    role        TEXT NOT NULL CHECK (role IN ('owner','driver')),
    owner_id    INTEGER REFERENCES users(id),          -- NULL para dueños
    name        TEXT NOT NULL,
    login       TEXT NOT NULL,
    secret_hash TEXT NOT NULL,
    active      BOOLEAN NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
  );
  -- Login único sin distinguir mayúsculas (equivale al COLLATE NOCASE de SQLite, sin extensiones).
  CREATE UNIQUE INDEX uq_users_login ON users (lower(login));
  CREATE INDEX idx_users_owner ON users (owner_id);

  CREATE TABLE owner_settings (
    owner_id        INTEGER PRIMARY KEY REFERENCES users(id),
    business_name   TEXT NOT NULL DEFAULT '',
    clabe           TEXT NOT NULL DEFAULT '',
    pey_api_key_enc TEXT,
    pey_secret_enc  TEXT,
    pey_key_hint    TEXT NOT NULL DEFAULT ''
  );

  CREATE TABLE units (
    id          INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_id    INTEGER NOT NULL REFERENCES users(id),
    code        TEXT NOT NULL CONSTRAINT uq_units_code UNIQUE,   -- código público (QR fijo)
    label       TEXT NOT NULL,                                   -- "Unidad 14"
    route       TEXT NOT NULL,                                   -- "Ruta 52"
    fare_cents  INTEGER NOT NULL,
    active      BOOLEAN NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
  );
  CREATE INDEX idx_units_owner ON units (owner_id);

  CREATE TABLE shifts (
    id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    driver_id  INTEGER NOT NULL REFERENCES users(id),
    unit_id    INTEGER NOT NULL REFERENCES units(id),
    started_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    ended_at   TIMESTAMPTZ
  );
  -- Un turno abierto por chofer y por unidad (también protege contra carreras entre peticiones).
  CREATE UNIQUE INDEX uq_open_shift_driver ON shifts (driver_id) WHERE ended_at IS NULL;
  CREATE UNIQUE INDEX uq_open_shift_unit   ON shifts (unit_id)   WHERE ended_at IS NULL;

  CREATE TABLE charges (
    id           UUID PRIMARY KEY,                  -- UUID impredecible
    owner_id     INTEGER NOT NULL REFERENCES users(id),
    unit_id      INTEGER NOT NULL REFERENCES units(id),
    shift_id     INTEGER REFERENCES shifts(id),
    driver_id    INTEGER REFERENCES users(id),
    amount_cents INTEGER NOT NULL,
    status       TEXT NOT NULL CHECK (status IN ('pending','paid','failed','expired')),
    pey_ref      TEXT,
    qr_payload   TEXT,
    pay_link     TEXT,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at   TIMESTAMPTZ NOT NULL,
    paid_at      TIMESTAMPTZ,
    paid_seq     INTEGER
  );
  CREATE INDEX idx_charges_paid       ON charges (owner_id, paid_at) WHERE status = 'paid';
  CREATE INDEX idx_charges_shift_seq  ON charges (shift_id, paid_seq);
  CREATE INDEX idx_charges_paid_seq   ON charges (paid_seq) WHERE paid_seq IS NOT NULL;
  CREATE UNIQUE INDEX uq_charges_pey_ref ON charges (pey_ref) WHERE pey_ref IS NOT NULL;
  `,

  /* 2 · pasajeros con cuenta: rol, cuenta vinculada para CoDi y cobros atribuidos al pasajero */
  `
  ALTER TABLE users DROP CONSTRAINT IF EXISTS users_role_check;
  ALTER TABLE users ADD CONSTRAINT users_role_check CHECK (role IN ('owner','driver','passenger'));

  CREATE TABLE passenger_accounts (
    passenger_id INTEGER PRIMARY KEY REFERENCES users(id),
    holder       TEXT NOT NULL,
    phone        TEXT NOT NULL,                        -- celular (10 dígitos) registrado en su banco para CoDi
    bank         TEXT NOT NULL,
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
  );

  ALTER TABLE charges ADD COLUMN passenger_id INTEGER REFERENCES users(id);   -- NULL: pagó sin cuenta
  CREATE INDEX idx_charges_passenger ON charges (passenger_id, created_at DESC) WHERE passenger_id IS NOT NULL;
  `,

  /* 3 · foto de perfil: una por usuario, guardada en la base (JPEG, PNG o WebP de hasta 500 KB) */
  `
  CREATE TABLE user_avatars (
    user_id    INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    mime       TEXT NOT NULL CHECK (mime IN ('image/jpeg','image/png','image/webp')),
    data       BYTEA NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
  );
  `,

  /* 4 · verificación automática del dueño: solo cobra quien pey valida (credenciales + CLABE + titular) */
  `
  ALTER TABLE owner_settings
    ADD COLUMN cred_rev                INTEGER NOT NULL DEFAULT 0,   -- sube cada vez que cambian CLABE o llaves
    ADD COLUMN verified_at             TIMESTAMPTZ,                  -- NULL = sin verificar (no puede cobrar)
    ADD COLUMN verified_holder         TEXT,                         -- titular que confirmó pey
    ADD COLUMN verification_reason     TEXT,                         -- por qué no pasó (NULL = aún no se revisa)
    ADD COLUMN verification_checked_at TIMESTAMPTZ;

  -- Una CLABE verificada pertenece a un solo dueño. Solo cuenta entre verificadas: así nadie puede
  -- "apartar" la CLABE de otra persona escribiéndola primero (no podría verificarla sin sus llaves de pey).
  CREATE UNIQUE INDEX uq_verified_clabe ON owner_settings (clabe) WHERE verified_at IS NOT NULL;
  CREATE INDEX idx_settings_unverified ON owner_settings (owner_id) WHERE verified_at IS NULL;
  `,

  /* 5 · anti-suplantación de ruta: reportes de pasajeros que pagaron, suspensión automática y bloqueo de CLABE */
  `
  -- Un reporte solo lo puede hacer quien pagó en esa unidad: cada reporte cuelga de un cobro pagado (y solo uno por cobro).
  CREATE TABLE unit_reports (
    id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    unit_id    INTEGER NOT NULL REFERENCES units(id),
    charge_id  UUID NOT NULL CONSTRAINT uq_report_charge UNIQUE REFERENCES charges(id),
    reporter   TEXT NOT NULL,        -- 'p:<pasajero>' si tenía cuenta; 'c:<cobro>' si pagó sin cuenta
    reason     TEXT NOT NULL CHECK (reason IN ('not_this_route','wrong_owner','other')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
  );
  CREATE INDEX idx_reports_unit ON unit_reports (unit_id, created_at DESC);

  -- Cada suspensión automática de una unidad (temporal). Sirve también de historial para escalar al dueño.
  CREATE TABLE unit_flags (
    id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    unit_id    INTEGER NOT NULL REFERENCES units(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    ends_at    TIMESTAMPTZ NOT NULL
  );
  CREATE INDEX idx_flags_unit ON unit_flags (unit_id, ends_at DESC);

  ALTER TABLE owner_settings
    ADD COLUMN suspended_at       TIMESTAMPTZ,    -- dueño suspendido por reportes repetidos: no se reactiva solo
    ADD COLUMN suspended_reason   TEXT,
    ADD COLUMN first_verified_at  TIMESTAMPTZ;    -- primera vez que pey lo verificó (para el periodo de prueba)

  CREATE TABLE blocked_clabes (
    clabe      TEXT PRIMARY KEY,
    reason     TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
  );
  `,

  /* 6 · rutas con mapa: el dueño marca el inicio, las paradas y el fin; las unidades se ligan a una ruta */
  `
  CREATE TABLE routes (
    id         INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    owner_id   INTEGER NOT NULL REFERENCES users(id),
    name       TEXT NOT NULL,
    -- Puntos en orden: [{"lat":19.43,"lng":-99.13,"name":"Zócalo"}, ...]. El primero es el inicio, el último el fin y los de en medio, paradas.
    points     JSONB NOT NULL,
    active     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
  );
  CREATE INDEX idx_routes_owner ON routes (owner_id);
  CREATE UNIQUE INDEX uq_routes_owner_name ON routes (owner_id, lower(name)) WHERE active;

  ALTER TABLE units ADD COLUMN route_id INTEGER REFERENCES routes(id);   -- NULL: unidad con ruta escrita a mano (solo texto)
  CREATE INDEX idx_units_route ON units (route_id) WHERE route_id IS NOT NULL;
  `,

  /* 7 · trazo por calles: la app lo calcula al marcar los puntos y aquí se guarda para que todos vean la misma ruta */
  `
  -- [[lat,lng], ...] siguiendo las calles. NULL (rutas viejas): se usan los puntos unidos en línea recta.
  ALTER TABLE routes ADD COLUMN route_path JSONB;
  `,

  /* 8 · seguimiento en vivo: última posición GPS de cada unidad con turno abierto (una fila por unidad) */
  `
  CREATE TABLE unit_positions (
    unit_id     INTEGER PRIMARY KEY REFERENCES units(id),
    shift_id    INTEGER NOT NULL REFERENCES shifts(id),
    lat         DOUBLE PRECISION NOT NULL,
    lng         DOUBLE PRECISION NOT NULL,
    heading     REAL,            -- rumbo en grados (0 = norte); NULL si aún no se conoce
    speed       REAL,            -- m/s
    off_route_m REAL,            -- distancia al trazo de su ruta; NULL si la unidad no tiene ruta con trazo
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
  );
  CREATE INDEX idx_unit_positions_updated ON unit_positions (updated_at);
  `,
  /* 9 · estado del viaje: tras pagar, el viaje queda "en curso" hasta que el pasajero lo marca como finalizado */
  `
  ALTER TABLE charges ADD COLUMN trip_finished_at TIMESTAMPTZ;   -- NULL + status 'paid' = viaje en curso
  -- Los cobros ya pagados antes de esta versión no tienen viaje que seguir.
  UPDATE charges SET trip_finished_at = COALESCE(paid_at, now()) WHERE status = 'paid';
  CREATE INDEX idx_charges_active_trip ON charges (passenger_id, paid_at DESC) WHERE status = 'paid' AND trip_finished_at IS NULL;
  `,
  /* 10 · el chofer termina su turno: los viajes de ese turno se cierran solos y el pasajero ve por qué */
  `
  -- NULL = lo finalizó el pasajero (o es un viaje viejo); 'driver_shift_ended' = el chofer cerró su turno.
  ALTER TABLE charges ADD COLUMN trip_end_reason TEXT;
  CREATE INDEX idx_charges_shift_active_trip ON charges (shift_id) WHERE status = 'paid' AND trip_finished_at IS NULL;
  `,
  /* 11 · asignación de unidades: el dueño decide si los choferes escogen unidad o si él se las asigna */
  `
  -- 'driver_choice' = el chofer escoge su unidad al empezar turno; 'owner_assigns' = solo puede usar la que el dueño le asignó.
  ALTER TABLE owner_settings ADD COLUMN assignment_mode TEXT NOT NULL DEFAULT 'driver_choice' CHECK (assignment_mode IN ('driver_choice','owner_assigns'));
  -- Unidad asignada a cada chofer (una por chofer) y un solo chofer por unidad.
  ALTER TABLE users ADD COLUMN assigned_unit_id INTEGER REFERENCES units(id);
  CREATE UNIQUE INDEX uq_driver_assigned_unit ON users (assigned_unit_id) WHERE assigned_unit_id IS NOT NULL;
  `,
];
