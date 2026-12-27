# App Store submission

Nothing has been submitted. Do these steps when you are ready.

## Before you archive

- [ ] Set your team and bundle identifier in `Config/App.xcconfig`
- [ ] Replace the three AdMob test IDs, or set `ADS_ENABLED = NO`
- [ ] Add your Meta App ID and client token if you will advertise on Facebook or Instagram (`META_ADS.md`)
- [ ] Set up a consent message in AdMob under Privacy & messaging (needed for Europe and the UK)
- [ ] Copy Google's current SKAdNetwork list into `Config/Info.plist` (only Google's own ID is there now)
- [ ] Put your support address in `Lumivexa/Configuration/AppInfo.swift`
- [ ] Have the privacy policy and terms reviewed, publish them on a web page, and note the addresses
- [ ] Do the real-device checks in `DEVELOPMENT_STATUS.md`
- [ ] Archive with Xcode 26 or later. Apple has required the iOS 26 SDK since 28 April 2026

## Listing

**Name** (30 characters): Lumivexa: Photo & Video Editor

**Subtitle** (30): Free camera, beauty & collage

**Promotional text** (170): Every filter, beauty tool, template and 4K export is free. No watermark, no subscription, no account. Edit offline and share anywhere.

**Keywords** (100): selfie,filters,makeup,retouch,collage,templates,stickers,background,remover,enhance,compress,trim

**Description**

> Lumivexa is a camera, photo editor, video editor and collage maker in one app. Every tool is free, and your exports never carry a watermark.
>
> CAMERA
> Live filters, beauty and makeup. Timer, grid, burst, slow motion and up to 4K video on supported devices.
>
> BEAUTY AND MAKEUP
> 19 beauty controls that keep real skin texture, and 12 makeup tools with your own colours. Works on photos and video.
>
> PHOTO EDITOR
> 120 filters, 20 effects, curves, HSL, crop and perspective. Remove objects, swap backgrounds, brush light where you want it. Undo anything; your original is always kept.
>
> ON-DEVICE AI
> Cut out subjects, restore detail and upscale up to 4×, all without sending your photo anywhere.
>
> VIDEO EDITOR
> Trim, split, reverse, freeze, change speed, add transitions, text, stickers, voice-over and your own music. Export up to 4K at 60 FPS where supported.
>
> COLLAGE AND TEMPLATES
> Combine up to 20 photos, or start from 110 designs for birthdays, weddings, travel, business and more.
>
> COMPRESSOR
> Make photos and videos smaller for messaging and email, with a target size if you need one.
>
> No account. No purchases. Works offline. Lumivexa is supported by ads, which never block a feature.

**Category:** Photo & Video. **Price:** Free. **In-app purchases:** none.

## App Privacy answers

With ads **on**, declare what the Google SDK collects. Check Google's current disclosure page first; it usually covers device ID, coarse location, product interaction, advertising data and diagnostics, used for third-party advertising. Mark tracking as *Yes*, because the app shows the tracking prompt.

With Meta App Events configured, also declare what the Facebook SDK collects: at least device ID (linked, used for tracking), product interaction and crash data, for third-party advertising, developer's advertising and analytics. Check Meta's current App Store privacy guidance when you fill this in.

With ads **off and Meta not configured**, answer *Data not collected* and set tracking to *No*. Photos, videos and face positions are never collected in either case.

**Encryption:** uses only exempt encryption (already declared). **Age rating:** answer the questionnaire honestly, and say yes to advertising.

## Notes for App Review

> Lumivexa needs no account. All editing runs on the device. Face landmarks from Apple's Vision framework position beauty and makeup effects; they stay in memory while editing, are never stored or shared, and are not used to identify anyone or for advertising. There are no in-app purchases.

Review rules worth rereading before you submit: 2.3 (accurate listing), 2.5.18 (ads must be marked, closable and reportable: Settings has "Report an advertisement"), 5.1.1 (privacy policy link) and 5.1.2 (tracking permission and face data).

## Screenshots

Apple accepts one to ten per device size, without transparency. Check the current sizes in App Store Connect Help before you start; common accepted sizes are 1320 × 2868 (large iPhone) and 2064 × 2752 (13-inch iPad).

1. Run the app in the largest iPhone simulator and press Command-S for each screen. Repeat on a 13-inch iPad.
2. Use photos you own, with permission from anyone shown.
3. Suggested order: beauty camera, before and after, filters, background removal, video timeline, templates, collage, "everything is free".

The `screenshots` branch shows each screen for reference. Those are test captures with sample pictures, not finished store images.

## Support page text

> **Lumivexa Support.** Questions or a problem? Write to [your address] and tell us your device, iOS version and what happened. Lumivexa is free, so there is nothing to refund or cancel. To remove your data, delete projects in Settings > Storage or delete the app. To report an advert, include a screenshot.

## Sign and upload

1. Join the Apple Developer Program and create the app record in App Store Connect with your bundle identifier.
2. Xcode: Signing & Capabilities, automatic signing, your team.
3. Product > Archive, then Distribute App > App Store Connect > Upload.
4. Test the build with TestFlight, then attach it to version 1.0.0 and submit.
