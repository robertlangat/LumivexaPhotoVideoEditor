# Lumivexa Photo & Video Editor

*Capture. Enhance. Shine.*

A native iOS camera, beauty camera, photo editor, video editor and collage maker. Every tool is free: no purchases, no subscriptions, no watermarks, no export limits, no account. Editing works offline.

Swift, SwiftUI, MVVM. iPhone and iPad, iOS 17 or later.

Screenshots from the latest build are on the [`screenshots`](../../tree/screenshots) branch. What is finished, tested and still open is in [DEVELOPMENT_STATUS.md](DEVELOPMENT_STATUS.md).

## Quick start

You need a Mac with Xcode 16 or later. Xcode 26 or later is needed to upload to the App Store.

```
git clone https://github.com/robertlangat/LumivexaPhotoVideoEditor.git
cd LumivexaPhotoVideoEditor
open Lumivexa.xcodeproj
```

- **Dependencies:** Xcode downloads the Google Mobile Ads and Facebook packages by itself on first open. If it doesn't, choose File > Packages > Resolve Package Versions.
- **Metal toolchain:** Xcode 26 may offer to download it on the first build. Accept, or run `xcodebuild -downloadComponent MetalToolchain`.

## Configure

Everything is in [`Config/App.xcconfig`](Config/App.xcconfig).

| Setting | Key |
|---|---|
| Apple Developer Team | `DEVELOPMENT_TEAM` (or pick it under Signing & Capabilities) |
| Bundle identifier | `PRODUCT_BUNDLE_IDENTIFIER` |
| Version and build | `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION` |
| AdMob IDs | `ADMOB_APP_ID`, `ADMOB_BANNER_ID`, `ADMOB_INTERSTITIAL_ID` |
| Meta App Events | `META_APP_ID`, `META_CLIENT_TOKEN`, `META_EVENTS_ENABLED`. See [META_ADS.md](META_ADS.md) |
| Ads on or off | `ADS_ENABLED = YES` or `NO` |

The AdMob IDs in the repository are Google's public **test** IDs. Replace all three before release, and never tap your own live ads.

How often full-screen ads may appear is set in `Lumivexa/Advertisements/AdConfiguration.swift`: at most one per three exports, at least three minutes apart, never in the first minute.

Your support address and App Store ID go in `Lumivexa/Configuration/AppInfo.swift`.

## Run on an iPhone

1. Connect the iPhone and turn on Developer Mode (Settings > Privacy & Security).
2. Set your team as above.
3. Choose the iPhone in Xcode's toolbar and press Run.
4. The first time, trust your certificate in Settings > General > VPN & Device Management.

The simulator has no camera. Lumivexa shows a sample picture there so the rest of the camera screen still works.

## Test

Press Command-U in Xcode, or:

```
xcodebuild test -project Lumivexa.xcodeproj -scheme Lumivexa \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

GitHub Actions runs the same tests on every push.

## Archive and upload

1. Choose **Any iOS Device** and then Product > Archive.
2. In the Organizer choose Distribute App > App Store Connect > Upload.

[APP_STORE_SUBMISSION.md](APP_STORE_SUBMISSION.md) has the listing text, privacy answers and a checklist. [SETUP.md](SETUP.md) covers the code layout and how to add filters, stickers and templates.
