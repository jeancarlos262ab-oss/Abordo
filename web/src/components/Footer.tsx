import { HStack } from '@astryxdesign/core/HStack';
import { Text } from '@astryxdesign/core/Text';
import { Link } from '@astryxdesign/core/Link';
import { Divider } from '@astryxdesign/core/Divider';
import Dark from './Dark';
import Logo from './Logo';
import { footerLinks } from '../lib/content';

export default function Footer() {
  return (
    <Dark>
      <footer className="band band-dark" style={{ paddingBlock: 40 }}>
        <div className="container">
          <Divider />
          <HStack gap={6} justify="between" align="center" wrap="wrap" paddingBlockStart={8}>
            <Logo dark />
            <HStack as="nav" gap={6} wrap="wrap" align="center">
              {footerLinks.map(([l, h]) => <Link key={l} href={h}>{l}</Link>)}
            </HStack>
            <Text type="supporting" color="secondary">© {new Date().getFullYear()} ABORDO</Text>
          </HStack>
        </div>
      </footer>
    </Dark>
  );
}
