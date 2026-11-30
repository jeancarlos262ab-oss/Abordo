# ABORDO — backend en AWS

Todo el proyecto se despliega con **AWS CDK** (Python):

- **API:** API Gateway (HTTP API) + Lambda (Python 3.12, ARM64), una función por área.
- **Base de datos:** DynamoDB (una tabla, 3 índices, TTL, respaldo continuo).
- **Seguridad:** las llaves de pey de cada dueño se cifran con KMS; el secreto maestro (JWT) vive en Secrets Manager.
- **Tareas programadas:** EventBridge dispara cada 5 minutos la verificación de dueños pendientes.

```
 App ─► API Gateway ─┬─ /api/auth/*       ─► Lambda auth
 (HTTP API, CORS,    ├─ /api/public/*,    ─► Lambda public    ─┐
  throttling global) │   /health                              │
                     ├─ /api/driver/*     ─► Lambda driver     ├─► DynamoDB          (todas)
                     ├─ /api/passenger/*  ─► Lambda passenger  ├─► KMS               (public, owner, webhooks, sweep)
                     ├─ /api/owner/*      ─► Lambda owner      ├─► Secrets Manager   (todas)
                     └─ /api/webhooks/*   ─► Lambda webhooks  ─┘
 EventBridge (cada 5 min) ─► Lambda verify-sweep
```

## Estructura

```
infra/            CDK: app.py, cdk.json, abordo_cdk/stack.py
backend/abordo/   código de las Lambdas
  handlers/       un módulo por área (= una Lambda) + verify_sweep
  services/       lógica de negocio
  repos/          acceso a DynamoDB (aquí vive el diseño de claves)
  db.py keys.py   capa DynamoDB y formato de claves
backend/layer/    dependencias nativas (bcrypt, PyJWT) → capa de Lambda
backend/tests/    pruebas (moto simula DynamoDB y KMS; no tocan AWS)
```

## Desplegar

Requisitos: Python 3.12, Node 18+ (lo necesita CDK), AWS CLI con credenciales (`aws configure`) y `npm i -g aws-cdk`.

```bash
make setup                       # entorno local
make test                        # pruebas
cd infra && cdk bootstrap        # una sola vez por cuenta/región
make deploy                      # stage "dev" (demo, sin dinero real)
STAGE=prod make deploy           # producción
```

`cdk deploy` imprime **`ApiUrl`**. No necesitas Docker: la capa con bcrypt se arma bajando la rueda ARM64 de PyPI (si falla, CDK cae a Docker).

### Configuración (contexto de CDK: `cdk.json` o `-c clave=valor`)

| Clave | Por defecto | Notas |
|---|---|---|
| `stage` | `dev` | `prod` activa: bcrypt costo 12, límites de intentos, protección contra borrado y `RETAIN` en tabla/KMS/secreto |
| `peyMode` | `mock` | `live` = **dinero real** (pey no tiene sandbox). Exige `chargeTtlSeconds ≥ 360` |
| `peyHolderCheck` | `skip` | pey no expone el titular; con `required` ningún dueño se verifica en `live` |
| `corsOrigin` | `*` | lista separada por comas; la app móvil no lo necesita |
| `publicBaseUrl` | `https://abordo.example.mx` | base del QR de cada unidad (`/u/<código>`) |
| `chargeTtlSeconds`, `defaultFareCents`, `jwtExpiresIn` | `360`, `1200`, `7d` | |
| `ownerVerifyIntervalMinutes` | `5` | `0` apaga el barrido |
| `trust*`, `newOwner*` | ver `config.py` | umbrales de anti-suplantación |

Ejemplo de producción:
`cdk deploy -c stage=prod -c peyMode=live -c publicBaseUrl=https://abordo.mx -c corsOrigin=https://app.abordo.mx`

**Webhook de la plataforma (opcional):** guarda el `whsec_…` en el secreto `abordo/<stage>/platform`, campo `peyWebhookSecret` (varios separados por coma). Los webhooks por dueño son `POST {ApiUrl}/api/webhooks/pey/<ownerId>` con el secreto que cada dueño guarda en sus ajustes.

## Conectar la app Flutter

La app agrega `/api` por su cuenta, así que la URL va **sin** `/api` al final:

```bash
flutter run --dart-define=API_URL=https://xxxx.execute-api.us-east-1.amazonaws.com
```
o cambia `defaultValue` en `lib/core/config/app_config.dart`. En `profile_header.dart` conviene bajar `_maxBytes` a `300 * 1024` (tope de la foto de perfil en el servidor).

## Modelo de datos (DynamoDB)

Una tabla: `pk`/`sk` + `gsi1`, `gsi2`, `gsi3` (proyección ALL) + TTL en `ttl`. Los IDs son enteros con contadores atómicos (`CNT#<tabla>`).

