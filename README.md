# PROJECT: ADAM (Stage 1 - Planet + Camera)

Offline Godot 4.3 project for Android (no internet permission).

## Included
- Spherical planet (30 km radius; main continent calibrated to ~600 km², plus six outer islands)
- Cubed-sphere terrain with biome vertex colors (ocean, shore, meadow, forest, mountain rock, snow peaks)
- Touch/mouse God Camera (1-finger orbit, 2-finger pinch zoom from orbit down to surface)
- Day/Night sun cycle & procedural sky
- Graphics presets: LOW / MEDIUM / HIGH
- GitHub Actions workflow (`.github/workflows/android_build.yml`) to build APK in the cloud with no PC

## No-PC Build via GitHub Actions
1. Create a GitHub repository (`adam-game`).
2. Upload all files inside this folder (including `.github/workflows/android_build.yml`).
3. Open the **Actions** tab on GitHub, wait for **Build ADAM Android APK** to finish.
4. Download `adam-stage1-apk` artifact, unzip, and install on your Android phone.
