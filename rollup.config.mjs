import { nodeResolve } from '@rollup/plugin-node-resolve';

export default [
  {
    input: 'dist/esm/index.js',
    output: [
      {
        file: 'dist/plugin.js',
        format: 'iife',
        name: 'capacitorMapbox',
        globals: {
          '@capacitor/core': 'capacitorExports',
          'mapbox-gl': 'mapboxgl',
        },
        sourcemap: true,
        inlineDynamicImports: true,
      },
      {
        file: 'dist/plugin.cjs.js',
        format: 'cjs',
        sourcemap: true,
        inlineDynamicImports: true,
      },
    ],
    // Both @capacitor/core and mapbox-gl are provided by the host app
    external: ['@capacitor/core', 'mapbox-gl'],
    plugins: [nodeResolve()],
  },
];