| Entidad | pk | sk | Índices |
|---|---|---|---|
| Usuario / foto / cuenta de pasajero | `USER#<id>` | `META` / `AVATAR` / `ACCOUNT` | chofer: gsi1 `OWN#<dueño>`·`DRIVER#<id>` |
| Candado de login (único, sin mayúsculas) | `LOGIN#<login>` | `LOGIN` | |
| Ajustes y verificación del dueño | `OWNER#<id>` | `SETTINGS` | gsi3 `VERIFY#PENDING` (solo pendientes) |
| Llave de pey verificada / bloqueada | `PEYKEY#<huella>` / `BLOCKKEY#<huella>` | `CLAIM` / `B` | |
| Ruta | `ROUTE#<id>` | `META` | gsi1 por dueño; gsi3 `ROUTES` (solo activas) |
| Unidad / su código público | `UNIT#<id>` / `UCODE#<código>` | `META` / `CODE` | gsi1 por dueño |
| Turno (+ avisos de pago y cobros pendientes) | `SHIFT#<id>` | `META` · `PAY#<seq>` · `PEND#<cobro>` | gsi1 por dueño **solo si está abierto** |
| Turno abierto por chofer / por unidad | `OPENSHIFT#D#<id>` / `OPENSHIFT#U#<id>` | `LOCK` | |
| Posición GPS | `POS#<unidad>` | `POS` | gsi1 por dueño; gsi3 `LIVE` por hora; TTL 24 h |
| Cobro / su referencia de pey | `CHARGE#<uuid>` / `PEYREF#<ref>` | `META` / `REF` | gsi2 `PAX#<pasajero>` por fecha |
| Cuadre del día del dueño | `OWNERDAY#<dueño>#<AAAA-MM-DD mx>` | `<pagadoEn>#<cobro>` | |
| Pagos recientes de una unidad | `UNITPAID#<unidad>` | `<pagadoEn>#<cobro>` | TTL |
| Reportes / suspensiones | `REPORTS#<unidad>` · `REPORT#<cobro>` · `OWNERFLAGS#<dueño>` | | |
| Límite de peticiones | `RL#<cubeta>#<clave>#<ventana>` | `RL` | TTL |

### Cómo se garantiza la consistencia

- **Unicidad** (login, código de unidad, nombre de ruta, turno abierto por chofer/unidad, llave de pey verificada, un reporte por cobro): ítems "candado" escritos en la misma **transacción** que la entidad; si el candado existe, la transacción se cancela.
- **Consecutivo de pagos:** el ítem del turno guarda `paySeq`. Pagar es *una* transacción: marca el cobro, sube `paySeq` exigiendo que valga lo leído, suma los totales del turno y escribe el aviso `PAY#<seq>`. Si dos pagos coinciden, uno reintenta con el siguiente número: sin repetidos ni huecos y en orden, leídos con consistencia fuerte. Probado con 8 pagos simultáneos.
- **Ajustes del dueño:** versión (`ver`) con escritura condicional y reintento.
- **Reportes:** `lastFlagAt` en la unidad con escritura condicional; dos reportes simultáneos no suspenden dos veces.
- **Límite de intentos:** contador por ventana en DynamoDB (Lambda no comparte memoria). Si hace falta más, añade un Web ACL de WAF.

## Detalles a tener en cuenta

1. **Fotos de perfil: tope de 300 KB** (DynamoDB limita cada ítem a 400 KB). Para más, el camino correcto es S3.
2. **Las listas por dueño (unidades, choferes, rutas) salen de un índice eventualmente consistente** (normalmente < 1 s). Todo lo que decide dinero, unicidad, sesión o turnos lee con consistencia fuerte.
3. **El mapa público de rutas se cachea 30 s en `prod`** por instancia de Lambda (en `dev`, sin caché).
4. **El consecutivo de pago es por turno** (la app lo usa solo dentro de un turno).

## Verificación

**Probado:** flujo completo, anti-suplantación, rutas, choferes y asignación, cliente de pey con transporte simulado, webhooks firmados, concurrencia, límites, cifrado con KMS atado al dueño; y `cdk synth` en `dev` y `prod` (solo 4 de 7 funciones tocan KMS).
**Por validar en tu cuenta:** el primer despliegue real, la latencia real de los índices y el cliente de pey contra su API real. Haz primero un `dev` y recorre: registro de dueño → unidad → chofer → turno → pago → cuadre.

## Operación

- Logs: CloudWatch (`/aws/lambda/abordo-<stage>-*` y el log de acceso del API). Respaldo: PITR de DynamoDB activo.
- Costo: pago por uso (DynamoDB on-demand, Lambda ARM64); sin tráfico casi no cuesta. El mayor consumo será el mapa en vivo; si crece, pon CloudFront con caché corto delante de `/api/public/routes/live`.
- `cdk destroy` en `dev` borra todo; en `prod` conserva tabla, KMS y secreto a propósito.
