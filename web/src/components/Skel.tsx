import Skeleton, { type SkeletonProps } from 'react-loading-skeleton';

/**
 * react-loading-skeleton con los colores del tema Astryx: se derivan de
 * `--color-text-primary`, así cambian solos entre modo claro y oscuro.
 * Sin `width`/`height` rellena a su contenedor.
 */
export default function Skel({ borderRadius = 'var(--radius-container)', ...props }: SkeletonProps) {
  return <Skeleton borderRadius={borderRadius} containerClassName="skel" height="100%" {...props} />;
}
