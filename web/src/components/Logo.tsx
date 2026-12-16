const logoRose = '/images/logo-rose.png';
const logoInk = '/images/logo-ink.png';

/** Logotipo (solo texto): rosa sobre fondos oscuros, tinta sobre claros. */
export default function Logo({ dark = false }: { dark?: boolean }) {
  return (
    <span className="logo">
      <img src={dark ? logoRose : logoInk} alt="ABORDO" width={900} height={179} />
    </span>
  );
}
