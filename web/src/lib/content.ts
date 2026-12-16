/** Archivo del APK: colócalo en public/ con este nombre. */
export const APK_URL = '/ABORDO.apk';

export const SUBSCRIBE_URL: string | undefined = import.meta.env.VITE_SUBSCRIBE_URL;
export const APP_STORE_URL = import.meta.env.VITE_APP_STORE_URL ?? '#descargar';
export const PLAY_STORE_URL = import.meta.env.VITE_PLAY_STORE_URL ?? '#descargar';

export const nav = [
  { label: 'Inicio', href: '#inicio' },
  { label: 'Cómo funciona', href: '#como-funciona' },
  { label: 'La app', href: '#app' },
  { label: 'Para ti', href: '#roles' },
  { label: 'Preguntas', href: '#faq' },
];

export const stats = [
  { value: '0 %', label: 'comisión para el pasajero' },
  { value: '3 pasos', label: 'para pagar tu pasaje' },
  { value: '< 10 s', label: 'para ver el cobro reflejado' },
  { value: '3 roles', label: 'pasajero, chofer y dueño' },
];

export const steps = [
  { n: '01', title: 'Busca el código de la unidad', text: 'Escanea el QR pegado junto a la puerta o cerca del chofer, o escribe el número que aparece debajo del código.' },
  { n: '02', title: 'Confirma tu pasaje', text: 'Ves la unidad, la ruta, quién cobra y el pasaje a pagar antes de autorizar nada.' },
  { n: '03', title: 'Paga con CoDi y sube', text: 'Abres tu banco (o escaneas el código de cobro) y autorizas. El chofer ve el cobro al instante y tú ya puedes subir.' },
];

export const roles = [
  {
    id: 'pasajero',
    title: 'Pasajero',
    tagline: 'Una cuenta gratis, cero efectivo.',
    points: ['Crea tu cuenta y paga escaneando el QR de la unidad', 'Vincula tu banco para pagar más rápido y guardar tu historial', 'Sigue tu unidad en el mapa después de pagar'],
    story: { where: 'Ruta urbana', text: 'Voy tarde, no traigo monedas. Escaneo, autorizo en mi banco y subo antes de que arranque.' },
  },
  {
    id: 'chofer',
    title: 'Chofer',
    tagline: 'Empieza tu turno en un toque.',
    points: ['Entra con el usuario y el PIN que te da tu dueño', 'Empieza con la unidad que te asignaron o elige la tuya', 'Cada pago aparece al instante, con aviso de voz si lo quieres'],
    story: { where: 'Turno de la mañana', text: 'Ya no cuento cambio mientras manejo. Escucho el aviso de voz y sé que el pago entró.' },
  },
  {
    id: 'dueno',
    title: 'Dueño',
    tagline: 'Tu cuadre, sin esperar al final del día.',
    points: ['Registra tus unidades y choferes, y traza tus rutas en el mapa', 'Ve lo cobrado hoy por chofer y por unidad, y cada cobro uno por uno', 'Sigue cada unidad en vivo y entérate si se sale de su ruta', 'Imprime el QR de cada unidad en PDF'],
    story: { where: 'Flotilla de 3 unidades', text: 'Al cierre ya sé cuánto cobró cada unidad y quién la manejó, sin cuentas en papel.' },
  },
];

export const faqs = [
  { q: '¿Necesito cuenta para pagar mi pasaje?', a: 'Sí, una cuenta gratuita: te registras con tu nombre, usuario y contraseña. Después escaneas el QR de la unidad (o escribes su número), confirmas y pagas. Vincular el celular de tu banco es opcional: así pagas más rápido y se guarda tu historial.' },
  { q: '¿Qué es CoDi y cómo se paga?', a: 'CoDi es el sistema de cobros por código QR del Banco de México. ABORDO genera el cobro y tú lo autorizas desde la app de tu propio banco: se abre con un toque o escaneas el código.' },
  { q: '¿Cobran comisión?', a: 'No para el pasajero: pagas exactamente el pasaje de la ruta. El dinero llega a la cuenta CLABE del dueño de la unidad.' },
  { q: '¿Qué pasa si se me olvida mi PIN de chofer?', a: 'Pídele a tu dueño que te cambie el PIN desde la pestaña Choferes. Así el acceso siempre está bajo control del dueño.' },
  { q: '¿Cómo registro mis unidades siendo dueño?', a: 'Creas tu cuenta, capturas el nombre de tu negocio y tu cuenta CLABE, conectas tus llaves de pey (se verifican solas desde Ajustes), trazas tus rutas en el mapa, das de alta tus unidades con su ruta y tarifa, e imprimes el QR de cada una.' },
  { q: '¿Puedo pagar si la unidad no va en servicio?', a: 'No. Solo se cobra a unidades con chofer en turno; la app te avisa antes de que pagues en vano.' },
  { q: '¿Funciona en cualquier ciudad?', a: 'Funciona donde la unidad esté registrada en ABORDO y el pasajero tenga un banco compatible con CoDi. Las rutas se trazan sobre el mapa.' },
];

/** Escenarios cortos por rol (ilustrativos, no testimonios): salen de `roles`. */
export const useCases = roles.map((r) => ({ who: r.title, ...r.story }));

export const footerLinks = [['Cómo funciona', '#como-funciona'], ['Para ti', '#roles'], ['Preguntas', '#faq'], ['Descargar', '#descargar']] as const;
