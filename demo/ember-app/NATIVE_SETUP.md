# Native Setup

Before building native targets you need two Mapbox tokens:

| Token | Where to get it | What it's for |
|---|---|---|
| **Public token** (`pk.*`) | mapbox.com → Tokens | Used at runtime to load map tiles |
| **Secret token** (`sk.*`) | mapbox.com → Tokens → Create a secret token with `DOWNLOADS:READ` scope | Used at build time to download the iOS/Android SDKs |

---

## iOS

Add the secret token to `~/.netrc` (CocoaPods uses this to authenticate with the Mapbox pod repo):

```
machine api.mapbox.com
  login mapbox
  password sk.YOUR_SECRET_TOKEN
```

Then `npx cap sync ios` or open in Xcode — CocoaPods will download MapboxMaps automatically.

---

## Android

Add the secret token to `~/.gradle/gradle.properties`:

```
MAPBOX_DOWNLOADS_TOKEN=sk.YOUR_SECRET_TOKEN
```

Then `npx cap sync android` or open in Android Studio — Gradle will pull `com.mapbox.maps:android` automatically.

---

## Runtime token

Set your public token in `demo/ember-app/.env`:

```
VITE_MAPBOX_TOKEN=pk.YOUR_PUBLIC_TOKEN
```
