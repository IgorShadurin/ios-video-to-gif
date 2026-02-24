# VideoToGif Implementation Plan

## Acceptance Criteria
- [x] App provides a 3-step flow: Source -> Settings -> Convert.
- [x] User can pick an MP4/video from Photos, preview first frame quickly, and inspect key metadata.
- [x] User can configure GIF settings (FPS, quality, max dimension, optional clip range).
- [x] Conversion generates a GIF file locally with progress updates and robust error handling.
- [x] User can save resulting GIF to Photos.
- [x] Conversion is paywalled with 3 plans: weekly subscription, monthly subscription, and one-time lifetime purchase.
- [x] Paywall supports product loading, purchase, and restore using StoreKit 2.
- [x] Subscription/entitlement state persists across relaunch.
- [x] Core planning and subscription gating logic has automated tests (including edge cases/state transitions).
- [x] Project builds, tests pass, and simulator app launches.
- [x] Manual simulator click-through checks are documented as PASS/FAIL/Blocked.

## Edge Cases (Define First)
- [x] Invalid clip ranges (start < 0, start >= end, end > duration).
- [x] Extremely short videos and very long videos.
- [x] High requested FPS and oversized frame counts requiring safe capping/failure.
- [x] Tiny/huge source resolutions and max-dimension resizing behavior.
- [x] Missing video track or unreadable media.
- [x] Conversion cancellation/failure cleanup of temp artifacts.
- [x] No entitlement state and trial exhaustion should block conversion and show paywall.
- [x] Purchased entitlement should immediately unlock conversion and persist.

## Implementation Tasks
- [x] Add failing unit tests first for GIF planning and subscription access policy.
- [x] Implement planner/access-policy logic to satisfy tests.
- [x] Replace compression models with GIF-specific models and settings persistence.
- [x] Implement metadata inspection for source video and first-frame preview.
- [x] Implement MP4/video -> GIF conversion service with guarded media pipeline.
- [x] Implement StoreKit-backed subscription manager (weekly/monthly/lifetime + restore).
- [x] Rebuild `ContentView` and view model for step UX + paywall integration.
- [x] Update app copy/plist/readme for VideoToGif product text.

## Verification Tasks
- [x] Run Swift package tests.
- [x] Build iOS app target via `xcodebuild`.
- [x] Launch app in iOS Simulator.
- [ ] Manual click-through: pick source media.
- [ ] Manual click-through: modify settings.
- [ ] Manual click-through: start conversion and verify progress states.
- [ ] Manual click-through: validate save flow.
- [x] Record PASS/FAIL/Blocked with notes for each manual flow.

## Manual Simulator Validation Notes
- Launch app and initial screen render: PASS - app launches on iPhone 16 simulator and shows Source step UI.
- Pick source media: BLOCKED - this environment cannot perform simulator UI clicks/photo picker interaction programmatically.
- Modify settings: BLOCKED - dependent on in-app interaction not available in this terminal-only flow.
- Start conversion and observe progress: BLOCKED - dependent on source selection and UI interaction.
- Save GIF flow: BLOCKED - dependent on successful in-app conversion interaction.
