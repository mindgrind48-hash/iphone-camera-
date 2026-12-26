# Gem Photography — iPhone 17 Pro Max device test plan

This checklist is for testing the unsigned CI build on a physical iPhone 17 Pro Max. A green GitHub build proves compilation and packaging; it does **not** prove camera output quality, smooth preview, correct Live Photo pairing or sustained thermal behaviour.

## Before installing

- Sign the unsigned IPA with Sideloadly or another trusted signing workflow.
- Install on the iPhone 17 Pro Max and grant Camera, Photos read and Photos add permissions when requested.
- Confirm the app opens and that the first camera preview appears. The native AVFoundation preview should remain visible if the processed Metal preview has not produced a frame yet.

## Live viewfinder and Studio

- Check rear and front camera previews. Switch between rear physical lenses and verify that the viewfinder does not remain black.
- Open Photography Studio. Confirm its small preview shows the same live scene as the main camera.
- Change the look, look intensity, exposure, highlights, shadows, contrast, saturation, temperature, tint, vibrance, sharpness, vignette and grain. Confirm the Studio preview changes while the controls move.
- Import a standard 3D `.cube` LUT using the supported 0–1 domain and 2–64 cube dimension. Confirm the live preview changes; then capture a still and compare its saved edit.
- Check the reported Metal-rendered FPS and dropped-frame count. Note values in bright and low light; do not assume a target FPS until tested on-device.

## Skin and portrait effects

- Enable skin smoothing and blemish softening with one face centered, then off-center and moving. Check that the face mask tracks the face after the next Vision refresh.
- Repeat with the front camera, rear camera, and after switching physical lenses. Check the mask does not remain stuck to the previous face position or camera.
- Inspect eyes, eyebrows and lips for unwanted softening. Inspect hairline, facial hair and clothing for mask spill. Record examples where the face-landmark approximation fails.
- Confirm background blur is labelled and treated as post-capture, not a live viewfinder effect.

## Capture and original preservation

- Capture HEIF and JPEG stills. Confirm they appear in the Photos library and open in the in-app gallery.
- Where the active camera exposes them, capture Bayer RAW, Apple ProRAW and RAW + HEIF. Confirm the DNG/ProRAW original is saved separately from any rendered companion.
- Enable Live Photo in a supported non-RAW format. Capture a photo and confirm it appears as a paired Live Photo in the Photos app.
- Test timer and burst capture, manual ISO/shutter, manual focus, white balance, EV compensation, exposure lock and tap-to-focus.
- Confirm the live luminance histogram and highlight-clipping indicator react to bright and dark scenes.

## Stability and thermal checks

- Use the camera continuously for 5, 10 and 15 minutes. Watch for preview stalls, frame-drop growth, memory pressure, excessive heat or capture failures.
- Background and foreground the app, rotate the phone, switch cameras and lenses repeatedly, and resume capture.
- Take comparable photos with Apple Camera and Gem Photography under the same lighting. Compare detail, colour, exposure, noise, skin-mask quality and metadata.

## Record a failure report

For any failure, record the iOS version, active camera/lens, capture format, lighting, selected look/beauty settings, FPS/drop count, exact steps to reproduce and whether the original photo was still saved. Include screenshots or sample images when safe to share.

## Features not to expect from this app

Gem Photography does not change the iPhone 17 Pro Max's physical aperture, add a front display flash, reproduce Apple's private Photonic Engine / Deep Fusion / Smart HDR algorithms, or expose Apple's proprietary Photographic Styles engine. These are hardware or private system capabilities, not software toggles available to a third-party app.
