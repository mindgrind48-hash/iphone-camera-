# Gem Photography — Native Camera Rebuild

This is a separate iOS application target. It does not replace or modify the existing GemPhotography Xcode project, its app bundle identifier, or the main branch.

## Design direction

The camera screen follows the native iPhone Camera interaction pattern: a camera-first viewfinder, small top controls, a minimal zoom selector, a Photo / Portrait / Video mode strip, and a centred shutter control. Pro controls are in a compact sheet rather than covering the viewfinder with a custom editing canvas.

The preview is an AVCaptureVideoPreviewLayer connected to the same AVCaptureSession used by AVCapturePhotoOutput. The app does not draw a separately rotated camera feed over the native preview. AVCaptureDevice.RotationCoordinator provides separate preview and capture angles; the app applies those to the corresponding connections. The preview uses the selected output aspect ratio to keep framing consistent with the saved crop.

## Implemented in the first native rebuild

- Real AVFoundation back/front camera session using the iPhone's available virtual camera devices.
- Native preview-layer viewfinder; tap-to-focus and expose.
- RotationCoordinator-driven preview and photo/video connection rotation; mirrored front preview and optional mirrored front-photo capture.
- Hardware zoom controls filtered by the currently active device's real zoom range.
- HEIF, JPEG, Bayer RAW, Apple ProRAW and RAW + HEIF where the active camera/output reports support.
- Available native capture dimensions and aspect ratio crops for processed stills; the RAW original is saved separately.
- Live Photo capture when the output supports it and microphone permission is granted.
- Portrait capture requests include depth and portrait-effects matte data when supported by the active camera/output.
- Flash Off / Auto / On when the selected camera exposes a flash.
- Manual exposure compensation, ISO, shutter, focus position and white balance.
- Grid, level indicator, luminance histogram, photo timer, preserved camera settings and reset.
- 4K video recording through AVCaptureMovieFileOutput when supported by the active capture device/session.
- Photos picker entry point and recent-capture thumbnail.
- Local Vision/Core Image still-photo effects: face-contour Soft Skin, texture-preservation control, blemish softening, Glow, Film grain, and colour looks. When enabled, the app saves the unmodified processed original and a separately processed copy.

## Hardware truth for iPhone 17 Pro Max

The interface intentionally shows the device's measured fixed aperture (ƒ/1.78 on the Main camera) instead of exposing a fake variable-aperture slider. The iPhone 18 Pro's physical variable-aperture Main camera is hardware-specific. The app queries the active camera and only exposes RAW/ProRAW, depth, flash, zoom and photo dimensions that AVFoundation reports as supported.

## Not claimed as stock Camera parity

The app cannot call Apple's private Photonic Engine, Deep Fusion, Smart HDR, stock Night mode, proprietary Photographic Styles 3 processing, Apple Reference Image sensor-signing pipeline or the iPhone 18 Pro's physical variable-aperture mechanism as public third-party APIs. The first rebuild uses public AVFoundation capabilities and does not simulate these as hardware controls.

Cinematic mode, panorama stitching, computational Night mode, Apple Log video capture, ProRes recording, smart subject tracking, front-screen Retina flash and production-grade semantic portrait segmentation are not part of this first compiling foundation yet. They should be added only with their own real capture/processing implementations and device tests, not as decorative toggles.

## Build

Open GemPhotographyNative.xcodeproj in Xcode 26.6 or build in GitHub Actions using .github/workflows/native-camera-build.yml.

The GitHub workflow builds an unsigned iOS app and packages an IPA. Sign it with Sideloadly or another trusted signing method before installing on a physical iPhone.
