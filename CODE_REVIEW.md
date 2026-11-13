# HDD Haptic engineering review

Reviewed the SwiftUI app, haptic renderer, pattern generator, automatic workload, package, tests, Xcode project/scheme, and icon-generation script. The existing main-actor isolation, immutable pulse values, hardware capability check, scene-phase stop behavior, and session UUID checks were sound foundations.

No definite crash was found on the app's ordinary slider/start/stop path. The principal problems were state continuity, lifecycle ownership, synchronous hardware startup, testability, and a resource-exhaustion risk in the reusable pattern generator. The changes below are implemented in the source, rather than supplied only as suggestions.

## Findings and rewrites

Locations in this table identify the original code before the refactor. P2 means a correctness or robustness issue; P3 means a maintainability or lower-impact issue.

| Priority | Original location | Problem and consequence | Implemented change |
| --- | --- | --- | --- |
| P2 | `HDDHapticEngine.swift:11–28` | Turning automatic mode off selects the old `manualFrequency`. For example, a displayed busy value can jump back to 0.35 when the toggle is switched off. | `SeekSession.setAutomatic` preserves the displayed frequency in both directions. Manual slider edits change the frequency and mode through one method. |
| P2 | `HDDHapticEngine.swift:81,107` | Synchronous `engine.start()` runs on the main actor and blocks UI processing until the hardware starts. A Boolean cannot express pending startup. | Use asynchronous engine startup and explicit `stopped`, `starting`, and `playing` states. Stop works during startup; late completion cannot revive a stopped or replaced session. |
| P2 | `HDDHapticEngine.swift:135–140,163–170` | Each future pattern embeds an intensity parameter at relative time zero. A slider update sent immediately before that pattern starts can be superseded by its embedded initial value. This is a scheduling-order risk inferred from the code; tactile reproduction was not performed. | Remove embedded intensity parameters. Send initial and subsequent strength controls on the engine timeline, at the player's start for pending players and immediately for active players. Hardware verification remains necessary. |
| P2 | `HDDHapticEngine.swift:115–151` | The weak task capture becomes a strong local reference across every sleep. Cleanup relies on view callbacks or a later scheduler wake. This is a lifetime concern, not proof of a permanent retain cycle. | A synchronous scheduling helper returns the next delay, releasing the session before suspension. Actor-isolated deinitializers cancel tasks and stop hardware. Tests verify release while starting and while sleeping. |
| P2 | `SeekPattern.swift:22–33` | Any positive finite duration is accepted. An accidental enormous value can run for an impractical time and accumulate enough pulses to exhaust memory. The current UI always requests 0.24 seconds, so this is a reusable-API risk, not a slider-triggered crash. | Reject windows over the documented 60-second maximum. Longer sessions continue to stream bounded windows. Tests include the largest finite Double. |
| P2 | `HDDHapticEngine.swift:11–22`; `SeekView.swift:124–132` | Independently writable mode/frequency/strength fields permit inconsistent or nonfinite UI state. Hardware clamping does not normalize the stored presentation value. View bindings also implement domain transitions. | Private setters plus `setAutomatic`, `setAccessFrequency`, and `setStrength` enforce state transitions and normalize inputs at the boundary. Shared clamping no longer belongs to the pattern generator. |
| P2 | `HDDHapticEngine.swift`; `Package.swift`; existing tests | One observable engine owns hardware, user settings, workload simulation, scheduling, lifecycle, and error presentation. The package's five tests exercise only pattern/workload math, so lifecycle behavior cannot be tested without Core Haptics. | Extract observable `SeekSession` and an injectable `HapticPlayback` protocol. The concrete engine owns Core Haptics resources. A sleep dependency permits deterministic lifecycle and scheduler tests without real timers. |
| P3 | `HDDHapticEngine.swift:124,140,166` | Workload time advances by a fixed window regardless of elapsed time. Player retention uses the whole window even when the actual pattern has finished, causing unnecessary parameter calls to completed players. | Advance workload using elapsed engine time; track actual pattern duration in a named `ScheduledPlayer` type. Delayed scheduling skips missed windows rather than accumulating a backlog. |
| P3 | `SeekPattern.swift:58`; muted playback | Sorting already chronological pulses adds unnecessary work. Muted sessions still generate patterns and players. | Preserve generation order directly. At zero strength, keep workload state moving without generating patterns or allocating new players. Existing haptics are muted immediately. |
| P3 | `SeekView.swift`; engine naming | `drive`, `activity`, and `automatic` obscure whether a value is hardware, user state, or a mode. The fixed status-card height limits growth at larger text sizes. | Use `session`, `automaticFrequency`, `accessFrequency`, and `isAutomatic`. The hardware class now actually represents the engine adapter. Use a minimum card height so content can grow, and expose the Starting status. |

## Resulting responsibilities

