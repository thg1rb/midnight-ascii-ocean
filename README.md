# Midnight ASCII Ocean

A native macOS screen saver that turns a moving, three-dimensional ocean into ASCII art. Layers of slowly rolling waves, rendered in deep blue and teal, glow against a pure black sky.

![Midnight ASCII Ocean showing the clock and live battery indicator](docs/images/midnight-ascii-ocean.png)

## Features

- A real-time procedural 3D ocean rendered with ASCII characters and a midnight-inspired color palette.
- Calm, continuous motion at a target of 30 frames per second.
- Adjustable wave speed, character size, and brightness.
- Optional digital clock with seconds, in 24-hour or 12-hour (AM/PM) format.
- Optional live battery indicator showing charge level and charging status. On Macs without a detectable internal battery, the indicator stays hidden.
- Display-aware sizing for Retina and multiple connected monitors.
- A native Options sheet plus a companion settings app for macOS versions where the legacy screen saver host has configuration issues.

<details>
<summary>Preview of the 12-hour clock and charging indicator</summary>

![A rendered example showing the 12-hour clock, battery gauge, and charging indicator](docs/images/charging-mode.png)

*Illustrative charging state.*

</details>

## Requirements

- An Apple Silicon Mac (M-series processor).
- The binaries target macOS 14 or later. The screen saver has been tested on macOS 27.0.1 with an Apple M2 Pro and two connected displays.

Intel Macs are currently outside the supported build target.

## Installation

1. Download the latest macOS ZIP from the [Releases page](https://github.com/thg1rb/midnight-ascii-ocean/releases/latest).
2. Extract the ZIP in Finder. It contains:
   - `Midnight ASCII Ocean.saver`
   - `Midnight ASCII Ocean Settings.app`
3. Open the `.saver` file to let macOS install it, or copy it manually to `~/Library/Screen Savers/`. In Finder, select **Go → Go to Folder…** to open this directory.
4. Move the companion Settings app into your Applications folder (or `~/Applications/` for your account).
5. Open **System Settings → Wallpaper → Screen Saver**, select **Custom**, and find **Midnight ASCII Ocean** in **Other**. Set your preferred idle time and select **Done**.

On older macOS versions, search System Settings for **Screen Saver**. For automatic activation, the screen saver idle time should be shorter than the display sleep time.

The release is signed ad hoc and is not notarized by Apple. The release includes a SHA-256 checksum to verify the downloaded ZIP. If macOS blocks the downloaded software, review Apple's [guidance on opening downloaded apps](https://support.apple.com/en-us/102445). Alternatively, build the screen saver locally from the source code.

## Customize

Choose **Options** beside Midnight ASCII Ocean in System Settings, or launch **Midnight ASCII Ocean Settings** from Applications.

| Setting | Description |
| --- | --- |
| Wave speed | Control the pace of the moving ocean. |
| Character size | Adjust the scale and density of ASCII characters. |
| Brightness | Change the intensity of the wave and status colors. |
| Show clock | Toggle the digital clock and choose 12- or 24-hour time. |
| Show battery status | Toggle the battery gauge, percentage, and charging state. |
| Restore Defaults | Reset the options to the original preset. |

Select **Done** to save the settings. The companion app is especially helpful when macOS's built-in screen saver Options sheet fails to open or apply changes.

## Build from source

The project uses Swift, AppKit, ScreenSaver, Core Text, Core Graphics, and IOKit. It has no third-party runtime dependencies and does not require a network connection while running.

Install Xcode (or compatible Apple command-line developer tools), then run:

```sh
git clone https://github.com/thg1rb/midnight-ascii-ocean.git
cd midnight-ascii-ocean
./build.sh
./build-settings.sh
```

The scripts compile and ad-hoc sign the Apple Silicon bundles in `build/`. Install these bundles using the same steps listed above. The installed screen saver reads its preferences per user. The companion app also stores settings at `~/Library/Application Support/Midnight ASCII Ocean/settings.json`.

## Project structure

```
Sources/
  OceanRenderer.swift           # Perspective projection, ASCII rendering, clock, battery
  MidnightASCIIOceanView.swift  # Native ScreenSaverView lifecycle and display sizing
  OceanPreferences.swift        # Settings persistence and native controls
  SettingsApp.swift             # Companion settings application
Resources/                      # Screen saver thumbnail
Tests/                          # Rendering and integration checks
build.sh                        # Build the screen saver bundle
build-settings.sh               # Build the companion application
```

## Releasing

[GitHub Actions](https://github.com/thg1rb/midnight-ascii-ocean/actions/workflows/release.yml) builds and publishes a release when a version tag is pushed to GitHub.

For example, after committing the changes for the next version:

```sh
git tag -a v1.3.0 -m "Version 1.3.0"
git push origin v1.3.0
```

The workflow uses the tag to set the version in both bundles, builds for Apple Silicon, verifies the code signatures, renders a preview, and publishes the ZIP and `SHA256SUMS.txt` with generated release notes. Tags such as `v1.3.0-rc.1` are published as prereleases.

To test a build without publishing a release, open the **Build and release** workflow on the Actions tab and select **Run workflow**.

## Verification

The renderer can be exercised without running a lock-screen session:

```sh
mkdir -p build
xcrun swiftc -O Sources/OceanRenderer.swift Tests/RenderPreview.swift \
  -framework AppKit -framework CoreText -framework IOKit \
  -o build/render-preview
build/render-preview build/preview.png 1512 982 1 1 clock 24h actual
```

The last argument can also be `charging`, `connected`, or `none` to preview the corresponding battery state. Pass `12h` instead of `24h` for AM/PM.

`Tests/BundleSmokeTest.m` additionally checks the screen saver bundle, animation lifecycle, settings controls, resizing, and full-size views across connected displays. It temporarily changes screen saver options and restores the original values. To run it after building the bundle:

```sh
xcrun clang -fobjc-arc -O2 -framework AppKit -framework ScreenSaver \
  Tests/BundleSmokeTest.m -o build/bundle-test
build/bundle-test "$PWD/build/Midnight ASCII Ocean.saver" "$PWD/build"
```

## Uninstall

Select another screen saver in System Settings, then remove `Midnight ASCII Ocean.saver` from `~/Library/Screen Savers/` and the companion app from your Applications folder. To remove saved companion settings as well, delete the project's folder in `~/Library/Application Support/`.

## Feedback

Ideas, compatibility reports, and bug reports are welcome in [GitHub Issues](https://github.com/thg1rb/midnight-ascii-ocean/issues). For display or configuration issues, please include the macOS version, Mac model, and display setup.

## License

[MIT License](LICENSE)
