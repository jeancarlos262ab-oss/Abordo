import { Grid } from '@astryxdesign/core/Grid';
import { VStack } from '@astryxdesign/core/VStack';
import { HStack } from '@astryxdesign/core/HStack';
import { Card } from '@astryxdesign/core/Card';
import { Heading } from '@astryxdesign/core/Heading';
import { Text } from '@astryxdesign/core/Text';
import { Divider } from '@astryxdesign/core/Divider';
import { Check } from 'lucide-react';
import SkeletonImage from './SkeletonImage';
import { roles } from '../lib/content';

const mascotas: Record<string, string> = {
  pasajero: '/images/mascota.png',
  chofer: '/images/mascota-chofer.png',
  dueno: '/images/mascota-dueno.png',
};

export default function Roles() {
  return (
    <section id="roles" className="band band-muted">
      <div className="container">
        <VStack className="section-head" gap={4}>
          <span className="eyebrow">Para ti</span>
          <Heading level={2}>Hecho para cada persona a bordo</Heading>
        </VStack>
        <Grid columns={{ minWidth: 280, max: 3 }} gap={6} align="stretch">
          {roles.map((r) => (
            <Card key={r.id} padding={8}>
              <VStack gap={6} align="center">
                <SkeletonImage src={mascotas[r.id]} alt={`Mascota ${r.title}`} width={140} />
                <VStack gap={2} align="center">
                  <Heading level={3}>{r.title}</Heading>
                  <Text color="secondary" justify="center">{r.tagline}</Text>
                </VStack>
                <Divider />
                <VStack gap={4} align="start">
                  {r.points.map((p) => (
                    <HStack key={p} gap={3} vAlign="start">
                      <Check size={16} strokeWidth={3} style={{ flexShrink: 0, marginTop: 2 }} aria-hidden />
                      <Text weight="medium">{p}</Text>
                    </HStack>
                  ))}
                </VStack>
              </VStack>
            </Card>
          ))}
        </Grid>
      </div>
    </section>
  );
}
