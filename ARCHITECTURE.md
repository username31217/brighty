# Brighty architecture

## Purpose and environment

Local, one-shot CLI commands invoked by the user or the built-in macOS Shortcuts app. The target setup is an Apple Silicon MacBook Pro M1 Pro with an LG 27UL850-W over USB-C in extended-desktop mode. No server, network access during use, daemon, or persistent process is required.

## Dependencies and installation

- macOS with a graphical session and an open MacBook lid for external-display disconnection.
- Python 3.10+ from Homebrew: `/opt/homebrew/bin/python3`. All Python imports use the standard library.
- Homebrew `displayplacer`: display discovery, UUIDs, numeric IDs, and coordinates only.
- Homebrew `m1ddc` 1.3.1: external hardware brightness over DDC/CI. It is a free MIT-licensed Apple Silicon CLI. The tested LG answered get/max luminance correctly and reported a maximum of 100.
- System ApplicationServices/CoreGraphics and private DisplayServices frameworks accessed through `ctypes`.
- For keyboard shortcuts: Shortcuts, Allow Running Scripts enabled, and `/bin/zsh`. The first run may request access to Documents.
- On another Mac, install dependencies with `brew install python displayplacer m1ddc`, then adjust absolute paths in shortcut actions. Homebrew itself is installed separately.

Normal operation requires neither root nor sudo. A restricted sandbox may not see displays; run in a regular user graphical session. During setup, restricted discovery returned an empty list while the regular session returned both screens.

## Files

| File | Responsibility |
| --- | --- |
| `brighty.py` | list/status/on/off/toggle/save-layout CLI, discovery, external-display selection, state, and layout restoration |
| `display_api.py` | CoreGraphics transactions: private connection changes and documented positioning |
| `recover_display.py` | Separate emergency enabling with optional bounded ID probing; changes require `--apply` |
| `brightness.py` | status/half/max/toggle/sync CLI for available displays and post-on synchronization |
| `test_brighty.py` | 27 fake-API tests for connection, layout, enable retries, and notification summaries |
| `test_brightness.py` | 19 tests for one/two displays, post-on synchronization, thresholds, validation, rollback, DDC scaling, DDC retries, and garbage DDC values |
| `runlog.py` | Shared CLI wrapper: prints the result, raises a macOS notification, appends the outcome to `.brighty.log`, and exits nonzero on failure |
| `test_runlog.py` | 11 tests for run logging, notifications and their fallback, exit codes, identifier omission, and trimming |
| `notifier/Brighty.swift` | Optional notifier app: posts one notification with UserNotifications under the Brighty name and icon |
| `notifier/Info.plist` | Notifier bundle: background-only (`LSUIElement`), local bundle identifier, icon reference |
| `notifier/make_icon.py` | Standard-library drawing of the 1024-pixel app icon: two stacked gray monitors with a sun on a dark gradient |
| `notifier/build.sh` | Builds `notifier/build/Brighty.app`: icon set, `swiftc`, ad-hoc signature |
| `swiftbar/brightness.5s.py` | Optional SwiftBar plugin: main-display brightness as a square half-sun-over-digits icon; a click runs `brightness.py toggle` |
| `swiftbar/displays.5s.py` | Optional SwiftBar plugin: one monitor or a stack of two, depending on whether the external display is on; a click runs `brighty.py toggle` |
| `swiftbar/menubar.py` | Shared plugin code: standard-library PNG icons (half sun over digits, one or two stacked monitors), header line, click dispatch |
| `test_swiftbar.py` | 11 tests for icon format and shapes, plugin rendering, click actions, failure rendering, and DDC-free main-level reads |
| `.brighty-state.json` | External UUID, last numeric ID, disabled flag, coordinates by UUID, and pending-restoration flag |
| `.brighty.log` | Local run log: one line per CLI run with duration and outcome; trimmed above 256 KiB; `list` output is not recorded |
| `.brightness.lock` | Empty `flock` file; stores no brightness. The OS releases the lock when the process exits |
| `README.md` | Usage, shortcuts, recovery, limitations, and validation status |
| `ARCHITECTURE.md` | Module structure, dependencies, and design decisions |
| `CHANGELOG.md` | Behavior history and validation limits |
| `CONTRIBUTING.md` | Development setup, adaptation, and contribution requirements |
| `AGENTS.md` | Coding-agent instructions and hardware-test invariants |
| `.github/workflows/tests.yml` | Safe Linux unit tests without display changes |
| `.gitignore` | Excludes local state, notes, caches, and credentials |

