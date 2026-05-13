import { registerPlugin } from '@capacitor/core';
import type { MapboxPlugin } from './definitions';

export const Mapbox = registerPlugin<MapboxPlugin>('Mapbox', {
  web: () => import('./web').then((m) => new m.MapboxWeb()),
});
