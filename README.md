# Hush

A native macOS menu bar app that mutes you with one global shortcut. It mutes **the call app itself**
(Microsoft Teams or Slack), so others see you as muted, and **your microphones**, so nothing gets through
if the app is slow to respond.

The default shortcut is **⌃⌥⌘M**. Change it, or turn on **Start at Login**, in Preferences.

The menu bar icon is **red when muted** and **green when live**. Orange means a microphone in use did not
respond to muting or unmuting.

## Status

| Part | State |
| --- | --- |
| Microphone mute | Tested on real hardware |
| Teams local API | Tested against a simulated Teams, not yet in a real call |
| Teams mute button | Not yet tested in a real call |
| Slack mute button | Not yet tested in a real huddle |

Button labels are matched in English only.

## Build and run

Needs macOS 14.2 or later and Swift 6. The Xcode Command Line Tools are enough.

```sh
./scripts/build-app.sh
open build/Hush.app
```

The menu shows whether Teams and Slack are installed, open, permitted and answering, and updates as they
open and close. To give permission, choose **Allow Hush to Mute Slack…** or **…Microsoft Teams…**.

- **macOS 27.3 and later:** macOS no longer shows a permission dialog, so Hush opens a short guide instead.
  In System Settings > Privacy & Security > System & App Protection Override, click **+**, choose Hush, click
  **Choose Apps**, pick the call app, and set it to **At Any Time**. Hush can then control only that app.
- **Earlier versions:** macOS asks for Accessibility, which covers the whole Mac.

Muting the microphone needs no permission.

The build is ad-hoc signed, so macOS treats every rebuild as a new app: remove Hush from that list and add it
again. To avoid that, set `HUSH_SIGN_IDENTITY` to a code signing certificate in your keychain.

## How it mutes

1. **Microphones.** Every input device is muted with its mute switch, or by setting its input volume to
   zero. Hush reads the result back, and warns if a microphone in use is still audible. An iPhone used as
   a microphone is left out, because macOS offers no way to mute it.
2. **Teams.** Hush tries the local API first (Teams: Settings > Privacy > Manage API). Microsoft announced
   its retirement for 2026 and administrators can disable it, so the fallback is pressing the mute button.
3. **Slack.** Slack has no public API for huddle mute. Hush presses the mute button through
   Accessibility. It never sends Slack's global ⌘⇧Space shortcut, because Slack responds to that by
   bringing its window to the front.

Other behavior:

- Muting holds until you unmute, with Hush or in the call. If anything else unmutes a microphone, Hush mutes it
  again within about a second.
- Unmuting in Teams or Slack also unmutes the microphone, a second or two later, when Hush can read the app's state.
- Joining a call while muted mutes that call too.
- With two calls open, unmuting only affects the ones Hush muted.
- Quitting Hush restores your microphones. After a crash, the next launch still knows how to restore them.

## Troubleshooting

If the menu says the mute button was not found, choose **Copy Diagnostics** during the call. It lists
microphones, recent mute changes, and any short control label that mentions muting. It copies nothing else
from the app.

## Tests

```sh
./scripts/test.sh                      # never changes your microphone
HUSH_LIVE_TESTS=1 ./scripts/test.sh    # also mutes and restores the real microphones
```

`HushCore` holds the decisions and has no system calls. `HushSystem` holds the CoreAudio, Accessibility and
Teams adapters. `Hush` is the menu bar app. Set `HUSH_SNAPSHOTS` to a folder to save pictures of the
interface while testing.

## Privacy

No account, no analytics, and no network traffic beyond Teams on this Mac (`127.0.0.1:8124`).

## License

GPL-3.0. See [LICENSE](LICENSE).
