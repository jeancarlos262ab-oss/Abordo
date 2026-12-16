import { Theme } from '@astryxdesign/core/theme';
import { abordoTheme } from './themes/abordo/abordo';
import Navbar from './components/Navbar';
import Hero from './components/Hero';
import HowItWorks from './components/HowItWorks';
import AppScreens from './components/AppScreens';
import Roles from './components/Roles';
import Faq from './components/Faq';
import Download from './components/Download';
import Footer from './components/Footer';

/** Página clara; hero, barra superior, descarga y pie van en modo oscuro del mismo tema. */
export default function App() {
  return (
    <Theme theme={abordoTheme} mode="light">
      <Navbar />
      <main>
        <Hero />
        <HowItWorks />
        <AppScreens />
        <Roles />
        <Faq />
        <Download />
      </main>
      <Footer />
    </Theme>
  );
}
