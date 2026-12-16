import { DropdownMenu } from '@astryxdesign/core/DropdownMenu';
import { IconButton } from '@astryxdesign/core/IconButton';
import { Menu, Download } from 'lucide-react';
import { nav } from '../lib/content';

/** Menú móvil: se carga aparte (solo en pantallas angostas). */
export default function MobileMenu() {
  return (
    <DropdownMenu
      placement="below"
      alignment="end"
      renderTrigger={(props) => <IconButton {...props} label="Abrir menú" icon={<Menu size={20} />} variant="ghost" />}
      items={[
        ...nav.map((l) => ({ label: l.label, href: l.href })),
        { label: 'Descargar app', href: '#descargar', icon: <Download size={16} /> },
      ]}
    />
  );
}
