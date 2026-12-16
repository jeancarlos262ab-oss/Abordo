import { Grid } from '@astryxdesign/core/Grid';
import { VStack } from '@astryxdesign/core/VStack';
import { Card } from '@astryxdesign/core/Card';
import { Heading } from '@astryxdesign/core/Heading';
import { Text } from '@astryxdesign/core/Text';
import { steps } from '../lib/content';

export default function HowItWorks() {
  return (
    <section id="como-funciona" className="band">
      <div className="container">
        <VStack className="section-head" gap={4}>
          <span className="eyebrow">Cómo funciona</span>
          <Heading level={2}>Paga tu pasaje en 3 pasos</Heading>
          <Text type="large" color="secondary">Sin monedas ni cambio: solo tu banco y el código de la unidad.</Text>
        </VStack>
        <Grid className="steps" columns={{ minWidth: 260, max: 3 }} columnGap={0} rowGap={10}>
          {steps.map((s) => (
            <div key={s.n} className="step">
              <div className="step-stop">
                <span className="step-n" aria-hidden>{s.n}</span>
              </div>
              <Card variant="muted" padding={8}>
                <VStack gap={4} align="start">
                  <Heading level={3}>{s.title}</Heading>
                  <Text color="secondary">{s.text}</Text>
                </VStack>
              </Card>
            </div>
          ))}
        </Grid>
      </div>
    </section>
  );
}