Shortcuts reports a nonzero exit only as a generic script error and the system log redacts its text, so every CLI entry point goes through `runlog.run()`, which records the error message locally and raises a notification. Every non-diagnostic run notifies: `main()` returns a `Report` with the CLI text plus a short title and body, and `Controller.event` tells `brighty.notification()` what `act()` did. When `notifier/build/Brighty.app` exists, `notify()` runs its executable with title, subtitle, and body so the notification shows the Brighty name and icon; any nonzero exit (for example 2 when notifications are not allowed), timeout, or launch error falls back to `osascript`. The notifier requests authorization, posts with `UNUserNotificationCenter`, and exits; while a first-run permission prompt is pending it may hit the 5-second timeout, in which case the fallback also notifies. The app must be allowed in System Settings → Notifications; before that, macOS rejects it immediately. `osascript` receives the text as arguments, never as interpolated AppleScript; failures to notify are ignored, and `BRIGHTY_NOTIFY=0` disables notifications. `__pycache__` is generated by Python. Runtime files and local notes are ignored. There is no telemetry or cloud state. macOS stores shortcuts and their keyboard assignments outside the project directory.

## Connection and layout

`brighty.py` parses `displayplacer list`, selects the saved UUID, and protects the built-in display. Before off, it atomically saves the numeric ID and coordinates to `.brighty-state.json` using a temporary file and replace. Connection changes use `CGSConfigureDisplayEnabled` directly, never displayplacer. Fresh display reads verify the result. Enabling, never disabling, is attempted up to 3 times with 1-second pauses because macOS occasionally returns code 1001 while the monitor wakes. Before restoring coordinates, discovery is polled until the saved display set appears, because displayplacer can briefly miss a just-enabled display. After on, UUIDs are mapped to current numeric IDs and the layout is applied in one `CGConfigureDisplayOrigin` transaction with forSession scope. The connection operation retains the tested workaround's forAppOnly option; it is separate from positioning and has different observed behavior.

`Controller` accepts an optional `after_on` callback. It runs after confirmed enabling and layout restoration, including on for an already enabled external display. The production CLI and recover_display.py pass `sync_brightness_after_on`, which lazily imports brightness synchronization. Off/list/status do not depend on DDC availability. Synchronization failure explicitly reports that the display is enabled; another on retries synchronization without disconnecting. Brightness code reads the UUID from STATE and never writes connection state.

## Brightness execution flow

1. The CLI obtains a nonblocking `flock` on `.brightness.lock`. Overlapping brightness commands fail with a message; toggles are not queued.
2. `available_screens()` reads displays and checks CGDisplayIsOnline. This distinguishes software disconnection from display sleep: displayplacer Enabled/CGDisplayIsActive may be false during sleep while the MacBook remains online and its brightness is accessible. `devices_for_screens()` accepts the MacBook alone, the saved external display alone, or both. It validates the external UUID before changes and rejects an unknown external display, multiple external displays, or an empty list. Without an external display, no External adapter is constructed.
3. `CGMainDisplayID()` identifies the main macOS display, either built-in or external.
4. `Builtin` reads/writes values in 0…1 through `DisplayServicesGetBrightness` / `DisplayServicesSetBrightness` and checks return codes and range.
5. `External` invokes m1ddc by UUID, never an unstable list index. It reads max luminance and get luminance, normalizing raw/max. Commands time out after 8 seconds; malformed or empty responses are errors. A failed or malformed DDC request is repeated up to 3 times with 0.3-second pauses, because single requests occasionally fail right after a write or while the monitor wakes; timeouts are not repeated. The tested LG also occasionally answers 8224 (0x2020, two ASCII spaces) instead of a real value, so the maximum is accepted only after two equal consecutive reads, and an out-of-range current value is re-read up to 3 times before failing.
6. `status` prints JSON without changing brightness. `half` selects 0.5 and `max` selects 1.0. `toggle` reads the current main-display brightness: below 0.75 selects 1.0, otherwise 0.5. No previous brightness position is persisted.
7. `apply()` reads the original values of every available device first. With one screen, only that screen changes. With two, it changes and verifies the external display, then the MacBook. Verification makes up to 8 reads at 0.15-second intervals with a normalized tolerance of 0.005.
8. DDC targets are rounded to the nearest integer raw value, with half rounded upward for an odd maximum. On the tested LG, max=100 and half=50 exactly. Verification compares against the quantized target.
9. On write/verification failure, affected devices are restored in reverse order where possible, with verification. Rollback errors are reported explicitly. There is no hardware atomicity; process termination or cable removal may prevent rollback.

