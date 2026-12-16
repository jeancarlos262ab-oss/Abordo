import { lazy, Suspense } from 'react';
import { TopNav, TopNavItem } from '@astryxdesign/core/TopNav';
import { Button } from '@astryxdesign/core/Button';
import Dark from './Dark';
import Skel from './Skel';
import Logo from './Logo';
import { nav } from '../lib/content';
import { useMediaQuery } from '../hooks/useMediaQuery';

const MobileMenu = lazy(() => import('./MobileMenu'));

export default function Navbar() {
  // Mismo punto de corte que `.nav-desktop` / `.nav-mobile` en index.css.
  const isMobile = useMediaQuery('(max-width: 819.98px)');

  return (
    <header className="site-header">
      <Dark>
        <TopNav
          label="Principal"
          heading={<a href="#inicio" aria-label="ABORDO, inicio"><Logo dark /></a>}
          startContent={
            <div className="nav-desktop">
              {nav.map((l) => <TopNavItem key={l.href} label={l.label} href={l.href} />)}
            </div>
          }
          endContent={
            <>
              <div className="nav-desktop">
                <span className="shine"><Button label="Descargar app" variant="primary" href="#descargar" /></span>
              </div>
              <div className="nav-mobile">
                {isMobile && (
                  <Suspense fallback={<Skel width={36} height={36} borderRadius="var(--radius-element)" />}>
                    <MobileMenu />
                  </Suspense>
                )}
              </div>
            </>
          }
        />
      </Dark>
    </header>
  );
}
