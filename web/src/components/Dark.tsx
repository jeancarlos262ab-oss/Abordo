import type { ReactNode } from 'react';
import { Theme } from '@astryxdesign/core/theme';
import { abordoTheme } from '../themes/abordo/abordo';

/** Región en modo oscuro del tema ABORDO (tinta + rosa). */
export default function Dark({ children }: { children: ReactNode }) {
  return <Theme theme={abordoTheme} mode="dark">{children}</Theme>;
}
