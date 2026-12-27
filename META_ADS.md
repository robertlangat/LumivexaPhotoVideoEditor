# Advertising Lumivexa on Facebook and Instagram

The Meta SDK (App Events) is built in. It stays switched off until you add two values.

## 1. Create the Meta app

1. Go to developers.facebook.com, choose **My Apps > Create App**, and connect it to your business portfolio.
2. Under **App settings > Basic**, add the **iOS** platform with bundle ID `com.lumivexa.photoeditor`. Add the App Store ID once you have it.
3. Add your privacy policy web address, then switch the app to **Live**.

## 2. Connect the code

In `Config/App.xcconfig`:

```
META_APP_ID = 1234567890123456
META_CLIENT_TOKEN = your client token
```

The App ID is on the dashboard. The client token is under **App settings > Advanced**. Both end up inside every copy of the app, so they are safe in this file. The **App Secret** is not: never put it in the project.

## 3. Check that events arrive

1. Run the app on a real iPhone, finish the introduction, wait on Home, and answer the prompts.
2. Export a photo.
3. In Meta **Events Manager**, choose your app and open **Test Events**.

## 4. After the app is published

1. Add the App Store ID in the Meta app settings, and in `Lumivexa/Configuration/AppInfo.swift`.
2. In Ads Manager, link the app to your ad account and create an **App promotion** campaign.
3. Start by optimising for installs. Once enough events arrive, you can optimise for `MediaExported`, which marks people who really use the app.

## What is sent

| Event | When |
|---|---|
| Install and app open | Automatic |
| `CompleteTutorial` | The introduction was finished |
| `TemplateUsed` | A template was opened |
| `MediaExported` | An export finished. `kind`: photo, video, design, compressedVideo or compressedPhoto |

Never sent: photos, videos, text, file or project names, face data, or which filter or template was chosen. Meta's optional collection of screen titles and screen layouts is off. Leave "Automatically include more app event details" and "Automatically send more app information" off in Events Manager too.

## Privacy

- **Europe, the UK and Switzerland:** the app asks before anything is sent.
- **Elsewhere:** events are sent after the iOS tracking prompt is answered. Saying no there only withholds the advertising ID; basic events are still sent.
- **Everyone** can switch it off in Settings > Share app activity with Meta.

Have a lawyer confirm this suits the countries you launch in, including Kenya's Data Protection Act. The privacy policy draft already describes it.

To remove Meta completely, set `META_EVENTS_ENABLED = NO`.
