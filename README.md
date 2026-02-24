# Video to GIF Maker

`Video to GIF Maker` converts short video clips into GIFs directly on-device.

## Features
- 3-step UX: pick source, tune settings, convert/save.
- Fast first-frame preview and source metadata summary.
- GIF controls: FPS, quality, max dimension, clip range, loop count.
- Local conversion pipeline with progress reporting and guarded failure handling.
- Save generated GIFs to Photos.
- Monetization flow with StoreKit plans:
  - Weekly subscription
  - Monthly subscription
  - Lifetime one-time purchase
- Free tier: 1 conversion per day.

## Showcase
### Step 1 - Source
![Step 1 Source](showcase/step-source.png)

### Step 2 - Settings
![Step 2 Settings](showcase/step-settings.png)

### Step 3 - Convert
![Step 3 Convert](showcase/step-convert.png)

## StoreKit Product IDs
- `videotogif_weekly`
- `videotogif_monthly`
- `videotogif_lifetime`

## Build
Use Xcode or run:

```bash
xcodebuild -project AwesomeApp.xcodeproj -scheme AwesomeApp -destination 'platform=iOS Simulator,name=iPhone 16' build
```
