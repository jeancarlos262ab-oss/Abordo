# ABORDO · Landing

React 19 + TypeScript + Vite + [Astryx](https://www.npmjs.com/package/@astryxdesign/core) (sistema de diseño, tema `abordo`) + Framer Motion. Hosting en AWS: S3 privado + CloudFront (HTTPS, HTTP/3, headers de seguridad), definido con AWS CDK en `infra/`.

## Desarrollo
```bash
npm install
npm run dev
```
Copia `.env.example` a `.env` si quieres cambiar el correo de contacto (`VITE_CONTACT_EMAIL`, se muestra en el pie de página).

## Archivos estáticos (`public/`)
Todo lo que está en `public/` se publica en la raíz del sitio. Debe contener:

- `favicon.ico`, `favicon-48.png`, `favicon-32.png`
- `icons/icon-192.png`
- `manifest.webmanifest`
- `ABORDO.apk` (el botón "Descargar APK" apunta a `/ABORDO.apk`)

Si falta alguno, el sitio se publica igual pero ese enlace dará 404.

## Desplegar en AWS
Requisitos: credenciales de AWS configuradas (`aws configure`) y Node 20+.

```bash
npm install
npm --prefix infra install
npx --prefix infra cdk bootstrap      # solo la primera vez por cuenta/región
npm run deploy                        # build + deploy; imprime la URL (SiteUrl)
```

Dominio propio (zona en Route 53):
```bash
npm run build
cd infra
npx cdk deploy -c domain=abordo.app -c hostedZoneId=ZXXXXXXXX -c zoneName=abordo.app
```
Crea el certificado ACM en us-east-1, los registros A/AAAA y la distribución.

### Caché
| Archivos | `Cache-Control` | Por qué |
| --- | --- | --- |
| `assets/*` (JS, CSS, imágenes con hash de Vite) | `public,max-age=31536000,immutable` | El nombre cambia en cada build |
| `index.html`, favicons, manifest, iconos, APK | `public,max-age=0,must-revalidate` | No llevan hash; el navegador siempre revalida |

Cada deploy invalida CloudFront (`/*`), así que los cambios se ven al momento.

### Rutas inexistentes
La landing no usa router (navega con `#anclas`). Una ruta inexistente responde la página con estado **404**. Si agregas React Router, cambia `responseHttpStatus` a `200` en `infra/lib/landing-stack.ts`.

## Pendientes antes de publicar
- Verificar que `public/` tenga los archivos de la lista de arriba, incluido el APK.
- Revisar cifras (`stats`) y textos en `src/lib/content.ts`.
- Las variables `VITE_` quedan visibles en el JavaScript del sitio: no pongas secretos.
