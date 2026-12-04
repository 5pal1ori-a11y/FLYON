import { useColorScheme } from 'react-native';

const light = {
  bg: '#F4F6F9', surface: '#FFFFFF', surfaceAlt: '#EDF0F5', border: '#E2E6EC',
  text: '#0B1220', textSub: '#566072', textMuted: '#8A93A3',
  navy: '#0B1F3A', primary: '#0B1F3A', onPrimary: '#FFFFFF',
  good: '#0E9F4F', goodSoft: '#E4F6EB', warn: '#E67700', warnSoft: '#FFF1DE',
  bad: '#E03131', badSoft: '#FDE8E8', info: '#1C6FD6', infoSoft: '#E5F0FD',
  muted: '#8A93A3', mutedSoft: '#EDF0F5', overlay: 'rgba(8,15,28,0.45)',
};
const dark: typeof light = {
  bg: '#080D16', surface: '#111927', surfaceAlt: '#1A2434', border: '#243044',
  text: '#F2F5F9', textSub: '#A7B1C1', textMuted: '#76829A',
  navy: '#0B1F3A', primary: '#F2F5F9', onPrimary: '#0B1F3A',
  good: '#3DD17F', goodSoft: '#0F2E1F', warn: '#FFA94D', warnSoft: '#3A2710',
  bad: '#FF6B6B', badSoft: '#3A1517', info: '#5BA4F5', infoSoft: '#11263F',
  muted: '#76829A', mutedSoft: '#1A2434', overlay: 'rgba(0,0,0,0.6)',
};

export type Theme = typeof light;
export type Tone = 'good' | 'warn' | 'bad' | 'info' | 'muted';

export function useTheme(): Theme {
  return useColorScheme() === 'dark' ? dark : light;
}

export const space = { xs: 4, sm: 8, md: 12, lg: 16, xl: 20, xxl: 28 } as const;
export const radius = { sm: 8, md: 12, lg: 16, xl: 22, pill: 999 } as const;
export const MAX_WIDTH = 720;

export const type = {
  display: { fontSize: 34, lineHeight: 40, fontWeight: '800', letterSpacing: -0.8 },
  title: { fontSize: 24, lineHeight: 31, fontWeight: '800', letterSpacing: -0.5 },
  heading: { fontSize: 18, lineHeight: 25, fontWeight: '700', letterSpacing: -0.3 },
  body: { fontSize: 15, lineHeight: 22, fontWeight: '400' },
  bodyBold: { fontSize: 15, lineHeight: 22, fontWeight: '600' },
  label: { fontSize: 13, lineHeight: 18, fontWeight: '600' },
  caption: { fontSize: 12, lineHeight: 16, fontWeight: '500' },
} as const;
