# Margin

**Edge controls for your Mac trackpad.** Slide a finger along the very edge of the trackpad to change volume and brightness, scrub through videos, and use the top corners as shortcuts. No click needed. The rest of the trackpad works exactly as before.

| Edge | Gesture | What it does |
| --- | --- | --- |
| **Right edge** | Slide up / down | Volume, with Apple's own volume popup |
| **Left edge** | Slide up / down | Display brightness, with Apple's brightness popup |
| **Bottom edge** | Slide left / right, then lift | Skip forward / back in the video or song in front |
| **Top corners** | Click 1–4 times | Mute, open an app or link, press a key combo, run a Shortcut |

## Features

- **Swipe, don't click.** Rest one finger on the edge and slide. A pointer move that starts near the edge is ignored, because it heads inward rather than along the edge.
- **Feels like the real keys.** Margin presses the actual volume and brightness keys, so you get macOS's own popup and sound.
- **Smooth.** Levels move in quarter steps, about every millimetre of finger travel, so the popup follows your finger.
- **Adjustable haptics.** Off, Light, Medium or Strong, played by the trackpad's own haptic engine. One tick per full step.
- **Pointer stays put.** The pointer freezes while you swipe and stays where you left it.
- **Settings window.** Change everything from the menu bar. Changes apply instantly.
- **Private.** No network access at all. Your touches never leave your Mac.
- **Tiny.** A single menu bar app with no Dock icon and no dependencies.

Prefer to press first? Click-and-slide works too. Press down on an edge strip, hold and slide.

## Requirements

- Apple silicon Mac (M1 or later), macOS 14 Sonoma or later
- Built-in Force Touch trackpad or a Magic Trackpad

## Install

### One line (easiest)

Open **Terminal** (press ⌘ Space, type *Terminal*, press Return), paste this and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/yahzoheir/margin/main/install.sh | bash
```

It downloads the latest release into `/Applications` and opens it. You won't get the "can't verify" warning, because files downloaded with `curl` skip that check. [Read the script](install.sh) first if you like; it's short. Run the same line again any time to update.

### Download

1. Download **Margin.zip** from [Releases](https://github.com/yahzoheir/margin/releases/latest), unzip it, and drag **Margin.app** into **Applications**.
2. Open Margin. The first time, macOS says it *can't verify* the app, because Margin isn't signed with a paid Apple developer account. Click **Done** (not Move to Trash).
3. Open **System Settings → Privacy & Security**, scroll down, click **Open Anyway** next to "Margin was blocked", and confirm.

### Last step: allow Accessibility

Turn on **Margin** in **System Settings → Privacy & Security → Accessibility**. Margin picks up the permission by itself within a couple of seconds. Then slide a finger along the right edge of your trackpad.

> Margin still works without Accessibility. Volume and brightness change directly, but you won't see Apple's popup, and corner shortcuts, video scrubbing and click-and-slide need the permission.

### Build from source

Needs the Xcode command line tools (`xcode-select --install`).

```bash
git clone https://github.com/yahzoheir/margin.git
cd margin
./scripts/make-signing-cert.sh      # once: lets macOS remember Margin's permission across rebuilds
./scripts/build-app.sh --install    # builds Margin.app, copies it to /Applications and opens it
```

## Settings

Click the Margin icon (a dashed rectangle) in the menu bar → **Settings…**

- **Swipe without clicking.** Turn no-click swipes on or off.
- **Scrub videos along the bottom edge**
- **Smooth volume and brightness.** Quarter steps (on) or full steps like the keys (off).
- **Volume on the left, brightness on the right**
- **Haptic feedback.** Off / Light / Medium / Strong. Rest a finger on the trackpad while choosing to feel each one.
- **Edge strip width.** Thinner means fewer accidental swipes.
- **Slide distance per step.** Shorter changes the level faster.

Everything is stored in `~/Library/Application Support/Margin/config.json`. **Edit Config File…** in the menu opens it, and **Reload Settings** applies hand edits.

### Corner shortcuts

Each top corner maps a click count to an action:

```json
"corners": {
  "topLeft":  { "1": { "type": "mute" } },
  "topRight": {
    "1": { "type": "keys", "key": "5", "modifiers": ["cmd", "shift"] },
    "2": { "type": "keys", "key": "up", "modifiers": ["ctrl"] }
  }
}
```

| `type` | Extra fields | Example |
| --- | --- | --- |
| `mute` | | |
| `playPause` | | |
| `app` | `value`: bundle ID or app path (click again to hide it) | `"com.apple.Notes"` |
| `url` | `value`, optional `browser` bundle ID | `"https://github.com"` |
| `keys` | `key`, `modifiers` (`cmd`, `shift`, `opt`, `ctrl`, `fn`) | `"5"`, `["cmd","shift"]` |
| `shortcut` | `value`: name in the Shortcuts app | `"Focus On"` |

Leave a corner empty (`{}`) to keep it as a normal part of the trackpad.

## How it works

Margin reads raw finger positions from the trackpad, starts a gesture only when exactly one finger lands in an edge strip and moves along it, and then sends the matching system key. Haptics come from the trackpad's actuator. To see what it's doing:

```bash
/usr/bin/log stream --predicate 'subsystem == "com.yahzoheir.margin"'
```

Each slide logs its zone, the number of steps and the worst touch-to-action delay.

## Troubleshooting

- **No popup when swiping.** Margin isn't trusted for Accessibility. Remove Margin from the Accessibility list with **–**, add `/Applications/Margin.app` with **+**, and switch it on.
- **Permission lost after rebuilding.** Run `./scripts/make-signing-cert.sh` once, then rebuild. Ad-hoc builds get a new identity every time.
- **Accidental swipes.** Make the edge strip thinner in Settings, or turn off swipe mode and use click-and-slide.

## Uninstall

Quit Margin from its menu, then delete `Margin.app` (in `/Applications`, or `~/Applications` if the installer put it there) and `~/Library/Application Support/Margin`.

## License

MIT. See [LICENSE](LICENSE).
