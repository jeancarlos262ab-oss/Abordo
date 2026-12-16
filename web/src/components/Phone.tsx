import { useEffect, useRef, useState, type SyntheticEvent } from 'react';
import Skel from './Skel';
import { useInView } from '../hooks/useInView';

type State = 'loading' | 'ready' | 'failed';

const speedUp = (e: SyntheticEvent<HTMLVideoElement>) => { e.currentTarget.playbackRate = 2; };

/**
 * Marco de teléfono con video. El video se pide hasta que el teléfono está cerca de la
 * pantalla y se pausa cuando sale de ella; mientras carga se ve un Skeleton con la
 * proporción reservada (sin saltos de layout). Sin video o si falla, la pantalla queda en negro.
 */
export default function Phone({ video, className = '' }: { video?: string; className?: string }) {
  const [box, near] = useInView<HTMLDivElement>('200px');
  const el = useRef<HTMLVideoElement>(null);
  const [mounted, setMounted] = useState(false);
  const [state, setState] = useState<State>(video ? 'loading' : 'failed');

  useEffect(() => { if (near) setMounted(true); }, [near]);

  useEffect(() => {
    const v = el.current;
    if (!v) return;
    if (near) v.play().catch(() => {});
    else v.pause();
  }, [near, mounted]);

  return (
    <div ref={box} className={`phone ${className}`} data-state={state}>
      <div className="phone-notch" />
      {video && mounted && state !== 'failed' && (
        <video
          ref={el}
          className="phone-video"
          src={video}
          muted
          loop
          playsInline
          preload="metadata"
          aria-hidden
          onLoadedMetadata={speedUp}
          onPlay={speedUp}
          onLoadedData={() => setState('ready')}
          onError={() => setState('failed')}
        />
      )}
      {state === 'loading' && <div className="phone-skeleton"><Skel borderRadius={0} /></div>}
    </div>
  );
}
