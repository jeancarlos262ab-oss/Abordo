import { HStack } from '@astryxdesign/core/HStack';
import { VStack } from '@astryxdesign/core/VStack';
import { Heading } from '@astryxdesign/core/Heading';
import { Text } from '@astryxdesign/core/Text';
import { Button } from '@astryxdesign/core/Button';
import { Download as DownloadIcon } from 'lucide-react';
import Dark from './Dark';
import BusRoad from './BusRoad';
import SkeletonImage from './SkeletonImage';
import { APK_URL } from '../lib/content';

const iconoApp = '/images/icono-app.png';

export default function Download() {
  return (
    <Dark>
      <section id="descargar" className="band band-dark" style={{ position: 'relative' }}>
        <BusRoad light ink className="road-top" />
        <div className="container">
          <HStack gap={10} justify="between" align="center" wrap="wrap">
            <HStack gap={6} align="center" wrap="wrap">
              <SkeletonImage className="app-icon" src={iconoApp} alt="" width={72} />
              <VStack gap={3} maxWidth={520}>
                <Heading level={2} color="accent">Descarga ABORDO</Heading>
                <Text type="large" color="secondary">Solo para Android. Paga tu siguiente pasaje en segundos, o registra tus unidades si eres dueño.</Text>
              </VStack>
            </HStack>
            <span className="shine"><Button label="Descargar APK" size="lg" variant="primary" href={APK_URL} icon={<DownloadIcon size={20} />} /></span>
          </HStack>
        </div>
      </section>
    </Dark>
  );
}
