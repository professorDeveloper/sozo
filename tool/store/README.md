# Two editions

| | Full | Store |
| --- | --- | --- |
| For | the website, GitHub, Telegram | the App Store, TestFlight, Google Play |
| Plays | every source | the Internet Archive, the person's own Jellyfin server |
| Start it | `tool/release.sh full` | `tool/release.sh store` |
| Built by | GitHub (`.github/workflows/release.yml`) | this computer, into `build/store/` |
| App id | `com.soplay.sozo` | one of its own, so both can be installed |

`tool/release.sh` without words asks for everything. Neither command sends
anything to Apple or Google, and a full release stays a draft until somebody
publishes it.

## One switch

`--dart-define=SOZO_STORE=true`, set when the app is compiled:

- **Dart** reads it in `lib/core/edition/edition.dart`.
- **Android** reads the same value in `android/app/build.gradle.kts` and compiles
  `android/app/src/store` in place of `android/app/src/full`. Extensions, torrents,
  DRM channels, the app installer and their libraries are in `full` only.
- **iOS** gets it from `tool/build_store_ios.sh`.

There is no setting, link, date, region, account or server answer that changes the
edition of an installed app, and there must never be one. Stores remove apps, and
accounts, for hidden features, and the code of this project is public.

## What is left out

Amplitude, ML Kit and the QR scanner (it holds ML Kit too) are swapped for empty
packages (`tool/store/stubs`) in the build copy. This edition never calls them, and
without them the answers given to both stores about collected data stay short. The
Android app does not need the camera permission then: a profile picture is taken by
the phone's own camera app.

## What is checked

`tool/check_store_android.py` opens the finished file and refuses it if any of the
full edition is inside. The build script runs it, and so does every pull request.

`tool/release.sh store ios --no-sign` builds the iPhone app in release mode without a
signature. It shows that the code builds for a real iPhone, and asks the Apple account
for nothing. Without that word the build is signed: Xcode then uses the account of the
team and may make the App Store profile in it.

## The first time

Copy `tool/store/store.env.example` to `tool/store/store.env` and fill it in. Git
ignores it.
