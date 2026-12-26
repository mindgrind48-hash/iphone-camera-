# Gem Photography

**Target:** iPhone 17 Pro Max  
**Platform:** Native iOS / Swift / SwiftUI / AVFoundation  
**Scope:** Still photography only. No video capture or editing.

Gem Photography is an original photography app combining manual capture, capability-gated RAW workflows, non-destructive photo looks and face-region retouching. Its feature set is inspired by professional iPhone camera apps and selected Apple camera capabilities, but it does not use Apple's private Camera-app processing algorithms.

## Current CI build

The Intel/Xcode 26.6 GitHub Actions pipeline has successfully:
- Run capture-capability smoke tests.
- Built the app for the physical iPhoneOS device target (arm64).
- Packaged an unsigned IPA.
- Uploaded the `GemPhotography-unsigned-ipa` workflow artifact.

Latest successful run: https://github.com/mindgrind48-hash/iphone-camera-/actions/runs/51952367728

The artifact is **unsigned**. It must be signed with a valid Apple development/distribution certificate and provisioning profile, or installed using a compatible sideloading/signing workflow. A successful CI compile is not proof of physical camera operation; device testing remains required.

## Implemented in the current source

### Capture
- Native SwiftUI app shell and AVFoundation photo capture session.
- Live camera preview.
- Front/rear switching.
- Discovery and selection of available physical rear lenses.
- Pinch zoom and tap-to-focus / auto-exposure point.
- Capability-gated flash.
- Manual ISO and shutter speed when the active camera supports custom exposure.
- Manual focus lens position and automatic focus.
- Manual white-balance temperature/tint and automatic white balance.
- HEIF, JPEG, Bayer RAW and Apple ProRAW choices when the active photo output reports support.
- RAW + HEIF capture when supported; combined mode selects an actually available RAW subtype.
- Maximum photo dimensions discovered from the active camera format, with resolution choices based on real supported dimensions.
- 3 / 5 / 10 second capture timer.
- Depth and Portrait Effects matte capture requested when supported by the active output.
- Camera calibration data requested only when the configured output reports support.

### Monitoring
- Live luminance histogram.
- Highlight clipping percentage indicator.
- Active capture-format selector.
- Lens selector and capture status reporting.

### Editing
- Separate original and edited image resources; an edit does not overwrite the source capture.
- Face-rectangle-based post-capture smoothing, texture-preservation strength and blemish-softening controls.
- Natural, Vivid, Warm, Cool, Rich Contrast, Cinematic, Chrome, Faded, Mono and Noir looks.
- Exposure, contrast, saturation, warmth, vibrance, sharpness and vignette adjustments.
- Save edited copies to Photos.

### Safety and capability rules
- RAW/ProRAW modes are offered only when the active camera output reports the corresponding pixel format.
- HEIF/JPEG modes are offered only when the output reports the corresponding codec.
- Resolution choices come from the active format's supported maximum photo dimensions.
- No silent RAW subtype or file-format substitution is intended.
- No fake software aperture control.
- Unsupported features should be unavailable, not cosmetic controls.

## Not yet implemented / requires further development

These are roadmap items, not claims about the current build:
- Live viewfinder beauty processing.
- Precise semantic skin segmentation and skin-only masking that protects eyes, brows, lips, hair and clothing.
- Exposure bracketing and automated HDR fusion.
- Night-mode multi-frame alignment/fusion.
- Focus bracketing and focus stacking.
- Zebra stripe overlay, focus peaking, focus loupe and RGB histogram.
- Custom LUT import and user-created film recipes.
- Grain/texture simulation and advanced HSL/curves colour grading.
- Depth-aware portrait relighting and adjustable background blur using captured depth/mattes.
- Photo library browser, albums, metadata viewer and non-destructive edit history.
- Custom presets, external RAW import, panorama stitching and long-exposure compositing.
- Full physical-device quality, thermal, RAW/ProRAW and lens-switching validation.

## Build and test

Open `GemPhotography.xcodeproj` in Xcode on macOS, select the `GemPhotography` scheme, set your signing team, and run on a physical iPhone. The current GitHub CI runs on `macos-26-intel` with Xcode 26.6 and builds for generic iPhoneOS with code signing disabled.

The CI smoke tests exercise the shared capture policy:
- Formats are exposed only when their capabilities exist.
- RAW + HEIF requires both a supported RAW subtype and HEIF.
- Bayer RAW and ProRAW are treated as distinct capabilities.
- Resolution choices are deduplicated and sorted.
- Control values are clamped safely.

Physical-device validation is still necessary for sensor data, real lens selection, shutter/ISO limits, RAW/ProRAW availability, depth delivery, image quality and thermals.

## Technical boundaries

- iOS 17 remains the minimum deployment target; a build made with Xcode 26.6 / iOS 26.5 SDK is intended to run on compatible newer iOS versions, including iOS 27.3, but it cannot compile against APIs exclusive to the iOS 27.3 SDK.
- Third-party iOS apps cannot call Apple's private Photonic Engine, Deep Fusion, Smart HDR or Photographic Styles rendering pipeline as a drop-in API.
- A third-party app cannot add a physical variable-aperture mechanism to iPhone 17 Pro Max.
- "RAW" refers to a format genuinely exposed by the active capture output; it does not imply bypassing every Apple sensor/ISP stage.
- The current beauty effect is a simple face-region post-capture softening implementation, not a production-grade skin segmentation model and not live preview processing.

## Open-source research

The public [HorizonCamera](https://github.com/Eabusham2/HorizonCamera) project was inspected for AVFoundation architecture, capability checks, RAW resource handling, state management and device-test documentation. It is MIT-licensed. Gem Photography is an independent implementation; its code and assets are not copied from that repository.

Product research references included Halide, Moment Pro Camera, ProCamera, Reeflex, Photon Camera, Obscura, Leica LUX, B612, Facetune, Focos, VSCO, Spectre and Camera+.

## Project rule

**Photography only. Preserve originals. Capability-check everything. Never fake a feature.**
