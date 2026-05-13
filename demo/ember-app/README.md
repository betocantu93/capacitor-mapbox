# capacitor-mapbox Ember Demo

Ember 5 + Vite demo for the `capacitor-mapbox` plugin.

## Setup

```bash
cp .env.example .env
# Edit .env and set your Mapbox public token (pk.*)
npm install
```

## Web dev (browser, no native required)

```bash
# Terminal 1: plugin watch — rebuilds on every JS/TS save
cd ../..
npm run build:watch

# Terminal 2: Ember dev server with Vite HMR
npm run start
# Open http://localhost:4200
```

## Native dev with live reload

Every Ember/JS change instantly updates the running native app via Vite HMR. No `cap sync`, no rebuild needed for JS changes.

```bash
# Terminal 1: plugin watch
cd ../..
npm run build:watch

# Terminal 2: Ember dev server
npm run start

# Terminal 3: one-time native launch
npx cap run ios --livereload --external
# or
npx cap run android --livereload --external
```

How it works: the `--livereload --external` flags make the native WKWebView/WebView load from the local Vite dev server instead of bundled files. After the one-time launch, the app stays connected; Vite HMR pushes all JS/template updates instantly.

Only Swift/Kotlin changes require re-running Terminal 3.

## First-time native setup

```bash
npx cap add ios
npx cap add android
```

For production builds:

```bash
npm run build
npx cap sync
npx cap open ios      # Xcode
npx cap open android  # Android Studio
```
