# Gem Photography

**Target device:** iPhone 17 Pro Max  
**Platform:** Native iOS / Swift / SwiftUI / AVFoundation  
**Scope:** Still photography only. No video capture or editing.

Gem Photography is a native iPhone photography app combining manual capture, capability-gated RAW workflows, live and post-capture colour/skin processing, film looks, custom 3D LUTs and a Photos-library browser.

## Latest verified build

- **GitHub Actions:** [Run #69 — successful](https://github.com/mindgrind48-hash/iphone-camera-/actions/runs/51966162853)
- **Commit:** `67afca9ac1eb062f19b1638f8543a7183477ced9`
- **Runner:** `macos-26-intel` (Intel x86_64)
- **Xcode:** 26.6 / iOS 26.5 SDK
- **Build target:** Generic physical iPhone / `iphoneos` (arm64)
- **CI tests:** Swift Package unit tests and capture-policy smoke tests passed
- **Device build:** Release compile passed; app bundle and IPA metadata validated
- **Artifacts:** `GemPhotography-unsigned-ipa` and `GemPhotography-complete-source`
- **Source integrity:** all 18 tracked files were checked against the ZIP manifest and SHA-256 values

The IPA is **unsigned**. It must be signed using Sideloadly or another signing workflow before it can be installed on an iPhone. CI proves compilation, packaging and bundle metadata—not live camera operation, sustained frame rate, thermal behaviour or final image quality on an iPhone.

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
- Live luminance histogram and highlight-clipping percentage indicator, plus an RGB channel histogram when the active video output exposes supported YCbCr/BGRA colour samples.
- Preview-only zebra highlight warning with adjustable threshold and edge-based focus-peaking assist; both overlays are excluded from saved photos.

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

### Live and post-capture processing
- Non-destructive workflow: original capture is preserved and edited copies are saved separately.
- Face-landmark-guided skin mask using Vision face contour landmarks.
- Skin smoothing and texture-preservation strength.
- Blemish softening.
- Vision person-segmentation background blur (software portrait effect).
- Built-in looks: Natural, Natural Reference, Soft Portrait, Vivid, Warm, Cool, Rich Contrast, Cinematic, Chrome, Faded, Film, Golden Glow, Mono and Noir; look intensity is adjustable in the live preview.
- Exposure, contrast, saturation, warmth, vibrance, sharpness and vignette controls.
- Adjustable monochrome film grain.
- Non-destructive crop ratios: Original, 1:1, 4:3, 3:2, 16:9, 4:5 and 9:16.
- Import standard 3D `.cube` LUTs (2–64 cube size, default 0–1 domain); LUT intensity updates the live preview and is applied to saved edits.
- Save, apply and delete named photo recipes locally. Presets include look, colour, beauty, crop and custom LUT data.

### Photo library
- Photos-library grid and single-photo detail view.
- Reads library only when the user opens the gallery and grants read access.
- Capture saving uses add-only permission.
- Image dimensions, creation date and Live Photo label are displayed when available.

## Not implemented yet / still requiring substantial work

The current app is a feature-rich **development build**, not completion of every feature researched. The following items remain roadmap work:

- **Production-grade semantic skin segmentation.** Current live masking uses Vision face landmarks, a face-contour polygon and protected eye/brow/lip regions. It is an approximation, not semantic skin recognition; hair, facial hair and skin/background edges can still be included or missed.
- **Front-camera display/Retina-style flash.** The flash picker controls the rear LED only.
- **Focus loupe.** Luminance and RGB histograms are available; RGB mode is built from supported video-output colour samples and reports unavailable formats rather than inventing channels. Zebra warnings and edge-based focus peaking are available as preview-only aids; peaking is not a sensor focus-plane map.
- **Automatic HDR merge/fusion from bracket frames.** The current three-shot bracket saves separate originals; it does not merge them into an HDR image.
- **A true HDR/SDR capture switch.** Public AVFoundation controls used here do not offer a switch that globally disables Apple's stock-camera Photonic Engine / Deep Fusion / Smart HDR pipeline. Bayer RAW is the least-processed capture path available when exposed; ProRAW remains partly processed; HEIF/JPEG use the system photo pipeline.
- **Focus bracketing and focus stacking.**
- **True depth-map-based portrait blur, portrait relighting and refined edge-aware hair treatment.** Current background blur uses Vision person segmentation after capture and is an approximation.
- **More advanced HSL/curves, split-toning, grain models and a custom film-profile editor.**
- **1D LUTs and non-default LUT domains.** Current 3D `.cube` import supports cube sizes 2–64 and the default 0–1 domain; those LUTs can be previewed live and applied to saved edits.
- **Panorama stitching, computational long exposure, light trails and crowd removal.**
- **Albums, search, full RAW metadata browser/editor, rating/flagging and full edit history.**
- **Polished app icon and launch artwork.**
- **Extensive physical-device validation** for every camera/lens, RAW/ProRAW format, depth path, lighting condition, thermal state and final image-quality case.

## Device and API boundaries

- The first target is iPhone 17 Pro Max. The app checks active camera capabilities at runtime rather than assuming all iPhones expose identical APIs or formats.
- The app does not implement a software aperture slider or claim to change the iPhone 17 Pro Max's physical aperture.
- Third-party apps cannot call Apple's private stock-Camera Photonic Engine, Deep Fusion, Smart HDR or Photographic Styles algorithms as drop-in APIs, nor globally disable those system algorithms with a single public AVFoundation switch.
- The capture-priority selector chooses speed versus photo quality; it is not an HDR/SDR switch. The virtual-device fusion selector controls multi-camera fusion only; it does not turn off all Apple ISP processing.
- Bayer RAW is the least-processed available RAW path when supported; Apple ProRAW is scene-referred but demosaiced and partially processed; HEIF/JPEG are system-processed formats.
- "RAW" here means a raw format genuinely exposed by the active AVCapturePhotoOutput. It does not imply that every Apple sensor/ISP stage is bypassed.
- Beauty and film looks use the live preview and the shared still-photo grading pipeline. Face masking remains a Vision face-landmark approximation; see the live-processing limitations below.
- The successful build uses Xcode 26.6 / iOS 26.5 SDK and minimum deployment target iOS 17. It can be tested on later iOS releases when API/runtime compatibility permits, but does not compile APIs exclusive to an iOS 27.3 SDK.

## Build and CI

The GitHub Actions workflow runs on `macos-26-intel` and:
1. Verifies the runner architecture and Xcode installation.
2. Runs the Swift Package unit tests and capture-policy smoke tests.
3. Lists the Xcode project/scheme.
4. Builds Release for generic iPhoneOS with signing disabled.
5. Validates the built `.app` bundle identity and executable.
6. Packages an unsigned IPA, then validates its bundle identifier, executable and app package type.
7. Exports the complete tracked source as ZIP and TXT, with a manifest and SHA-256 checksums.
8. Uploads the IPA and source export as separate workflow artifacts.

Open `GemPhotography.xcodeproj` in Xcode on macOS, select the `GemPhotography` scheme, configure your signing team, then run on a physical iPhone. Camera hardware is not available in the simulator. Physical-device testing remains necessary for lens availability, RAW/ProRAW output, focus, exposure, white balance, depth/mattes, thermal behavior and image quality.

## Open-source research

The public [HorizonCamera](https://github.com/Eabusham2/HorizonCamera) project was inspected for AVFoundation architecture, capability checks, RAW resource handling, state management and device-test documentation. It is MIT-licensed. Gem Photography is an independent implementation; its code and assets are not copied from that repository.

Commercial product research references included Halide, Moment Pro Camera, ProCamera, Reeflex, Photon Camera, Obscura, Leica LUX, B612, Facetune, Focos, VSCO, Spectre and Camera+.

## Project rule

**Photography only. Preserve originals. Capability-check everything. Never fake a feature.**

## Live photographic processing implementation — feature branch

Branch: \`feat/live-photo-processing-engine\`

The feature branch adds an AVFoundation video-data-output path which feeds a bounded latest-frame processor. A MetalKit view renders the Core Image result in Display P3. The same Core Image grading function is used for the live preview and for the full-resolution edited export. The untouched camera capture remains stored separately.

### Implemented in the branch

- Live colour/style preview: exposure, highlight/shadow adjustment, contrast, saturation, vibrance, temperature, tint, look intensity, 3D LUT intensity, skin warmth, redness reduction, texture, glow, sharpness, vignette and grain.
- Live skin smoothing and blemish softening using a throttled Vision face-landmark mask. Face analysis runs periodically on a reduced image; the live processing image is capped at a 1920-pixel maximum dimension before rendering.
- Texture preservation is applied after smoothing as controlled detail restoration. The UI exposes smoothing and texture preservation independently.
- The video output uses a bi-planar 420 video-range format rather than forced BGRA conversion. Late frames are discarded and the processor keeps the latest processed frame rather than accumulating an unbounded queue.
- The Photography Studio contains a small live processed preview above the scrollable controls, so slider changes remain visible while settings are open.
- Actual Metal-rendered FPS and dropped source frames are shown as separate diagnostics.
- Colour processing uses an explicit Display P3 working/output colour space for still exports and the iOS CAMetalLayer colour-space property for preview output.
- Edited exports retain source ImageIO metadata where supported. Original HEIF/JPEG/RAW capture bytes remain separate; RAW rendering to an edited companion is best-effort and never replaces the DNG.
- Camera preferences, look controls and beauty settings persist. Saved presets and imported LUTs update the live preview.

### Compatibility reference and honest limits

Apple's [iPhone 18 Pro Max technical specifications](https://www.apple.com/in/iphone-18-pro/specs/) list a 48MP Main camera with a physical variable-aperture mechanism, 48MP Ultra Wide and 48MP Telephoto cameras, 8x optical-quality zoom, Adaptive True Tone flash, Pro camera controls, Photographic Styles 3, Focus/Depth Control portraits, Night mode, 48MP macro, ProRAW and wide-colour Live Photos. The front camera is 18MP Center Stage with autofocus, Retina Flash and its own photo features.

Apple's [iPhone 17 Pro Max specifications](https://support.apple.com/en-in/125091) show that the target device already has a 48MP triple-camera system, 24MP/48MP high-resolution capture choices, 12MP 2x/8x optical-quality framing, ProRAW, Live Photos, 48MP macro and many overlapping photo functions. Its Main camera has a fixed ƒ/1.78 aperture, not the iPhone 18 Pro's selectable physical apertures.

| iPhone 18 feature | Gem Photography status on iPhone 17 Pro Max |
|---|---|
| 48MP Main / Ultra Wide / Telephoto capture hardware | Available only to the extent exposed by the iPhone 17 camera hardware and active AVFoundation format |
| 24MP / 48MP still capture | Native hardware-supported modes where the selected camera exposes them |
| 12MP export | Software downsample from original; not a new sensor mode |
| Variable Main-camera aperture | Hardware-only; not replicated |
| Adaptive True Tone flash / Retina front flash | Hardware-only features; not recreated as genuine flash hardware |
| Photonic Engine / Deep Fusion / Smart HDR 5 | Apple's system processing; not available as public third-party drop-in algorithms or a global on/off switch |
| Photographic Styles 3 texture/grain/colour experience | Independent adjustable software style approximation; not Apple's proprietary algorithm |
| Skin smoothing, texture and colour adjustments | Independent live software processing using Vision face landmarks and Core Image |
| Preview and final edited-photo grading | Shared software grading pipeline; preview/still ISP input can differ, so pixel identity is not guaranteed |
| Live Photos, RAW/ProRAW, HEIF/JPEG | Preserved where supported by the active device/output and current capture mode |

### Processing and image-quality limitations

- The face mask uses Vision face landmarks, not a trained semantic skin segmentation model. It can include or miss hair, facial hair, skin/background boundaries and other regions in difficult scenes. This is an initial live implementation, not production-grade semantic skin detection.
- Blemish reduction is a masked denoise approximation; it does not perform semantic blemish detection.
- Background blur remains post-capture.
- Preview video frames and still photos are separate AVFoundation outputs. They may differ in ISP noise reduction, white balance, exposure and image detail. The shared grading stage improves look consistency but cannot guarantee pixel-identical output.
- The Natural Reference look is an independent colour profile, not Apple's Photographic Styles implementation.
- There is no genuine global SDR/HDR switch in the current public AVFoundation implementation. Capture quality priority is not an HDR toggle; virtual-device fusion does not disable all Apple ISP processing.
- Actual preview FPS, memory use, sustained thermal behaviour, skin-mask quality, Live Photo pairing, RAW output and final image quality still require physical iPhone 17 Pro Max testing.

### Build status

GitHub Actions [run #64](https://github.com/mindgrind48-hash/iphone-camera-/actions/runs/51964121205) successfully passed the Swift Package tests, capture-policy smoke tests, Xcode scheme check, generic iPhoneOS Release build, app-bundle validation, IPA packaging and IPA metadata validation for commit \`ab63fce667c113d46a90ed875b554a05e48a9fdd\`.

The subsequent feature-branch revision adds the settings mini-preview, explicit wide-colour still-rendering configuration, source metadata preservation and the complete source-export artifact step. Its own CI run must pass before that exact newer revision is called verified.

The IPA is unsigned and must be signed by Sideloadly or another signing workflow. A successful generic iPhoneOS build is not physical-device runtime validation.
