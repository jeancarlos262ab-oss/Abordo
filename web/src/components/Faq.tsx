import { Grid } from '@astryxdesign/core/Grid';
import { VStack } from '@astryxdesign/core/VStack';
import { Heading } from '@astryxdesign/core/Heading';
import { Text } from '@astryxdesign/core/Text';
import { Collapsible, CollapsibleGroup } from '@astryxdesign/core/Collapsible';
import { faqs } from '../lib/content';

export default function Faq() {
  return (
    <section id="faq" className="band">
      <div className="container">
        <Grid columns={{ minWidth: 300, max: 2 }} gap={10} align="start">
          <VStack className="faq-head" gap={4}>
            <span className="eyebrow">Dudas</span>
            <Heading level={2}>Preguntas frecuentes</Heading>
          </VStack>
          <CollapsibleGroup type="single" defaultValue="faq-0" hasDividers density="spacious">
            {faqs.map((f, i) => (
              <Collapsible key={f.q} value={`faq-${i}`} trigger={<Text weight="bold">{f.q}</Text>}>
                <Text color="secondary">{f.a}</Text>
              </Collapsible>
            ))}
          </CollapsibleGroup>
        </Grid>
      </div>
    </section>
  );
}
