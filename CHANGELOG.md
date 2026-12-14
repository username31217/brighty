# Changelog

## Unreleased

### Menu bar icon shows each display's brightness — 2026-12-10

- The menu bar icon is now one large monitor with a short foot and no neck. With one active display it shows that display's brightness from 0 to 100; with the external display on, the screen is split into left and right halves, ordered like the displays, each showing its own brightness vertically.
- The app reads the external display with `brightness.py status` only after clicks, display changes, MacBook brightness changes, or new `.brighty.log` entries, and at least once a minute, so DDC is not polled every 2 seconds.
- `Brighty --render-icon PATH LEVELS` now takes a comma-separated level list such as `50,100`.

### One Brighty menu bar item instead of SwiftBar — 2026-11-15

- The optional Brighty app (`app/`, formerly `notifier/`) now also provides a single square menu bar item: one monitor, or a stack of two while the external display is on, with the brightness percentage on the front screen. Left click runs `brightness.py toggle`; right click runs `brighty.py toggle`; Option-click offers Quit. SwiftBar cannot run an action on right click, so the SwiftBar plugins were removed.
- Added `app/login-item.sh` to start the menu bar item at login through a per-user LaunchAgent.
- 59 unit tests (the SwiftBar plugin tests were removed with the plugins). On hardware, the icon was confirmed by eye, and left and right clicks toggled brightness and the external display.

### Brighty app icon in notifications — 2026-11-15

- Added an optional notifier app: a background-only Swift app built locally that posts notifications under the Brighty name and icon. Without it, or when notifications are not allowed, notifications fall back to `osascript`.
- Added a grayscale app icon drawn with the standard library: two stacked monitors, the light front one with a dark sun, on a dark gradient.
- 68 unit tests. On hardware, notifications through the built app appeared with the new icon once Brighty was allowed in System Settings → Notifications.

### Optional SwiftBar menu bar items — 2026-11-15

- Added `swiftbar/brightness.5s.py`: a square SwiftBar item, the size of the Wi-Fi icon, showing the upper half of a sun above the main display's brightness percentage. A click runs the same `brightness.py toggle` as the brightness shortcut.
- Added `swiftbar/displays.5s.py`: a square icon showing one rounded monitor, or a stack of two while the external display is on. A click runs the same `brighty.py toggle` as the connection shortcut.
- Added `brightness.py level` and `main_level()`, which read only the main display and never open DDC when the MacBook is main. `level` does not notify.
- 66 unit tests. On hardware, an earlier text-based brightness item was confirmed by eye and its clicks toggled the MacBook between 50% and 100% with the external display disconnected; the square icons and the display item click are checked separately.

### Notifications and remaining intermittent errors — 2026-11-13

- Every display or brightness change now raises a short macOS notification (for example "Brightness 50%: LG 50%, MacBook 50%" or "External display on"), and every failure raises a "Brighty error" notification with the error text. `list` and `status` stay silent; `BRIGHTY_NOTIFY=0` disables notifications.
- The local run log showed that the most frequent remaining failure was "DDC returned an out-of-range brightness value": the tested LG occasionally answers 8224 (0x2020) instead of a real value. The DDC maximum now needs two equal consecutive reads, and out-of-range current values are re-read.
- Enabling the external display is retried up to 3 times after macOS code 1001; disabling is never repeated automatically.
- Layout restoration waits briefly for a just-enabled display to appear in discovery instead of failing with "the set of displays changed".
- 55 unit tests. Validated with mocks and read-only DDC reads on hardware; the enable retry and notifications from the keyboard shortcuts have not yet been observed on hardware.

### Fewer intermittent Shortcuts errors — 2026-11-10

- Repeated a failed or malformed m1ddc request up to 3 times with 0.3-second pauses before failing a brightness command; timeouts are not repeated.
- Extended post-on brightness synchronization from 3 attempts with 0.5-second pauses to 8 attempts with 1-second pauses. Shortcuts logs showed on and an immediate brightness toggle failing while DDC was not yet ready, then succeeding a few seconds later.
- Added a local `.brighty.log` (ignored by Git) recording each CLI run's outcome and duration, because Shortcuts only shows a generic error and the system log redacts the script's message. `list` output is not recorded.
- 42 unit tests. Validated with mocks and read-only commands only; the retries have not yet been observed on hardware.

### English-only interface and documentation — 2026-11-09

- Translated CLI output, errors, help, test expectations, documentation, and the pull request template into English without changing display-control behavior.
- Documented that scripts run directly from the checkout: updating files updates the local installation without a separate build or reinstall.
- Updated contributor and agent instructions to require English for all tracked text.

### Repository preparation — 2026-11-09

- Added a README for a fresh checkout on another Mac: installation, initialization, CLI, keyboard shortcuts, troubleshooting, and limitations.
- Added contributor and agent instructions, architecture documentation, and hardware-test safety rules.
- Added the MIT License, security-reporting information, a pull request template, and hardware-free CI.
- Excluded local display state, locks, personal diagnostic notes, and Python caches from Git. Documentation contains no real hardware identifiers or personal paths.

### Single-display support and post-on synchronization — 2026-11-08

- status/half/max/toggle work with only the MacBook, without sending DDC requests to an absent external display.
- After on and coordinate restoration, the external display receives current MacBook brightness without toggling or changing the MacBook. Repeated on retries synchronization without reconnecting an active display.
- Synchronization is wired into normal on/toggle and emergency recovery. Added brightness.py sync, a shared lock, and up to three DDC-readiness attempts.
- Brightness discovery uses CGDisplayIsOnline to distinguish an available sleeping display from a software-disconnected one: displayplacer Enabled may become false during sleep.
- 34 unit tests: 12 brightness tests and 22 connection/layout tests.
- Hardware validation covered the MacBook alone changing to 100% and back to 50%. A separate real cycle of post-return external brightness synchronization has not been confirmed; mock checks pass.

### Initial implementation — 2026-11-08

- Added an external-display CLI with UUID-based selection and layout restoration.
- Kept displayplacer for discovery only: its original disconnection path did not reliably enable the monitor again. Connection changes now use a direct macOS API.
- State and coordinates are saved before off; on is verified using fresh reads. A separate recovery tool only enables displays.
- Added hardware brightness through DisplayServices for MacBook and m1ddc/DDC for the external display: 50%/100%, a 75% toggle threshold, normalization using the DDC maximum, result verification, and rollback.
- Added Shortcuts integration with suggested ⌃⌥⌘M and ⌃⌥⌘B combinations.
- On a MacBook Pro M1 Pro + LG 27UL850-W over USB-C, validated off/on, coordinate restoration, a two-display 100% → 50% → 100% brightness cycle, and brightness invocation from Finder using the keyboard shortcut.