After on, `sync_external()` reads live MacBook brightness and applies it only to the external display. It neither toggles nor changes the MacBook, and does not use a saved brightness flag. It shares the CLI brightness lock and waits up to 5 seconds for an ongoing operation. If DDC is not ready, it retries up to 8 times with 1-second pauses: Shortcuts logs showed the monitor still rejecting DDC about 2 seconds after enabling and accepting it within about 10 seconds. If the MacBook is unavailable, the lone external display keeps its brightness.

Synchronization means the same fraction of each hardware control range, not calibrated nits or gamma. Auto-brightness, HDR, True Tone, and monitor settings are not changed. There is no continuous observer for manual adjustments or cable hotplug: state is reread on toggle/on/sync. Return through the connection shortcut synchronizes automatically; physical reconnection without Brighty requires on or sync.

## Keyboard shortcuts and local installation

Two Shortcuts actions: **Toggle Monitor** (⌃⌥⌘M) and **Toggle Brightness** (⌃⌥⌘B). Each sets PATH to include `/opt/homebrew/bin` and runs the corresponding Python file with toggle. Assigning the key combination enables Quick Action / Services Menu.

Use the supported Shortcuts interface, not direct system-plist edits. Check conflicts and create actions with machine-specific absolute paths on each Mac. The Shortcuts library, its UUIDs, and service registrations are not included in a checkout.

Optional SwiftBar menu bar items come from `swiftbar/brightness.5s.py` and `swiftbar/displays.5s.py`, symlinked into a dedicated SwiftBar plugin folder. SwiftBar is a separate third-party app that reruns each plugin every 5 seconds; Brighty itself still has no daemon. Plugins import Brighty functions directly rather than running the CLI, so refreshes do not fill `.brighty.log` or raise notifications. The brightness plugin uses `brightness.main_level()`, which reads only the main display: a MacBook main display costs one DisplayServices read without DDC; an external main display is read under the nonblocking brightness lock with the usual validation. The display plugin reads enabled screens from `read_screens()` and reports the count in its tooltip. To stay as square as the Wi-Fi item, both plugins draw their own icons in `menubar.py`: 36x36 black template PNGs marked as 144 dpi (18x18 points). The brightness icon is a supersampled upper half of a sun with five rays above the percentage in a 3x5 pixel font at triple scale. The display icon is drawn from signed distances to rounded rectangles: one monitor on a stand while the external display is not enabled, and a stack of two while it is, the front one lower right hiding the part of the back one behind its screen. The header line carries a `bash=` action, so a click runs the plugin with `toggle`, which execs the same CLI command as the keyboard shortcut with Homebrew on PATH; any read failure still renders a clickable icon with the error in the tooltip.

Scripts execute directly from the checkout: editing/updating files updates the local installation immediately. After moving the checkout, update shortcut paths. Deleting a shortcut does not delete the code. After removing the brightness shortcut, m1ddc may be kept or separately removed using `brew uninstall m1ddc` if no other tools need it.

## Design references

- [m1ddc: get/max/set luminance and UUID selection](https://github.com/waydabber/m1ddc) — primary project README.
- [brightness.c: DisplayServices on Apple Silicon](https://github.com/nriley/brightness/blob/master/brightness.c) — get/set signatures; the CoreDisplay approach was not selected because of its documented Apple Silicon limitations.
- [CoreGraphics CGConfigureDisplayOrigin](https://developer.apple.com/documentation/coregraphics/cgconfiguredisplayorigin(_:_:_:_:)) — display positioning.
- [CoreGraphics forSession](https://developer.apple.com/documentation/coregraphics/cgconfigureoption/forsession) — layout lifetime.
- [displayplacer recovery discussion #137](https://github.com/jakehilborn/displayplacer/issues/137) — background on connection recovery.

DisplayServices and CGSConfigureDisplayEnabled are private APIs; Apple does not guarantee their compatibility. m1ddc also depends on DDC and system-interface availability. macOS updates require hardware revalidation.
