# Midnight ASCII Ocean

A native macOS screen saver that turns a moving, three-dimensional ocean into ASCII art. Layers of slowly rolling waves, rendered in deep blue and teal, glow against a pure black sky.

![Midnight ASCII Ocean showing the clock and live battery indicator](docs/images/midnight-ascii-ocean.png)

## Features

- Local holiday schedules, individual toggles and an event timeline for Santa’s sleigh and New Year fireworks. [Preview both events](#seasonal-events).
- A real-time procedural 3D ocean rendered with ASCII characters and a midnight-inspired color palette.
- Calm, continuous motion at a target of 30 frames per second.
- Six color themes, six curated presets, and adjustable wave speed, character size, and brightness.
- A redesigned Settings interface with an animated live preview, palette swatches, and dedicated Appearance, Sky, Clock, Displays, Power, Effects and Events sections.
- Customizable digital clock with optional seconds and date, 24-hour or 12-hour (AM/PM) format, three type styles, three alignments, three colors, and adjustable size.
- Dynamic Sky follows the Mac’s local time or displays a fixed sunrise, daylight, sunset, or starry night, with ASCII celestial art and warm reflections on the waves.
- Optional live battery indicator showing charge level and charging status. On Macs without a detectable internal battery, the indicator stays hidden.
- Display-aware sizing for Retina and multiple connected monitors, with synchronized wave motion.
- Optional Dynamic Weather scenes based on a selected city, including clear skies, clouds, rain, fog, snow, and thunderstorms.
- A battery-aware frame rate and cached wave geometry to reduce rendering overhead.
- A native Options sheet plus a companion settings app for macOS versions where the legacy screen saver host has configuration issues.

<details>
<summary>Preview of the 12-hour clock and charging indicator</summary>

![A rendered example showing the 12-hour clock, battery gauge, and charging indicator](docs/images/charging-mode.png)

*Illustrative charging state.*

</details>

## Seasonal events

| Christmas · 18:00:09 | New Year · 00:00:01 |
| --- | --- |
| ![Santa and three reindeer flying above the waves](docs/images/christmas.png) | ![Gold and mint ASCII fireworks reflecting on the sea](docs/images/new-year.png) |

Open **Settings → Events**. Choose **Automatic**, check the holidays you want and click **Done**. Fresh installs start with both events enabled. Upgrades from earlier versions keep events off until you opt in. Choose **Off** to keep the regular ocean without losing individual selections.

| Event | Local schedule | What to look for |
| --- | --- | --- |
| Christmas | Dec 24 and 25, 18:00 until 06:00 the next morning | A sleigh, gifts and three running reindeer cross the sky in 18 seconds every four minutes. |
| New Year | Dec 31, 23:55 until Jan 1, 00:15 | Occasional launches, a midnight finale and progressively quieter bursts. The first firework opens at midnight. The water catches light from the sparks. |

The ocean runs normally between appearances. Schedules use the Mac's local clock even with a fixed sky, simulated sky time or different wave speed. Each screen joins the same point in the show, including after wake, with space reserved for the clock and moon. The saver must already be running to see an event. Events work offline and never wake the computer. **Effects → Reflections** also controls firework reflections.

Select an event and click **Play Event** for a 20-second rehearsal at any time, including when the schedule is off. New Year starts at 23:59:55 and crosses midnight five seconds in. Drag the timeline or pause **Live Preview** to inspect a frame. **Stop** restores the regular preview. Simulated dates never change the system clock or saved schedule.

To add an occasion, register an entry in `OceanEvent.catalog` in `Sources/OceanEvents.swift`. Use a stable ID, local Gregorian start date, optional year, duration, priority, preview offset and repeating cues. Cue times are seconds relative to the anchor and end times are exclusive. Negative starts support countdowns. The highest-priority active cue wins, with catalog order breaking ties. Reuse an existing animation or extend `FestivalArt` and its renderer. Add calendar boundary and image tests for each new rule.

## Dynamic Weather

The ocean responds to the current weather in a city you choose. Clear skies have a sparse star field and a crescent moon at night, clouds form layered ASCII bands, and rain and snow move through the scene. Fog drifts above the horizon and strong winds make the ocean more turbulent. The time, battery indicator, and weather information remain centered.

| Clear night | Rain |
| --- | --- |
| ![Clear night with ASCII stars and a crescent moon](docs/images/weather-clear.png) | ![Rain with ASCII cloud banks and falling droplets](docs/images/weather-rain.png) |

<details>
<summary>More weather scenes</summary>

| Cloudy | Fog |
| --- | --- |
| ![Cloudy sky](docs/images/weather-cloudy.png) | ![Fog over the waves](docs/images/weather-fog.png) |
| **Snow** | **Thunderstorm** |
| ![Snow falling over the ocean](docs/images/weather-snow.png) | ![Thunderstorm with larger waves](docs/images/weather-storm.png) |

</details>

*The screenshots illustrate sample weather conditions and battery states.*

### Enable weather

1. Open the companion **Midnight ASCII Ocean Settings** application (or the native Options sheet).
2. Open **Sky**, enable **Dynamic Weather**, search for your city, then choose the matching result.
3. Select **Done**. The active screen saver refreshes its weather roughly every 15 minutes and adapts the scene.

Weather is off by default. You can also choose a fixed ASCII atmosphere (including rain or snow) that works offline. The saver uses only the city you explicitly select; it does not access Location Services. City searches and forecast coordinates are sent to [Open-Meteo](https://open-meteo.com/) when weather is enabled. A recent forecast is cached for up to two hours so transient connection failures do not interrupt the animation. If weather data become unavailable, the calm ocean continues without weather effects.

Weather data are provided by [Open-Meteo](https://open-meteo.com/) under the [CC BY 4.0 data license](https://open-meteo.com/en/license). The hosted free API is for non-commercial use; commercial deployments must follow the provider's API terms.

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

### Software updates

Open **Updates…** in the Settings title bar to see the installed user screen saver and Settings versions. **Check for Updates…** contacts GitHub and asks before installation. Starting with 2.1.0, you can enable **Automatically install stable updates** to check on launch and hourly while Settings is open, once 24 hours have elapsed since the last successful check. Failed checks retry the next hour. The screen saver itself makes no update requests. Install 2.1.0 manually first if using an older version.

The updater requires both bundles in writable locations (user screen saver and Settings in Applications). It verifies the arm64 ZIP against GitHub's SHA-256 asset digest and checks both bundle IDs, versions and ad hoc signatures. This relies on GitHub and repository access controls for publisher trust. Reopen Settings after updating. A running saver loads the new code when its host reloads it. Preferences are stored separately.

## Customize

Choose **Options** beside Midnight ASCII Ocean in System Settings, or launch **Midnight ASCII Ocean Settings** from Applications. The five sections group appearance, sky and weather, clock and battery, connected displays, and power preferences. The live preview uses the same animated renderer as the screen saver at 15 FPS; any edits appear immediately. Use **Pause** to hold the waves and clock while adjusting options, **Done** to save, or **Cancel** to discard your edits.

### Color themes

| Midnight | Moonlight |
| --- | --- |
| ![Deep blue and teal Midnight palette](docs/images/theme-midnight.png) | ![Silvery blue Moonlight palette](docs/images/theme-moonlight.png) |
| **Aurora** | **Deep Ocean** |
| ![Mint and turquoise Aurora palette](docs/images/theme-aurora.png) | ![Rich blue Deep Ocean palette](docs/images/theme-deep-ocean.png) |
| **Deep Purple** | **Monochrome** |
| ![Violet Deep Purple palette](docs/images/theme-deep-purple.png) | ![Grayscale Monochrome palette](docs/images/theme-monochrome.png) |

### Presets

Choose Classic Midnight, Calm Night, Rainy Ocean, Aurora, Moonlight, or Deep Ocean to apply a coordinated palette, motion, character density, brightness, and fixed atmosphere. Presets switch to an offline scene while preserving your selected weather city and existing clock, battery, display, and energy settings. You can re-enable Dynamic Weather in the Sky section, or customize any individual option.

### Preview any time of day

Use **Preview weather** to try offline conditions without saving them. Select **Use settings** to restore the configured weather independently of time. Rain and storms create sparse ASCII rings where drops meet the sea. Passing clouds dim the moon and its reflection together.

Open **Effects** to adjust rain density, crest foam and reflections in Live Preview. **Reset Effects** restores just these three sliders. Rain also controls drop impacts. Choose Rain or Thunderstorm in Preview weather to compare wind-driven clouds and ripples. Foam appears on steep, wind-exposed crests and fades with the waves. The Reflections slider adjusts highlights from the sun, moon, or the fixed light in Classic sky. Each control ranges from 0% to 150% and starts at 100%.

Drag **Sky time** below Live Preview to try 00:00–23:59, even with a fixed sky selected. The orange simulation label shows local time and day period. The draft clock follows the slider. **Now** clears the time override and returns to the configured sky. The simulated time stays out of saved settings, system time, and weather requests. While paused, moving the slider redraws just the selected instant. Covering or minimizing the window stops the animation timer until the preview becomes visible again.

### Displays

Under **Displays → Show status**, choose **All displays** (the default), **Main display only**, or a named screen. The clock, date, battery, and weather text move together. Waves and atmospheric effects continue on every screen. The selected display is remembered by its display UUID. If it is disconnected, the main screen takes over until it returns. The Settings preview always shows the status layout.

### Dynamic Sky

Open the **Sky** section and choose **Automatic (local time)** to follow a stylized 24-hour cycle using the Mac’s local timezone. Sunrise and sunset introduce gold ASCII sunlight and reflections, daylight brightens the ocean, and night adds a crescent moon and twinkling stars. Clouds, fog, rain, and snow from the selected atmosphere or Dynamic Weather remain visible and reduce celestial brightness. Automatic sky works offline and does not require Location Services. Fixed sky modes let you preview or keep a favorite time of day. **Classic sky** preserves the original scene.

The sun and moon share their colors and positions with the water renderer. Each ASCII character catches light according to the tilt of its wave and the viewing angle. Warm sunlight and cool moonlight blend with the selected ocean palette as the crests move. Cloud cover softens the highlights, and Monochrome keeps them neutral.

![Moonlight on ASCII waves](docs/images/reflection-night.png)

| Sunrise | Daylight |
| --- | --- |
| ![ASCII sunrise and warm reflection](docs/images/sky-sunrise.png) | ![ASCII daylight scene](docs/images/sky-daylight.png) |
| **Sunset** | **Starry night** |
| ![ASCII sunset and warm reflection](docs/images/sky-sunset.png) | ![ASCII crescent moon and stars](docs/images/sky-night.png) |

### Customizable Clock

Open **Clock** to select Terminal (monospace), Minimal (light system type), or Classic (serif), align the clock to the left, center, or right, adjust the size from 65% to 145%, choose a theme-matched or neutral color, and show or hide seconds and the localized date. Battery and live weather details follow the selected alignment. All changes appear immediately in Live Preview.

![Sunset with an Aurora palette, white Minimal clock, and localized date](docs/images/custom-clock.png)

### Settings reference

| Setting | Description |
| --- | --- |
| Color theme | Select one of six palettes for the waves, weather artwork, clock, and battery indicator. |
| Preset | Apply a coordinated appearance and motion profile. |
| Atmosphere | Choose Classic, Clear Night, Cloudy, Fog, Rain, Snow, or Thunderstorm when Dynamic Weather is disabled. |
| Wave speed | Control the pace of the moving ocean. |
| Character size | Adjust the scale and density of ASCII characters. |
| Brightness | Change the intensity of the wave and status colors. |
| Dynamic Sky | Follow local time, or choose a fixed sky scene. |
| Show clock | Toggle the clock, time format, seconds, date, position, style, color, and size. |
| Show battery status | Toggle the battery gauge, percentage, and charging state. |
| Show status | Choose all displays, the main display, or a specific connected display. |
| Synchronize wave motion across displays | Keep the ocean and weather animation on the same monotonic clock when displays have different sizes or start at different times. |
| Reduce frame rate on battery or in Low Power Mode | Ease between 30 and 20 FPS over five seconds when power changes. Wave speed stays constant. |
| Dynamic Weather | Choose a city and enable or disable weather-driven ASCII graphics. |
| Restore Defaults | Reset all settings to their original defaults. |

The companion app is especially helpful when macOS's built-in screen saver Options sheet fails to open or apply changes.

## Build from source

The project uses Swift, AppKit, ScreenSaver, Core Text, Core Graphics, and IOKit. It has no third-party runtime dependencies. The original ocean works offline. Dynamic Weather uses the network only when enabled.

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
  OceanRenderer.swift           # Cached perspective geometry, ASCII rendering, clock, battery
  Weather.swift                 # Weather API, location and forecast cache
  OceanEvents.swift             # Local festival calendar, sleigh, fireworks and wave reflections
  WeatherArtwork.swift          # Deterministic ASCII sky and weather effects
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
git tag -a v2.0.0 -m "Version 2.0.0"
git push origin v2.0.0
```

The workflow uses the tag to set the version in both bundles, builds for Apple Silicon, verifies the code signatures, renders a preview, and publishes the ZIP and `SHA256SUMS.txt` with generated release notes. Tags such as `v2.0.0-rc.1` are published as prereleases.

To test a build without publishing a release, open the **Build and release** workflow on the Actions tab and select **Run workflow** with publishing disabled (the default). If a tagged release needs to be retried using the current workflow, enter the existing version tag and enable **Publish or verify the release**. It checks out that tag, runs the same build and verification, and publishes the release if it does not exist. If it is already published, its existing download and checksum are verified. The default build uses the standard macOS Intel runner to cross-compile the Apple Silicon bundles, avoiding the constrained arm64 runner pool. Both release executables are checked for arm64 architecture and valid code signatures; renderer tests execute natively on the build host. For native Apple Silicon testing, select `macos-26` when dispatching the workflow manually. GitHub may still delay or cancel jobs when hosted runner capacity is exhausted.

## Verification

The renderer can be exercised without running a lock-screen session:

```sh
mkdir -p build
xcrun swiftc -O Sources/Weather.swift Sources/OceanEvents.swift Sources/WeatherArtwork.swift Sources/OceanRenderer.swift Tests/RenderPreview.swift \
  -framework AppKit -framework CoreText -framework IOKit \
  -o build/render-preview
build/render-preview build/preview.png 1512 982 1 1 clock 24h actual
```

The battery argument can also be `charging`, `connected`, or `none`. Pass `12h` instead of `24h` for AM/PM. Add a final weather argument such as `clear`, `cloudy`, `fog`, `rain`, `snow`, or `storm` to render an illustrative weather scene.

Optionally follow the weather argument with a theme (`midnight`, `moonlight`, `aurora`, `deepOcean`, `deepPurple`, or `monochrome`) and an offline atmosphere (`classic`, `clearNight`, `cloudy`, `fog`, `rain`, `snow`, or `storm`). Use `none` for the weather argument when rendering a fixed atmosphere. Follow the atmosphere argument with a sky mode (`classic`, `automatic`, `dawn`, `day`, `dusk`, or `night`), then optional clock position, style, date, seconds, size, and color. For example, the following renders a white minimal clock at sunset:

```sh
build/render-preview build/sunset.png 1512 982 1 1 clock 24h charging none midnight classic dusk right minimal date minutes 1.25 white
```

The deterministic weather and synchronization check also validates settings migration, themes, presets, dynamic sky, and clock customization:

```sh
xcrun swiftc -O Sources/Weather.swift Sources/OceanEvents.swift Sources/WeatherArtwork.swift Sources/OceanRenderer.swift Tests/WeatherAndSyncTest.swift \
  -framework AppKit -framework CoreText -framework IOKit \
  -o build/weather-sync-test
build/weather-sync-test
```

Run `build/weather-sync-test --live` to additionally test city lookup and the live forecast API.

`Tests/BundleSmokeTest.m` additionally checks the screen saver bundle, animation lifecycle, settings controls, live preview, preset selection, resizing, and full-size views across connected displays. It temporarily changes screen saver options and restores the original values. To run it after building the bundle:

```sh
xcrun clang -fobjc-arc -O2 -framework AppKit -framework ScreenSaver \
  Tests/BundleSmokeTest.m -o build/bundle-test
build/bundle-test "$PWD/build/Midnight ASCII Ocean.saver" "$PWD/build"
```

### Preview and performance checks

Run the preview lifecycle test in a macOS desktop session. It drives AppKit visibility notifications and checks that the preview stops, resumes and supports time scrubbing while paused.

```sh
xcrun swiftc -O Sources/{Weather,OceanEvents,WeatherArtwork,OceanRenderer,OceanPreferences}.swift Tests/PreviewLifecycleTest.swift \
  -framework AppKit -framework ScreenSaver -framework CoreText -framework IOKit -o build/preview-test
build/preview-test
```

For a repeatable offscreen comparison, run the benchmark with one or two connected displays. It samples the display dimensions and backing scales, warms up for 30 frames, and reports mean and p95 render time for 150 more frames at a target of 30 FPS. This measures CPU-side rendering and excludes window compositing.

```sh
xcrun swiftc -O Sources/{Weather,OceanEvents,WeatherArtwork,OceanRenderer}.swift Tests/RendererBenchmark.swift \
  -framework AppKit -framework CoreText -framework IOKit -o build/renderer-benchmark
/usr/bin/time -l build/renderer-benchmark 1
/usr/bin/time -l build/renderer-benchmark 2
build/renderer-benchmark 1 --rain
build/renderer-benchmark 2 --storm
```

Benchmark seasonal artwork with `build/renderer-benchmark 2 --fireworks` or `build/renderer-benchmark 2 --christmas`. To render a holiday frame without changing the Mac's clock, set `OCEAN_PREVIEW_EVENT=christmas` or `OCEAN_PREVIEW_EVENT=new-year` and `OCEAN_PREVIEW_SECOND=6.2` when running the render-preview test utility.

## Uninstall

Select another screen saver in System Settings, then remove `Midnight ASCII Ocean.saver` from `~/Library/Screen Savers/` and the companion app from your Applications folder. To remove saved companion settings as well, delete the project's folder in `~/Library/Application Support/`.

## Feedback

Ideas, compatibility reports, and bug reports are welcome in [GitHub Issues](https://github.com/thg1rb/midnight-ascii-ocean/issues). For display or configuration issues, please include the macOS version, Mac model, and display setup.

## License

[MIT License](LICENSE)
