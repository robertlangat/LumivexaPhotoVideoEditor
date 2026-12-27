# Development status

Version 1.0.0 (1). 27 December 2026.

## Build and test report

All results come from GitHub Actions on Intel Mac runners (macOS 15). Nothing has been run on a physical device.

| Check | Result |
|---|---|
| Debug build, Xcode 16.4, simulator | Succeeds |
| Release build for devices, Xcode 26, unsigned | Succeeds. App size 21 MB |
| Unit and integration tests | 58 of 58 pass |
| Interface tests, iPhone simulator | 11 of 11 pass |
| Interface test, iPad simulator, portrait and landscape | Passes |
| Archive, signing, TestFlight | Not done: needs your Apple Developer account |

The hosted Macs have no GPU, so the interface runs far slower there than on a phone. Interface tests are allowed one retry for timeouts, and some runs use it. Speed has to be judged on a real device.

The tests do real work. They render every filter, effect, beauty tool, makeup tool, frame and template; encode, reverse, trim, cancel and re-read video files; run the upscaling model; and check exported pixels for watermarks.

## Finished

- **Camera:** front and rear, photo, burst, video, slow motion, flash, torch, focus, exposure, zoom, grid, timer, six shapes, 720p to 4K, 24 to 60 FPS, live filters, beauty and makeup, review before saving
- **Beauty:** 19 controls, automatic mode, 12 presets. **Makeup:** 12 tools, 10 presets, any colour
- **Photo editor:** crop, straighten, perspective, resize, 18 adjustments, curves, HSL, colour balance, 120 filters, 20 effects, 11 brushes, remove, heal, clone, cut-out and backgrounds, frames, overlays, layers, text, 238 stickers, undo and redo, before and after
- **On-device AI:** automatic enhance, smart crop, subject cut-out, low light, noise reduction, 4× upscaling and restoration
- **Collage:** 2 to 20 photos, more than 100 layouts, freestyle, 12 social sizes
- **Templates:** 110 in 22 categories, from JSON, with photo or video slots
- **Video editor:** multi-clip timeline, trim, split, cut, reorder, reverse, freeze, 0.25× to 4×, 15 transitions, filters, beauty, background blur, text, stickers, picture-in-picture, voice-over, imported and extracted sound, fades, 480p to 4K
- **Compressor:** photo batches and video, with target size
- **App:** onboarding, home, projects, settings, storage, light and dark, ads that can be switched off
- **Advertising the app:** Meta App Events, off until your IDs are added and the person's choice allows it. The live connection to Meta is untested

## Needs a real iPhone or iPad

The simulator has no camera, no Neural Engine and no photo library worth testing. Check these before release:

- [ ] Every camera control, on both cameras, held upright and sideways. Check that saved photos and videos are the right way up, especially front-camera video recorded sideways
- [ ] Beauty and makeup on real faces: several people, a range of skin tones, glasses, beards, side views, movement. The tests use a drawn face with known positions, so tuning on real faces is still to do
- [ ] Frame rate and heat with beauty on at 4K and 60 FPS
- [ ] Camera start-up with beauty on. On the test Macs the first photo sometimes took over two minutes and the test needed its retry; in one earlier run both tries failed. The delay is probably Apple's face model loading without a GPU, but that is not confirmed. Check that the first beauty photo after installing is quick
- [ ] Meta events arriving in Events Manager, and a clean launch once your Meta IDs are in place (`META_ADS.md`)
- [ ] Video editor responsiveness. In two test runs it stopped responding for up to 30 seconds on the first try, then passed. The likely cause is software-only video rendering on the test Macs, but that is not confirmed
- [ ] Subject cut-out. Apple's foreground model doesn't run in the simulator
- [ ] Upscaling time and memory on your oldest supported iPhone
- [ ] Voice-over, headphones, incoming calls during recording
- [ ] Saving to Photos, limited photo access and denied permissions
- [ ] Long 4K exports and exporting while switching apps
- [ ] Test ads, the consent form and the tracking prompt
- [ ] VoiceOver and large text

## Known limits

- **Object removal** rebuilds the area from the rest of the picture. It suits textures and simple backgrounds. It does not invent new content the way a large generative model does.
- **Upscaling** accepts up to 2048 px (1536 px for 4×); larger photos are reduced first.
- **Reversed clips and picture-in-picture videos** are silent.
- **Video is standard dynamic range.** HDR clips are converted.
- **Collage photos** can be filtered, zoomed, flipped, shaped and bordered in place. The full photo editor is not nested inside the collage.
- **Templates with video** export up to 60 seconds, with sound from the first clip that has any.
- **Clip volume** goes up to 100%, not above.
- **Language:** English only. The text catalogue is ready to translate.
- **Fonts** are the ones built into iOS.

## Before release, from you

- [ ] Apple Developer Team and bundle identifier
- [ ] Real AdMob IDs (test IDs are in place)
- [ ] Meta App ID and client token, to advertise on Facebook and Instagram (see `META_ADS.md`). Event delivery can't be tested until these exist
- [ ] A support email you own: `support@lumivexa.com` is a placeholder
- [ ] App Store ID, once the app record exists, so "Rate Lumivexa" can open the store
- [ ] Legal review of the privacy policy and terms
