# Hush

A native macOS menu bar app that mutes you with one global shortcut. It mutes **the call app itself**
(Microsoft Teams or Slack), so others see you as muted, and **your microphones**, so nothing gets through
if the app is slow to respond.

The default shortcut is **⌃⌥M**. Change it from the menu.

## Status

| Part | State |
| --- | --- |
| Microphone mute | Tested on real hardware |
| Teams local API | Tested against a simulated Teams, not yet in a real call |
| Teams mute button | Not yet tested in a real call |
| Slack mute button and shortcut | Not yet tested in a real huddle |

Button labels are matched in English only.

## Build and run

Needs macOS 14.2 or later and Swift 6. The Xcode Command Line Tools are enough.

```sh
./scripts/build-app.sh
open build/Hush.app
```

Open the menu and choose **Allow Hush to Mute Slack…** or **…Microsoft Teams…**. From macOS 27.3 this
permission covers only the apps you pick; earlier versions grant Accessibility for the whole Mac.
Muting the microphone needs no permission.

The build is ad-hoc signed, so macOS may ask for permission again after you rebuild. To avoid that, set
`HUSH_SIGN_IDENTITY` to a code signing certificate in your keychain.

## How it mutes

1. **Microphones.** Every input device is muted with its mute switch, or by setting its input volume to
   zero. Hush reads the result back. Some microphones, such as a Continuity iPhone, support neither; if one
   is in use, the menu bar icon becomes a warning.
2. **Teams.** Hush tries the local API first (Teams: Settings > Privacy > Manage API). Microsoft announced
   its retirement for 2026 and administrators can disable it, so the fallback is pressing the mute button.
3. **Slack.** Slack has no public API for huddle mute. Hush presses the mute button, or sends Slack's own
   ⌘⇧Space shortcut if it can't find the button.

Other behavior:

- Unmuting in Teams or Slack also unmutes the microphone, when Hush can read the app's state.
- Joining a call while muted mutes that call too.
- With two calls open, unmuting only affects the ones Hush muted.
- Quitting Hush restores your microphones. After a crash, the next launch still knows how to restore them.

## Troubleshooting

If the menu says the mute button was not found, choose **Copy Diagnostics** during the call. It lists
microphones and any short control label that mentions muting, and copies nothing else from the app.

## Tests

```sh
./scripts/test.sh                      # never changes your microphone
HUSH_LIVE_TESTS=1 ./scripts/test.sh    # also mutes and restores the real microphones
```

`HushCore` holds the decisions and has no system calls. `HushSystem` holds the CoreAudio, Accessibility and
Teams adapters. `Hush` is the menu bar app.

## Privacy

No account, no analytics, and no network traffic beyond Teams on this Mac (`127.0.0.1:8124`).

## License

GPL-3.0. See [LICENSE](LICENSE).
