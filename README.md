# Fun Monke

A small original Gorilla-Tag-inspired VR playground for standalone Meta Quest headsets. It uses Godot 4.7.2 and OpenXR.

## Prototype features

- Tracked left and right VR hands with simple animated-ready hand/arm visuals.
- Hand-push locomotion: press a palm against the floor, a tree trunk, or a wall and push away to move.
- A low-poly parkour space with climbable tree trunks, elevated steps, a high bridge, and bounce pads.
- 72/90 Hz-oriented physics settings and the Godot OpenGL compatibility renderer for Android XR.

This is an original prototype. It does not include Gorilla Tag's proprietary assets, code, branding, or multiplayer services.

## Build

The GitHub Actions workflow builds a debug-signed, arm64 Quest APK on pushes to `main`.

1. Open the repository's **Actions** tab.
2. Open **Build Quest APK**.
3. Download the `FunMonke-Quest-APK` artifact from the completed run.
4. Install the APK on a Quest headset with SideQuest or Android Debug Bridge.

The app requests OpenXR and targets Quest 2, Quest 3, and Quest Pro. It has not been device-tested yet; the first successful build should still be smoke-tested in-headset.
