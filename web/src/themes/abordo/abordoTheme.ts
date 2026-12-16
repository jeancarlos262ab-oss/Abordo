import {defineTheme} from '@astryxdesign/core/theme';

/**
 * Paleta ABORDO (se conserva tal cual del diseño anterior):
 *   ink      #161314  negro cálido (fondo del hero y texto)
 *   graphite #2A2527  superficie elevada sobre tinta
 *   rose     #F7B5CD  rosa de marca
 *   paper    #F5F3F3  gris papel (secciones claras)
 * Los cuatro valores de abajo marcados "inferido" no venían en el zip
 * (faltaba tailwind.config); ajústalos aquí si tu valor original era otro.
 */
export const palette = {
  ink: '#161314',
  graphite: '#2A2527',
  rose: '#F7B5CD',
  roseLight: '#FBD3E1', // inferido
  roseDeep: '#C2417A', // inferido (texto/acentos rosa sobre fondo claro, AA)
  paper: '#F5F3F3',
  grey: '#6B6466', // inferido
  silver: '#D9D4D6', // inferido
} as const;

const {ink, graphite, rose, roseLight, roseDeep, paper, grey, silver} = palette;

export const abordoTheme = defineTheme({
  name: 'abordo',

  typography: {
    scale: {base: 15, ratio: 1.25},
    heading: {family: 'Nunito', fallbacks: "ui-rounded, 'Arial Rounded MT Bold', system-ui, sans-serif", weight: '900'},
    body: {family: 'DM Sans', fallbacks: "system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif"},
  },

  radius: {base: 8, multiplier: 1.5},

  // [claro, oscuro]. El modo oscuro es el del hero y la banda de descarga.
  tokens: {
    '--color-accent': [ink, rose],
    '--color-on-accent': [rose, ink],
    '--color-text-accent': [roseDeep, rose],
    '--color-icon-accent': [roseDeep, rose],
    '--color-accent-muted': [roseLight, graphite],

    '--color-background-body': ['#FFFFFF', ink],
    '--color-background-surface': ['#FFFFFF', ink],
    '--color-background-card': ['#FFFFFF', graphite],
    '--color-background-muted': [paper, graphite],

    '--color-text-primary': [ink, '#FFFFFF'],
    '--color-text-secondary': [grey, '#BDB6B8'],

    '--color-border': ['rgba(22, 19, 20, 0.10)', 'rgba(255, 255, 255, 0.12)'],
    '--color-border-emphasized': [silver, 'rgba(255, 255, 255, 0.28)'],
    '--color-border-control': [grey, '#8F8789'],
  },
});

export default abordoTheme;
