<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/Icon.png" width="112" alt="Mintlight icon">
</p>

<h1 align="center">Mintlight</h1>

<p align="center">
  Portrait and photo retouching on the iPhone, entirely on the device.<br>
  SwiftUI, Vision, Core Image, Metal. No accounts, no servers, no third-party code.
</p>

<p align="center">
  <img src="media/mintlight-1.png" width="240" alt="Home">
  <img src="media/mintlight-2.png" width="240" alt="Light tools">
  <img src="media/mintlight-3.png" width="240" alt="Filters">
</p>

Published on the App Store by Vols Industries Oy.
[Support](https://vols-industries.github.io/light-apps/support.html#mintlight) ·
[Privacy policy](https://vols-industries.github.io/light-apps/mintlight/privacy.html) ·
Sister app: [Monthlight](https://github.com/Vols-Industries/monthlight)

---

## Features

- **Beauty:** skin smoothing, fine-line softening, skin tone and glow, with Natural, Soft and Radiant presets.
  Eyes, brows and lips stay sharp.
- **Features:** eye size, nose size and width, lip fullness.
- **Group photos:** every face gets a numbered circle; edits apply only to the face you choose.
- **Body:** reshape an oval area (slimmer or wider) and lengthen legs between two guides.
- **Shape:** crop with free, square, 4:3 and 16:9 frames; rotate.
- **Light:** exposure, brightness, contrast, saturation, warmth, shadows, highlights.
- **Filters:** Vivid, Warm, Cool, Mono, Noir, Fade, Chrome.
- **Repair:** spot fixer and red-eye, with an adjustable brush and pinch zoom.
- Undo and redo (60 steps), compare with the original, save as a new JPEG copy. The original is never changed.

## The render pipeline (`PhotoEngine.renderDetails`)

1. Decode with ImageIO as a downsampled thumbnail: 1 500 px for the live preview, 6 000 px when saving.
2. Rotate and crop.
3. Body: two Core Image warp kernels written in Metal (`reshapeBody`, `lengthenLegs`). Nothing outside
   the oval or the leg band moves.
4. Spot repair on the CPU: each blemish is replaced by the best-matching patch of eight around it, with a
   feathered edge; red-eye lowers the red channel only where red dominates.
5. Faces: Vision `VNDetectFaceLandmarksRequest` (revision 3, 76 points), cached per geometry, so a slider
   drag doesn't re-run detection. The selected face is matched by overlap, never by detector order.
6. A skin mask from the face contour, with the eyes, brows and lips cut out, feathered inward only.
7. Feature warps on the CPU, one small patch per feature with bilinear sampling, limited to the face box.
8. Skin: a Metal colour kernel lifts fine dark creases (`softenSkinLines`), then noise reduction, exposure
   and highlight/shadow; the result is cut to the face's bounds and blended through the mask, so nothing
   else in a group photo changes.
9. Global light and colour, then the filter.

## Build and run

Requirements: a Mac with **Xcode 27** or later (built and tested with Xcode 27.1) and its Metal Toolchain
(`xcodebuild -downloadComponent MetalToolchain`), iOS 17 or later on the device. No packages to fetch.

```sh
git clone https://github.com/Vols-Industries/mintlight.git
open mintlight/Mintlight.xcodeproj
```

Pick your team under Signing & Capabilities and run. With your own team, change the bundle identifiers in
`project.yml`. `project.yml` is the source of the Xcode project ([XcodeGen](https://github.com/yonaskolb/XcodeGen));
after changing it, run `xcodegen generate`. The icon is drawn by `tools/icon.swift` (Core Graphics, no image
assets): `swift tools/icon.swift`.

## Tests

```sh
xcrun simctl privacy booted grant photos-add industries.vols.mintlight
xcodebuild test -project Mintlight.xcodeproj -scheme Mintlight \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

Photo engine tests on a public-domain portrait (wrinkle softening, face isolation in group photos, crop and
warp bounds, transparent selection, repair) and UI flows through the editor. The group-photo flow needs a
two-face photo named `test-group.png` in the app's Documents folder on the simulator; saving a copy needs the
`photos-add` grant above.

**Screenshots.** The App Store screenshots come from a UI test on the demo photo (drawn in code), skipped
unless asked for:

```sh
TEST_RUNNER_SCREENSHOT_DIR=/tmp/shots xcodebuild test -project Mintlight.xcodeproj -scheme Mintlight \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' -only-testing:MintlightUITests/StoreScreenshots
```

**Screen recording.** `UITests/ReviewRecording` walks the typical flow on a real iPhone, from the Home Screen
icon to "Saved to Photos"; XCTest records the device's screen while it runs. It is skipped unless
`TEST_RUNNER_REVIEW_RECORDING` is set, and its header says how to prepare the phone and keep the recording.

## Layout

```
App/        the app: gallery, editor screens, EditorModel, PhotoEngine, BodyKernels.metal
Tests/      photo engine tests and their fixture
UITests/    editor flows, the store screenshots and the screen recording flow
media/      README pictures
tools/      icon.swift
project.yml
```

## Privacy

No networking code, SDK or analytics library; the privacy manifest declares no tracking and no collected
data. Photos and face landmarks are processed in memory on the device; the saved copy carries none of the
original's metadata. Full policy:
[vols-industries.github.io/light-apps/mintlight/privacy.html](https://vols-industries.github.io/light-apps/mintlight/privacy.html).

## Releasing

No CI here on purpose. Raise `CFBundleShortVersionString` / `CFBundleVersion` in `App/Info.plist`, then
Product → Archive in Xcode and Distribute App → App Store Connect.

## License

Copyright © 2026 Vols Industries Oy. All rights reserved. The source is public so anyone can see what the app
does with their data; it is not licensed for reuse.

The test fixture `Tests/Fixtures/astronaut.png` is a public-domain NASA photograph distributed with
[scikit-image](https://github.com/scikit-image/scikit-image); it is used only by the tests and is not in the app.