| Component | Responsibility |
| --- | --- |
| `SeekView` | Layout, accessible controls, bindings to session actions, and scene lifecycle. A session can be injected for previews or future UI tests. |
| `SeekSession` | Observable presentation state, validated control transitions, startup/cancellation, workload progression, and bounded scheduling. |
| `HapticPlayback` | Small main-actor hardware boundary that fake playback implements in tests. |
| `HDDHapticEngine` | Engine/player ownership, hardware callbacks, live parameters, and diagnostic logging. |
| `SeekPatternGenerator` / `AutomaticWorkload` | Hardware-independent pulse generation and activity simulation. |

Session UUID checks already existed and were retained. The asynchronous backend also checks engine identity, ensuring a cancelled old start only cleans up its own engine. Teardown cancels players to remove pending commands. Reset handling discards invalid players before restarting. Underlying hardware failures and stop reasons are logged while the UI retains readable error messages.

The app remains native Swift 6.4 and SwiftUI with no third-party dependency. `SWIFT_VERSION = 6.0` selects Swift 6 language mode; it does not mean the project is using the Swift 6.0 compiler. This review used the installed Swift 6.4.2 compiler.

## Verification

- **21 Swift Testing tests pass**, including parameterized reset/playback-failure cases. Coverage includes input bounds, pulse ordering, strength scaling, automatic/manual continuity, unsupported hardware, pending startup cancellation, duplicate starts, stale callbacks, startup failure/retry, edits during startup, reset success/failure, interruptions, delayed scheduling, muting, and owner release during startup/sleep.
- **Debug and Release generic iOS builds passed for the Swift refactor**, with code signing disabled; the successful Release build had no source compiler warnings. A subsequent full Release build, after concurrent Icon Composer resource integration, failed in `CompileAssetCatalogVariant`: `Icon export exited with status 255` and `Failed to create a catalog from the Icon Studio document .../AppIcon.icon`. This is the current full-build blocker; the final icon-integrated project is not verified as buildable in this environment.
- The Xcode project passes `plutil -lint`.
- The Xcode app scheme has no test target. Use `swift test` to run the package's regression suite; a successful app build is not equivalent to running tests.
- Neither device playback nor a simulator UI run was performed. Tests use a fake backend and cannot validate Core Haptics command ordering, actuator behavior, actual media-server failures, or accessibility layout on a device.

Normal local commands:

```sh
swift test
xcodebuild -project HDDHaptic.xcodeproj -scheme HDDHaptic \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/HDDHapticBuild CODE_SIGNING_ALLOWED=NO build
```

In the restricted review environment, SwiftPM and compiler macro subprocesses required their nested sandbox to be disabled via command-line flags, with module caches redirected to `/tmp`. These were verification-command overrides; no sandbox-related project setting was added.

## Remaining improvements as the app grows

1. **Current build blocker:** Resolve the concurrent `AppIcon.icon` export failure, then rerun a full iOS build. The review environment also reports unavailable CoreSimulator services; the log does not establish whether the icon document or its rendering environment is the underlying cause. The concurrent icon work was preserved.
2. **Device validation:** On an iPhone Air, exercise quick Start/Stop, strength changes during queued patterns (including zero), locking/backgrounding, and audio interruptions. Use Instruments to assess long-session energy and allocations. The warm, muted engine is still retained for responsive unmuting.
3. **Scheduling scale:** Bounded 0.24-second windows make the current main-actor work small. If richer patterns or multiple effects are added, profile first, then move generation/render scheduling to a dedicated actor or serial executor. Avoid creating one engine per overlapping feature; define a shared playback policy if that use case appears.
4. **Test integration:** Add an Xcode test target/UI tests or CI that runs both `swift test` and an iOS build. Include large Dynamic Type, VoiceOver, Reduce Motion, and scene-transition cases. The hardware adapter's parameter timing still needs device or instrumented integration coverage.
5. **Workload semantics:** Automatic target dwell times are approximate and discard overshoot at target changes. This is adequate for a randomized tactile toy; recorded/replayed workloads would need a time-segmented simulation and a controllable random source.
6. **Product growth:** If localization or presets are introduced, move display strings to a string catalog and represent presets with validated value types. The normalized access-frequency control should remain clearly distinguished from a rate in hertz.

The icon artwork and generation script changed concurrently during this review. Those changes were preserved; they were not rewritten as part of the session/haptics refactor.

## Platform references

- [Apple: Preparing your app to play haptics](https://developer.apple.com/documentation/corehaptics/preparing-your-app-to-play-haptics) — hardware capability checks, interruption callbacks, and recreating players after a reset.
- [Apple: Sending dynamic parameters](https://developer.apple.com/documentation/corehaptics/chhapticpatternplayer/sendparameters(_:attime:)) — parameters use the engine clock and past times are sent immediately.
- The installed iOS 27.2 Core Haptics SDK headers were also inspected for blocking startup, asynchronous lifecycle callbacks, pattern duration, and player cancellation semantics.
