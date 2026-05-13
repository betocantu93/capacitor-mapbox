import type { CapacitorConfig } from '@capacitor/cli';

const host = process.env.CAPACITOR_HOST;
const port = process.env.CAPACITOR_PORT ?? '4200';

const config: CapacitorConfig = {
  appId: 'io.capacitor.mapbox.demo',
  appName: 'Mapbox Demo',
  webDir: 'dist',

  ...(host ? {
    server: {
      url: `http://${host}:${port}`,
      cleartext: true,
    },
  } : {}),
};

export default config;
