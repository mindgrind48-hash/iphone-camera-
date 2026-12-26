# Gem Photography

**Repository:** `mindgrind48-hash/iphone-camera-`  
**Target device:** iPhone 17 Pro Max  
**Platform:** Native iOS / Swift / SwiftUI  
**Scope:** Still photography only. No video capture or editing.

Gem Photography is intended to combine professional still-photo capture, minimally processed RAW workflows, computational photography, natural skin retouching, film-inspired colour and a non-destructive photo library.

## Current implementation status

This is the first native iOS foundation, not a claim that the entire product is finished.

### Implemented in the initial foundation
- Native SwiftUI app shell.
- AVFoundation camera session and live camera preview.
- Back/front camera switching.
- Rear physical lens selection when the device exposes the lens.
- Pinch-to-zoom and tap-to-focus.
- Automatic exposure and manual ISO/shutter controls when supported.
- Flash toggle when supported.
- Still JPEG capture.
- Save captured stills to the user's Photos library with add-only permission.
- Capability checks and visible permission/error states.

### Planned, not yet implemented
- Bayer RAW DNG and Apple ProRAW capture, with exact format selection and no silent fallback.
- RAW + processed pair capture and original preservation.
- HEIF output and resolution selection (12MP / 24MP / 48MP only when actually exposed by the active camera format).
- Live beauty preview and face-aware skin retouching.
- Natural, professional and beauty profiles with adjustable texture preservation.
- Film looks, custom LUT import and granular colour controls.
- Exposure/focus bracketing, night stacking and computational HDR.
- Depth-aware portrait tools, subject/background masks and post-capture depth edits.
- Histogram, zebra, focus peaking and focus loupe.
- Non-destructive editor, metadata viewer and local photo library.
- Device-specific capability matrix and physical-device test suite.

Every planned feature must be backed by a real implementation and a test or device-validation note. A visible control must not be presented as functional until it changes the capture or image pipeline.

## Device strategy

The first supported device is **iPhone 17 Pro Max**. The app must query the active camera and capture output at runtime. It must not assume that a feature, lens, resolution, RAW subtype or capture mode is available simply because another iPhone supports it.

The design leaves room for an iPhone 18-class capability profile later, but does not emulate a hardware variable aperture or claim access to Apple's private Photonic Engine, Deep Fusion, Smart HDR or Photographic Styles rendering algorithms.

## Architecture

- `AVFoundation`: camera authorization, capture session, camera devices, exposure, focus, white balance and still-photo capture.
- `SwiftUI`: native interface.
- `Photos`: add-only saving to the user's library.
- Future `Vision` / `Core ML`: face and subject analysis for optional retouching.
- Future `Core Image` / `Metal`: colour pipeline, selective image processing and performant live effects.

## Build

1. Open `GemPhotography.xcodeproj` in Xcode on macOS.
2. Select the `GemPhotography` scheme and an iPhone 17 Pro Max device.
3. Set a unique signing team in Signing & Capabilities.
4. Build and run on the physical iPhone. Camera hardware is not available in the iOS Simulator.

The initial project targets iOS 17.0 or later. Physical-device testing is required for lens availability, sensor formats, RAW, exposure ranges, thermals and real image quality.

## Open-source research reference

The public [HorizonCamera](https://github.com/Eabusham2/HorizonCamera) project was inspected for its AVFoundation architecture, explicit capability gating, RAW-resource safety, capture-state handling and device-test documentation. It is MIT-licensed. This repository is an independent implementation; source files have not been copied from HorizonCamera.

Other product references researched include Halide, Moment Pro Camera, ProCamera, Reeflex, Photon Camera, Obscura, Leica LUX, B612, Facetune, Focos, VSCO, Spectre and Camera+. Gem Photography will implement its own original capture and image-processing pipeline rather than reproduce proprietary source code or brand assets.

## Important technical boundaries

- Third-party iOS apps cannot simply call Apple's private stock-Camera computational pipeline as a drop-in service.
- "RAW" must mean a real RAW format reported by the active capture output. The app must never silently substitute JPEG or a different RAW subtype.
- Beauty processing must be optional, adjustable and non-destructive. The original capture must remain recoverable.
- Hardware aperture is not exposed as an arbitrary software control on iPhone 17 Pro Max.
- Unsupported capabilities must be hidden or disabled with an explanation, not represented by cosmetic controls.

## Project rule

**Photography only. Preserve originals. Capability-check everything. Never fake a feature.**
