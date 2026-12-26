# Gem Photography

**Target device:** iPhone 17 Pro Max  
**Platform:** Native iOS / Swift / SwiftUI / AVFoundation  
**Scope:** Still photography only. No video capture or editing.

Gem Photography is a native iPhone photography app combining manual capture, capability-gated RAW workflows, post-capture portrait retouching, film looks, custom LUTs and a Photos-library browser.

## Latest verified build

- **GitHub Actions:** [Run #51960554081 — successful](https://github.com/mindgrind48-hash/iphone-camera-/actions/runs/51960554081)
- **Commit:** `a3a59a61db2535023af867a60605c6e4077f224d`
- **Runner:** `macos-26-intel` (Intel x86_64)
- **Xcode:** 26.6
- **Build target:** Generic physical iPhone / `iphoneos` (arm64)
- **CI tests:** Capture-policy smoke tests passed
- **Bundle validation:** Bundle ID, executable and `APPL` package type verified
- **IPA validation:** Metadata read back from the packaged IPA and verified
- **Artifact:** `GemPhotography-unsigned-ipa`
- **Artifact ID:** `17916697716`
- **Artifact size:** 402,431 bytes
- **Artifact expiry:** 26 March 2027

This is an **unsigned** IPA. Sideload it using a tool such as Sideloadly and sign it with your own Apple ID/certificate. CI proves compilation, packaging and bundle metadata—not real-camera behavior or image quality on an iPhone.

## iPhone 18 Pro Max still-photo reference checklist

Apple's official [iPhone 18 Pro technical specifications](https://www.apple.com/in/iphone-18-pro/specs/) list these still-photo capabilities:

- **Rear camera hardware:** 48MP Fusion Main with variable aperture (ƒ/1.48, ƒ/1.8, ƒ/2.8, ƒ/4), 48MP Ultra Wide, 48MP Telephoto, 2x/4x/8x optical-quality framing, up to 40x digital zoom, sensor-shift stabilization, autofocus and macro.
- **Capture controls:** aperture, shutter speed, white balance, histogram and Apple Reference Image; Adaptive True Tone flash.
- **Apple computational processing:** Photonic Engine, Deep Fusion and Smart HDR 5.
- **Portrait and scene modes:** focus/depth control, six Portrait Lighting effects, Night mode, 63MP panorama, Photographic Styles 3, smart focus tracking and spatial photos.
- **Other still-photo features:** ProRAW, wide-colour Live Photos, lens correction, red-eye correction, automatic image stabilization, burst, geotagging, HEIF/JPEG/DNG.
- **Front camera:** 18MP Center Stage camera, autofocus, Retina Flash, tap-to-zoom/rotate, Center Stage photo framing, portrait depth/focus controls, six lighting effects, Night mode, Photographic Styles 3, ProRAW, wide-colour Live Photos, lens correction and burst.

This list is the **reference-device inventory**, not a claim that all these features are currently implemented in Gem Photography. The iPhone 17 Pro Max cannot gain the iPhone 18's physical variable-aperture mechanism, sensor/lens hardware or Adaptive True Tone flash through software. Runtime capability checks decide which controls Gem Photography can expose on the connected iPhone.

## Implemented in the current source

### Capture and camera controls
- Native SwiftUI app and AVFoundation photo-capture session.
- Live camera preview with an always-visible front/rear switch.
- Discovery and selection of physical rear camera devices exposed by iOS.
- Pinch-to-zoom and preview-layer coordinate-correct tap-to-focus / auto-exposure.
- Rear flash Off / Auto / On, where supported by the active camera.
- Capture settings saved in app preferences, with Save Camera Setup and Reset Camera controls.
- Compact horizontal quick-control strip; full-height settings sheet; latest-photo thumbnail opens the editor on demand rather than forcing the editor over the viewfinder.
- Capture quality priority (Balanced / Maximum detail) and virtual-device multi-camera fusion selection, only when supported.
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
- Processed export size choices of 12MP / 24MP / the active camera's maximum when that sensor exposes those sizes. 12MP and 24MP are downsampled exports from the highest supported capture; they are not separate hardware sensor modes. The full original remains separately preserved.
- RAW/ProRAW modes are capability-gated and use separate output configurations. Bayer RAW explicitly disables the ProRAW pipeline; ProRAW is enabled only for the ProRAW mode (or when a RAW+HEIF fallback requires it).
- RAW requests do not receive the processed-image dimension override.
- RAW-only captures have a Core Image preview path; the source DNG is kept separately.
- Live Photo pipeline is enabled before the capture session starts when supported. A Live Photo movie is saved as the paired-video resource of the same Photos asset as its still image.

### Computational and portrait capture
- Requests depth data and Portrait Effects mattes when the configured output supports them.
- Requests camera calibration data only when delivery is supported.
- Three-frame auto-exposure bracketing at approximately -2 / 0 / +2 EV when the output and exposure mode support it. The three originals are saved separately; this is not an HDR merge.
- Camera-input changes stop/restart the session and re-check Live Photo and ProRAW pipeline support before restarting.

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

- Live viewfinder beauty, live film looks and real-time LUT/Metal preview. The film-look and beauty sections are explicitly labelled post-capture; actual exposure, focus, white balance and flash settings affect capture.
- Front-camera display/Retina-style flash; current flash control is for supported rear LED flash.
- Production-grade semantic skin segmentation that reliably excludes all hair, eyes, brows, lips, facial hair and clothing across lighting/skin tones.
- RGB histogram, zebra stripes, focus peaking and focus loupe; current live histogram is luminance-only.
- Automatic HDR merge/fusion from bracket frames; the current bracket saves separate frames.
- A true HDR/SDR capture switch. Public AVFoundation controls used here do not offer a switch that globally disables Apple's stock-camera Photonic Engine / Deep Fusion / Smart HDR pipeline. Bayer RAW is the least-processed capture path available when the active camera exposes it; ProRAW remains partly processed; HEIF/JPEG use the system photo pipeline.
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
- Third-party apps cannot call Apple's private stock-Camera Photonic Engine, Deep Fusion, Smart HDR or Photographic Styles algorithms as drop-in APIs, nor globally disable those system algorithms with a single public AVFoundation switch.
- The capture-priority selector chooses speed versus photo quality; it is not an HDR/SDR switch. The virtual-device fusion selector controls multi-camera fusion only; it does not turn off all Apple ISP processing.
- Bayer RAW is the least-processed available RAW path when supported; Apple ProRAW is scene-referred but demosaiced and partially processed; HEIF/JPEG are system-processed formats.
- "RAW" here means a raw format genuinely exposed by the active AVCapturePhotoOutput. It does not imply that every Apple sensor/ISP stage is bypassed.
- Beauty and film looks currently run after capture; they are not live viewfinder effects.
- The successful build uses Xcode 26.6 / iOS 26.5 SDK and minimum deployment target iOS 17. It can be tested on later iOS releases when API/runtime compatibility permits, but does not compile APIs exclusive to an iOS 27.3 SDK.

## Build and CI

The GitHub Actions workflow runs on `macos-26-intel` and:
1. Verifies the Intel runner and Xcode installation.
2. Runs `Tests/CapturePolicySmokeTests.swift` with `swiftc`.
3. Lists the Xcode project/scheme.
4. Builds Release for generic iPhoneOS with signing disabled.
5. Validates the built `.app` bundle identity and executable.
6. Packages an unsigned IPA, then reads the packaged `Info.plist` back and validates the bundle identifier, executable and app package type.
7. Uploads the unsigned IPA artifact.

Open `GemPhotography.xcodeproj` in Xcode on macOS, select the `GemPhotography` scheme, configure your signing team, then run on a physical iPhone. Camera hardware is not available in the simulator. Physical-device testing remains necessary for lens availability, RAW/ProRAW output, focus, exposure, white balance, depth/mattes, thermal behavior and image quality.

## Open-source research

The public [HorizonCamera](https://github.com/Eabusham2/HorizonCamera) project was inspected for AVFoundation architecture, capability checks, RAW resource handling, state management and device-test documentation. It is MIT-licensed. Gem Photography is an independent implementation; its code and assets are not copied from that repository.

Commercial product research references included Halide, Moment Pro Camera, ProCamera, Reeflex, Photon Camera, Obscura, Leica LUX, B612, Facetune, Focos, VSCO, Spectre and Camera+.

## Project rule

**Photography only. Preserve originals. Capability-check everything. Never fake a feature.**
