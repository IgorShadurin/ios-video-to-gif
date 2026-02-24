# Video to GIF Maker

`Video to GIF Maker` converts short video clips into GIFs directly on-device.

## Features
- 3-step UX: pick source, tune settings, convert/save.
- Fast first-frame preview and source metadata summary.
- GIF controls: FPS, quality, max dimension, loop count.
- Local conversion pipeline with progress reporting and guarded failure handling.
- Save generated GIFs to Photos.
- Monetization flow with StoreKit plans:
  - Weekly subscription
  - Monthly subscription
  - Lifetime one-time purchase
- Free tier: 1 conversion per day.

## Showcase
### Step 1 - Source
<img src="showcase/step-source.png" alt="Step 1 Source" width="300" />

### Step 2 - Import
<img src="showcase/step-settings.png" alt="Step 2 Import" width="300" />

### Step 3 - Convert
<img src="showcase/step-convert.png" alt="Step 3 Convert" width="300" />

## StoreKit Product IDs
- `videotogif_weekly`
- `videotogif_monthly`
- `videotogif_lifetime`

## Build
Use Xcode or run:

```bash
xcodebuild -project AwesomeApp.xcodeproj -scheme AwesomeApp -destination 'platform=iOS Simulator,name=iPhone 16' build
```
