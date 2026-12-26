# Gem Photography

**Target device:** iPhone 17 Pro Max  
**Platform:** Native iOS / Swift / SwiftUI / AVFoundation  
**Scope:** Still photography only. No video capture or editing.

Gem Photography is a native iPhone photography app combining manual capture, capability-gated RAW workflows, post-capture portrait retouching, film looks, custom LUTs and a Photos-library browser.

## Latest verified build

- **GitHub Actions:** [Run #51954664178 — successful](https://github.com/mindgrind48-hash/iphone-camera-/actions/runs/51954664178)
- **Runner:** `macos-26-intel` (Intel x86_64)
- **Xcode:** 26.6
- **Build target:** Generic physical iPhone / `iphoneos` (arm64)
- **CI tests:** Capture-capability smoke tests passed
- **Packaging:** Unsigned IPA packaged and uploaded
- **Artifact:** `GemPhotography-unsigned-ipa`
- **Artifact ID:** `17915230315`
- **Artifact size:** 349,193 bytes
- **Artifact expiry:** 26 March 2027

Open the Actions run above and download the `GemPhotography-unsigned-ipa` artifact. It contains an **unsigned** IPA. It is not installable as-is without signing/sideloading with a valid certificate/profile or compatible tool. The CI result proves compilation and packaging, not physical camera capture quality.

## Implemented in the current source

### Capture and camera controls
- Native SwiftUI app and AVFoundation photo-capture session.
- Live camera preview; front/rear camera switching.
- Discovery and selection of physical rear camera devices exposed by iOS.
- Pinch-to-zoom and tap-to-focus / auto-exposure point.
- Flash control when supported by the active camera.
- Manual ISO and shutter speed when the active device supports custom exposure.
- Manual lens focus position and automatic focus.
- Manual white-balance temperature/tint and automatic white balance.
- Exposure compensation (EV) and auto-exposure lock.
- Capture timer: 3 / 5 / 10 seconds.
- Five-shot sequential burst capture.
- Live luminance histogram and highlight-clipping percentage indicator.

### Photo formats and resolution
- HEIF and JPEG when the active photo output reports the codec.
- Bayer RAW DNG and Apple ProRAW when matching raw pixel formats are exposed.
- RAW + HEIF when the active camera supports both a raw subtype and HEIF.
- Combined RAW + HEIF chooses an actual available Bayer RAW or ProRAW subtype.
- Resolution choices from the active camera format's supported maximum photo dimensions.
- RAW/ProRAW modes are capability-gated; no intentional silent substitution of one RAW type for another.
- RAW-only captures have a Core Image preview path; the source DNG is kept separately.

### Computational and portrait capture
- Requests depth data and Portrait Effects mattes when the configured output supports them.
- Requests camera calibration data only when delivery is supported.
- Three-frame auto-exposure bracketing at approximately -2 / 0 / +2 EV when the output and exposure mode support it. The three originals are saved separately; this is not an HDR merge.

### Post-capture editing
- Non-destructive workflow: original capture is preserved and edited copies are saved separately.
- Face-landmark-guided skin mask using Vision face contour landmarks.
- Skin smoothing and texture-preservation strength.
- Blemish softening.
- Vision person-segmentation background blur (software portrait effect).
- Built-in looks: Natural, Vivid, Warm, Cool, Rich Contrast, Cinematic, Chrome, Faded, Mono and Noir.
- Exposure, contrast, saturation, warmth, vibrance, sharpness and vignette controls.
- Adjustable monochrome film grain.
- Non-destructive crop ratios: Original, 1:1, 4:3, 3:2, 16:9, 4:5 and 9:16.
- Import standard 3D `.cube` LUTs (2–64 cube size, default 0–1 domain) and apply them to edited exports.
- Save, apply and delete named photo recipes locally. Presets include look, colour, beauty, crop and custom LUT data.

### Photo library
- Photos-library grid and single-photo detail view.
- Reads library only when the user opens the gallery and grants read access.
- Capture saving uses add-only permission.
- Image dimensions, creation date and Live Photo label are displayed when available.

## Not implemented yet / still requiring substantial work

The current app is a feature-rich **development build**, not the final completion of every feature researched. These items remain roadmap work:

- Live viewfinder beauty, live film looks and real-time LUT/Metal preview.
- Production-grade semantic skin segmentation that reliably excludes all hair, eyes, brows, lips, facial hair and clothing across lighting/skin tones.
- RGB histogram, zebra stripes, focus peaking and focus loupe.
- Automatic HDR merge/fusion from bracket frames.
- Multi-frame night photography, alignment and noise fusion.
- Focus bracketing and focus stacking.
- True depth-map-based portrait blur, portrait relighting and refined edge-aware hair treatment. Current background blur uses Vision person segmentation and is an approximation.
- More advanced HSL/curves, split-toning, grain models and custom film-profile editor.
- 1D LUTs, non-default LUT domains and live LUT preview.
- Panorama stitching, computational long exposure, light trails and crowd removal.
- Albums, search, full RAW metadata browser/editor, rating/flagging and full edit history.
- Extensive physical-device validation for every camera, lens, RAW/ProRAW format, depth path, thermal condition and image-quality case.

## Device and API boundaries

- The first target is iPhone 17 Pro Max. The app checks active camera capabilities at runtime rather than assuming all iPhones expose identical APIs or formats.
- The app does not implement a software aperture slider or claim to change the iPhone 17 Pro Max's physical aperture.
- Third-party apps cannot call Apple's private stock-Camera Photonic Engine, Deep Fusion, Smart HDR or Photographic Styles algorithms as drop-in APIs.
- "RAW" here means a raw format genuinely exposed by the active AVCapturePhotoOutput. It does not imply that every Apple sensor/ISP stage is bypassed.
- Beauty and background blur currently run after capture; they are not live preview effects.
- The successful build uses Xcode 26.6 / iOS 26.5 SDK and minimum deployment target iOS 17. It can be tested on later iOS releases when API/runtime compatibility permits, but does not compile APIs exclusive to an iOS 27.3 SDK.

## Build and CI

The GitHub Actions workflow runs on `macos-26-intel` and:
1. Verifies the Intel runner and Xcode installation.
2. Runs `Tests/CapturePolicySmokeTests.swift` with `swiftc`.
3. Lists the Xcode project/scheme.
4. Builds Release for generic iPhoneOS with signing disabled.
5. Packages and uploads an unsigned IPA artifact.

Open `GemPhotography.xcodeproj` in Xcode on macOS, select the `GemPhotography` scheme, configure your signing team, then run on a physical iPhone. Camera hardware is not available in the simulator. Physical-device testing remains necessary for lens availability, RAW/ProRAW output, focus, exposure, white balance, depth/mattes, thermal behavior and image quality.

## Open-source research

The public [HorizonCamera](https://github.com/Eabusham2/HorizonCamera) project was inspected for AVFoundation architecture, capability checks, RAW resource handling, state management and device-test documentation. It is MIT-licensed. Gem Photography is an independent implementation; its code and assets are not copied from that repository.

Commercial product research references included Halide, Moment Pro Camera, ProCamera, Reeflex, Photon Camera, Obscura, Leica LUX, B612, Facetune, Focos, VSCO, Spectre and Camera+.

## Project rule

**Photography only. Preserve originals. Capability-check everything. Never fake a feature.**
