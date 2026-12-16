import { Grid } from '@astryxdesign/core/Grid';
import { VStack } from '@astryxdesign/core/VStack';
import { HStack } from '@astryxdesign/core/HStack';
import { Heading } from '@astryxdesign/core/Heading';
import { Text } from '@astryxdesign/core/Text';
import { Button } from '@astryxdesign/core/Button';
import { Card } from '@astryxdesign/core/Card';
import { ArrowRight, Download } from 'lucide-react';
import Dark from './Dark';
import BusRoad from './BusRoad';
import Phone from './Phone';
import { APK_URL, stats } from '../lib/content';

export default function Hero() {
  return (
    <Dark>
      <section id="inicio" className="band band-dark hero">
        <span className="hero-word" aria-hidden>ABORDO</span>
        <div className="container">
          <Grid columns={{ minWidth: 340, max: 2 }} gap={10} align="center">
            <VStack gap={6} align="start">
              <Heading level={1} type="display-1">
                Paga tu pasaje, <span className="hl">sin efectivo</span>
              </Heading>
              <Text className="hero-lead" type="large" color="secondary">
                Escanea el QR de la unidad, autoriza en tu banco con CoDi y sube. El chofer ve el cobro al instante y el dueño lleva su cuadre del día en tiempo real.
              </Text>
              <HStack className="hero-actions" gap={4} wrap="wrap">
                <span className="shine"><Button label="Descargar APK" size="lg" variant="primary" href={APK_URL} icon={<Download size={18} />} /></span>
                <Button label="Cómo funciona" size="lg" variant="secondary" href="#como-funciona" endContent={<ArrowRight size={16} />} />
              </HStack>
            </VStack>
            <div className="hero-media">
              <div className="hero-phone"><Phone video="/videos/pasajero.mp4" /></div>
            </div>
          </Grid>

          <div className="stat-row">
            <Grid columns={{ minWidth: 200, max: 4 }} gap={5}>
              {stats.map((s) => (
                <Card key={s.label} variant="muted" padding={6}>
                  <VStack gap={2}>
                    <Heading level={2} color="accent">{s.value}</Heading>
                    <Text type="supporting" color="secondary">{s.label}</Text>
                  </VStack>
                </Card>
              ))}
            </Grid>
          </div>
        </div>
        <BusRoad className="hero-road" />
      </section>
    </Dark>
  );
}
