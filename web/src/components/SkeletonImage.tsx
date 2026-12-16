import { useEffect, useRef, useState } from 'react';
import Skel from './Skel';

/**
 * Imagen diferida con Skeleton: reserva el espacio (`width` × `ratio`) y muestra el
 * placeholder hasta que la imagen carga; luego aparece con un fundido.
 * `ratio` = alto / ancho (1 = cuadrada).
 */
export default function SkeletonImage({ src, alt, width, ratio = 1, radius, className = '' }: {
  src: string; alt: string; width: number; ratio?: number; radius?: number | string; className?: string;
}) {
  const img = useRef<HTMLImageElement>(null);
  const [loaded, setLoaded] = useState(false);

  // Imagen ya en caché: el evento load pudo dispararse antes de hidratar.
  useEffect(() => { if (img.current?.complete && img.current.naturalWidth > 0) setLoaded(true); }, []);

  return (
    <span className={`skel-img ${className}`} data-loaded={loaded || undefined} style={{ width, aspectRatio: loaded ? undefined : `1 / ${ratio}` }}>
      {!loaded && <span className="skel-img-ph"><Skel borderRadius={radius} /></span>}
      <img ref={img} src={src} alt={alt} width={width} height={Math.round(width * ratio)} loading="lazy" decoding="async" onLoad={() => setLoaded(true)} onError={() => setLoaded(true)} />
    </span>
  );
}
