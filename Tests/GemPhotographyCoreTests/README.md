# Gem Photography test plan

The first test increment covers:
- Capture-mode capability filtering (Bayer RAW and ProRAW are never offered without matching formats).
- Resolution selection based on the active camera's actual supported dimensions.
- Image-processing parameter clamping and preset determinism.
- Capture-resource policy: RAW originals must remain untouched when edited output is generated.

Physical-device validation remains necessary for actual sensor output, focus, exposure, white balance, depth delivery, lens switching, HEIF/RAW support, thermal behaviour and final image quality.

The repository's CI workflow currently performs an unsigned iPhoneOS build and packages the IPA. The next increment adds automated Swift tests alongside that device build.
