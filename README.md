> **Original inspiration — full credit to [@polamjag](https://x.com/polamjag).**
>
> This English SwiftUI re-creation was inspired by the HDD haptics app shared in [@polamjag's original post on X](https://x.com/polamjag/status/2120508991025582255). Thank you for sharing the original idea and work.

# HDD Seek

HDD Seek makes your iPhone feel like a mechanical hard drive. Feel the occasional tap of an idle drive or the rapid chatter of a busy one, and turn on recorded drive clicks to hear each seek. Built with **Swift 6.4 and SwiftUI** using Apple's Core Haptics framework. No third-party dependencies, runtime network calls, or permissions.

## Screenshots

<p>
  <img src="docs/screenshots/ready.png" width="300" alt="HDD Seek ready to start, with automatic variation on, vibration at 100%, and seek sounds off.">
  <img src="docs/screenshots/seeking.png" width="300" alt="HDD Seek playing, with manual access frequency near Busy, vibration at 65%, seek sounds on, and a Stop button.">
</p>

*SwiftUI previews at iPhone Air size. The first shows the default controls. The second shows a busy drive with seek sounds enabled.*

## Run on your iPhone Air

1. Open **HDDHaptic.xcodeproj** in Xcode with the Swift 6.4 toolchain (verified with Xcode 27.2 / Swift 6.4.2).
2. Select the **HDDHaptic** target, open **Signing & Capabilities**, and choose your development team. Change the bundle identifier if your team needs a unique one.
3. Connect your iPhone Air, select it as the run destination, and press **Run** (⌘R). The minimum deployment target is iOS 26.0.
4. Tap **Start** and hold the phone to feel the seeks.

The simulator displays the interface but has no Taptic Engine. Pressing Start there explains that a physical iPhone is required.

## Controls

- **Vary automatically:** smoothly alternates between idle, normal reads, and busy bursts.
- **Access frequency:** moves from occasional seeks to rapid chatter. Adjusting it switches to manual mode. Switching automatic variation on or off preserves the currently displayed value.
- **Vibration strength:** scales the haptics from 0–100%. Zero mutes vibrations immediately.
- **HDD seek sounds:** off by default. Adds recordings of a real vintage hard drive, synchronized with the vibration pattern. Toggle it during playback without restarting; switching it off immediately mutes queued audio. Use the device volume to adjust sound independently of vibration strength. Sound can keep playing with vibration strength at zero.
- **Start / Stop:** starts or stops the session. Leaving the app, locking the phone, or receiving an interruption stops playback. Returning to the app never restarts it automatically.

The design follows the reference: a black background, blue drive symbol and controls, dark status card, and a green automatic toggle. The screen is fixed, with no scrolling or bounce. It measures the available safe area and selects a spacious, compact, or minimal layout to fit the content. Portrait fills the available height: the header sits at the top inset, the playback section at the bottom inset, and spare height is shared between the drive card and the gaps between sections. Card growth is capped so tall screens keep balanced proportions. Smaller layouts reduce spacing, turn the drive card into a horizontal status row, and omit secondary descriptions before sacrificing control space. Landscape places the drive and controls in two columns; wider windows cap the content width. Native text sizing, VoiceOver labels, and Reduce Motion are supported.

## How it feels

Randomly spaced head movements combine a brief low-sharpness movement with a crisp landing and smaller correction taps. Higher access frequency increases both seek rate and chatter. Patterns are scheduled in short windows against the Core Haptics clock, with a small look-ahead to keep timing independent of display refresh.

Haptic continuous and transient events approximate mechanical HDD seeking. When seek sounds are enabled, each impact also plays a short recorded head click on the same Core Haptics timeline. Three bundled PCM samples provide variation; they are extracted from Crinkem's CC0 recording [Vintage Hard Drive Read and Idle](https://freesound.org/people/Crinkem/sounds/493891/). See [audio source, license, and preparation details](HDDHaptic/Audio/README.md).

The seek recordings retain low-mid body with a small boost around 650 Hz, a steep 2.2 kHz treble roll-off, and a softer attack for a duller mechanical sound.

Audio is muted by default and resources load only when first enabled. The engine allows audio from startup so the live toggle does not interrupt vibrations. Both outputs stop together on Stop, backgrounding, or interruption; custom audio resources are re-registered after an engine reset. The actuator itself may be faintly audible even with seek sounds off. Final sound and tactile tuning needs a physical iPhone Air.

## Verification

```sh
swift test
xcodebuild -project HDDHaptic.xcodeproj -scheme HDDHaptic \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/HDDHapticBuild CODE_SIGNING_ALLOWED=NO build
```

The 25 portable Swift Testing tests cover pattern bounds and ordering, idle/busy density, normalized inputs, strength scaling, automatic workload variation, asynchronous startup, cancellation, stale callbacks, resets, playback failures, and session cleanup. Audio coverage includes default-off behavior, changes during startup, live toggling at zero vibration strength, recovery after errors, and restoring the sound preference after a reset. An injected backend and manually advanced scheduler make lifecycle tests independent of timers and hardware. The package tests the same core Swift source used by the iOS target. Run these tests with `swift test`; the app's Xcode scheme does not contain a test target.

For this audio change, all 25 tests passed, and the audio assets passed PCM format, duration, amplitude, and fade checks. A standard iOS build still fails in the existing `AppIcon.icon` export step in this environment. A Debug iOS build with that icon excluded through build-command overrides succeeded, including audio-resource packaging. No project icon setting was changed. Actual playback requires an iPhone and has not been auditioned here.

For the fixed-layout change, all 25 tests passed again, and the Debug iOS code build succeeded with the same icon exclusion. After correcting the excessive outer margins, the iOS code build passed again and offscreen renders rechecked narrow, small, Air, mini, and large phone-sized areas, two landscape sizes, larger text, and an error state. These renders approximate iOS font/control metrics on macOS; they are layout checks, not iOS simulator screenshots. The SwiftUI previews include small and large iPhones, the Air, landscape, and accessibility text. CoreSimulator is unavailable in this environment, and the unchanged icon export still blocks the full build, so final iOS visual validation remains a device/Xcode preview check.

See [CODE_REVIEW.md](CODE_REVIEW.md) for the engineering review, changes, remaining limitations, and verification details. Startup is asynchronous and exposes a cancellable Starting state. Pattern generation accepts windows up to 60 seconds; longer playback is streamed as short windows.

## Source map

| File | Purpose |
| --- | --- |
| `HDDHaptic/Views/SeekView.swift` | SwiftUI interface and scene lifecycle |
| `HDDHaptic/Core/SeekSession.swift` | Observable session state, validated control changes, scheduling, and lifecycle |
| `HDDHaptic/Core/HapticPlayback.swift` | Injectable hardware boundary and normalized input policy |
| `HDDHaptic/Haptics/HDDHapticEngine.swift` | Core Haptics resources, asynchronous engine startup, and live player parameters |
| `HDDHaptic/Audio` | Three bundled vintage HDD seek recordings and source/license information |
| `Scripts/PrepareSeekSounds.py` | Reproduces the edited PCM clips from the documented source recording |
| `HDDHaptic/Core/SeekPattern.swift` | Randomized mechanical seek patterns |
| `HDDHaptic/Core/AutomaticWorkload.swift` | Smooth automatic workload changes |
| `Tests/HDDHapticCoreTests/SeekPatternTests.swift` | Portable pattern and workload tests |
| `Tests/HDDHapticCoreTests/SeekSessionTests.swift` | Portable session and lifecycle regression tests |
| `HDDHaptic/AppIcon.icon` | Editable Liquid Glass app icon made with Apple's Icon Composer |
| `Design/AppIcon/Preview.png` | Default appearance exported from Icon Composer |
| `Scripts/MakeAppIcon.swift` | Rebuilds the two flat SVG artwork layers for Icon Composer |

## App icon

The app uses `HDDHaptic/AppIcon.icon` as its icon source, included in the target's resource build phase with the App Icon name `AppIcon`. The former flat asset-catalog icon has been replaced. The blue drive retains its original silhouette, with separate enclosure and face layers, native specular highlights, 50% translucency, and a dark navy gradient background. Icon Composer supplies default, dark, and monochrome appearances.

Open `HDDHaptic/AppIcon.icon` in Apple's **Icon Composer** to adjust its materials or colors. The PNG in `Design/AppIcon` is a static preview; the app builds from the layered `.icon` file. Run `swift Scripts/MakeAppIcon.swift` from the project root to regenerate the flat SVG artwork, then use **Replace** in Icon Composer's Image menu to update the corresponding layers. The script does not overwrite the composed icon or bake in glass effects.

Apple references: [Core Haptics](https://developer.apple.com/documentation/corehaptics), [engine lifecycle](https://developer.apple.com/documentation/corehaptics/preparing-your-app-to-play-haptics), [custom audio resources](https://developer.apple.com/documentation/corehaptics/chhapticengine/registeraudioresource(_:options:)), [live audio muting](https://developer.apple.com/documentation/corehaptics/chhapticengine/ismutedforaudio).
