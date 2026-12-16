import { Grid } from '@astryxdesign/core/Grid';
import { VStack } from '@astryxdesign/core/VStack';
import { Heading } from '@astryxdesign/core/Heading';
import { Text } from '@astryxdesign/core/Text';
import Phone from './Phone';

const items = [
  { t: 'Pasajero', d: 'Confirma y paga con CoDi', el: <Phone video="/videos/pasajero.mp4" /> },
  { t: 'Chofer', d: 'Cobros al instante, con aviso de voz', el: <Phone video="/videos/chofer.mp4" /> },
  { t: 'Dueño', d: 'Tu cuadre del día, por unidad', el: <Phone video="/videos/dueno.mp4" /> },
];

export default function AppScreens() {
  return (
    <section id="app" className="band band-rose">
      <div className="container">
        <VStack gap={4} align="center" className="head-gap-sm">
          <span className="eyebrow on-rose">La app</span>
          <Heading level={2} justify="center">Una app, tres pantallas</Heading>
          <Text type="large" justify="center" className="on-rose on-rose-soft">Cada quien ve justo lo que necesita.</Text>
        </VStack>
        <Grid columns={{ minWidth: 220, max: 3 }} gap={10}>
          {items.map((i) => (
            <div key={i.t}>
              <div className="screens-phone">{i.el}</div>
              <VStack className="cap" gap={2} align="center">
                <Heading level={3} justify="center">{i.t}</Heading>
                <Text justify="center" className="on-rose on-rose-soft">{i.d}</Text>
              </VStack>
            </div>
          ))}
        </Grid>
      </div>
    </section>
  );
}
