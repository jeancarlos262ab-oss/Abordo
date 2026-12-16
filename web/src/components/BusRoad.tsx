import { useInView } from '../hooks/useInView';

const busPerfil = '/images/bus-perfil.png';

/** Carretera con el bus cruzando: ~5 s en pasar y ~5 s de espera. `light` = viento oscuro para fondos claros. */
export default function BusRoad({ light = false, ink = false, className = '' }: { light?: boolean; ink?: boolean; className?: string }) {
  const [ref, inView] = useInView<HTMLDivElement>();
  return (
    <div ref={ref} data-paused={!inView || undefined} aria-hidden className={`road ${light ? 'road-light' : ''} ${ink ? 'road-ink' : ''} ${className}`}>
      <div className="road-line" />
      <div className="bus-pass">
        <span className="wind wind-1" /><span className="wind wind-2" /><span className="wind wind-3" /><span className="wind wind-4" />
        <img className="bus-body" src={busPerfil} alt="" width={1100} height={416} loading="lazy" />
      </div>
    </div>
  );
}
