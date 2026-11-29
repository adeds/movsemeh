# MovseMeh

**Your meh mouse, made great.** MovseMeh is a free, open-source menu bar app for macOS that makes cheap mice behave like expensive ones: remap any button, fix side buttons that send weird keyboard shortcuts, and switch desktops with a hold-and-drag gesture.

- **Fix "macro" buttons.** Many budget mice send keyboard shortcuts instead of real button clicks (for example, *Ctrl+→* for the side button, or *F11* for a "home" button). MovseMeh catches those, but only when they come from your mouse, so the same keys on your keyboard keep working normally.
- **Gesture button.** Hold the middle button and drag left or right to move between Spaces. If you click without dragging, it's a normal middle click. Distance is measured in real centimetres on your desk, so fast and slow swipes count the same.
- **Per-app behaviour.** For example, Back/Forward use mouse buttons in Brave, Chrome and VS Code, and keyboard shortcuts in Safari and Finder.
- **No vendor software, no account, no tracking.** One small app, built on your own Mac.

## Requirements

- macOS 13 Ventura or newer
- Xcode Command Line Tools. The installer offers to install them if you don't have them yet. You don't need the full Xcode app.

## Install

Open **Terminal** (press ⌘ Space, type *Terminal*, press Return), paste this line and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/adeds/movsemeh/main/install.sh | bash
```

The installer downloads the source code, builds MovseMeh on your Mac, puts it in `~/Applications`, and starts it. Because the app is built on your own Mac rather than downloaded, macOS doesn't show an "unidentified developer" warning.

> **Prefer to read the script first?** You're right to be careful: `curl … | bash` runs a script from the internet. You can install manually instead:
>
> ```bash
> git clone https://github.com/adeds/movsemeh.git
> cd movsemeh
> ./install.sh
> ```

### First run: two permissions

macOS asks you to allow two things. A setup window walks you through both:

| Permission | Why MovseMeh needs it |
|---|---|
| **Accessibility** | To catch mouse buttons and replace what they do |
| **Input Monitoring** | To tell which device sent a button, and to measure gestures |

Click **Open Settings** and switch MovseMeh on in each list. If macOS asks, restart MovseMeh.

### Pick your mouse

Click the mouse icon in the menu bar and choose **Presets ▸** your mouse. Then run **Calibrate…** once, so the gesture distance matches your mouse.

If your mouse isn't listed, open **Detect Buttons…** and press each button. The window shows what every button sends, plus a ready-to-paste trigger for your config. Please [open an issue](https://github.com/adeds/movsemeh/issues) with that output, so we can add a preset for your mouse.

## Presets

| Preset | What it does |
|---|---|
| **Rexus QZ30-1** | A (front side) = Forward · B (back side) = Back · C (home) = Mission Control on/off · middle hold + drag = switch Spaces |
| **Generic 5-button mouse** | Side buttons work in Safari and Finder too · middle hold + drag = switch Spaces |

Choosing a preset copies it into your config. Your old config is saved as `config.backup.json`, and your calibration is kept. To go back to the preset after editing, use **Reset to Preset**.

## Menu

| Item | What it does |
|---|---|
| Enabled | Turns all mappings on or off for a moment |
| Presets ▸ / Reset to Preset | Uses a ready-made config |
| Open Config / Reload Config | Edits `~/.config/movsemeh/config.json`. Changes are also picked up automatically. |
| Detect Buttons… | Shows what each button sends. Mappings are paused while this window is open. |
| Calibrate… | Measures your mouse's counts per centimetre |
| Permissions… | Shows permission status |
| Open at Login | On by default |
| Check for Updates… | Pulls the latest source and rebuilds |

## Config reference

The config lives in `~/.config/movsemeh/config.json`. Each mapping has a **trigger** (what you press) and an **action** (what happens). Mappings are checked top to bottom, and the first match wins.

```json
{
  "version": 1,
  "countsPerCm": 315.0,
  "mappings": [
    {
      "name": "Side button: Back",
      "trigger": { "type": "key", "key": "left", "modifiers": ["ctrl"], "device": "Rexus QZ30" },
      "action": { "type": "button", "button": 3 },
      "apps": {
        "com.apple.Safari": { "type": "key", "key": "[", "modifiers": ["cmd"] }
      }
    }
  ]
}
```

### Triggers

| `type` | Fields | Notes |
|---|---|---|
| `button` | `button`, optional `modifiers`, `device` | Mouse button number: 0 left, 1 right, 2 middle, 3 back, 4 forward, 5+ extra |
| `key` | `key` or `keyCode`, optional `modifiers`, `device` | A keystroke the mouse sends. The original keystroke is blocked. |
| `hid` | `page`, `usage`, optional `device`, `modifiers` | Raw HID usage, for buttons that send media or consumer codes. The original can't be blocked. |

`device` matches part of the device name shown in **Detect Buttons…**. Without it, the trigger also fires for your keyboard.

### Actions

| `type` | Fields | What it does |
|---|---|---|
| `key` | `key` or `keyCode`, `modifiers` | Sends a keyboard shortcut |
| `button` | `button` | Sends a mouse button. Dragging still works. |
| `shell` | `command` | Runs a shell command, for example `open -a Safari` |
| `spaceGesture` | `cmPerStep` (default 3), `deadzoneCm` (default 0.5) | Hold and drag left or right to switch Spaces. Button triggers only. |
| `none` | | Turns the button off |
| `passthrough` | | Lets the original through. Useful in `apps` to turn a mapping off for one app. |

**Per-app overrides:** `apps` maps an app's bundle id to a different action. To find an app's bundle id, run `osascript -e 'id of app "Safari"'`.

**Keys:** `a`–`z`, `0`–`9`, the symbols `[` `]` `;` `'` `,` `.` `/` `\` `-` `=` and backtick, `return`, `tab`, `space`, `delete`, `forwarddelete`, `escape`, `left`, `right`, `up`, `down`, `home`, `end`, `pageup`, `pagedown`, `f1`–`f12`.

**Modifiers:** `cmd`, `shift`, `option`, `ctrl`, `fn`.

### How the middle-button gesture works

- The cursor stays still while you hold the button.
- Only left and right movement counts. Up and down is ignored.
- Every `cmPerStep` cm of movement switches one Space. Keep dragging to move further. Drag back to come back.
- If you release after moving less than `deadzoneCm`, it's a normal middle click.
- If you moved more than that but not far enough to switch, nothing happens, so you can cancel.

Space switching uses the macOS shortcuts *Move left a space* / *Move right a space* (Ctrl+← / Ctrl+→). Mission Control uses Ctrl+↑. These are on by default. If they don't work, check **System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Mission Control**.

## Updating

Run the install command again, or choose **Check for Updates…** in the menu.

After every update, macOS asks for the two permissions again. That's because MovseMeh is built on your Mac without an Apple developer certificate, so macOS treats each build as a new app. The installer clears the old entries for you, so you only need to switch them on again.

## Uninstall

```bash
curl -fsSL https://raw.githubusercontent.com/adeds/movsemeh/main/uninstall.sh | bash
```

Or run `./uninstall.sh` from a checkout. Your config is kept unless you add `--purge`.

## Troubleshooting

- **A permission switch is on but MovseMeh still says it's missing.** Select MovseMeh in the list, remove it with the **−** button, then open **Permissions…** again.
- **Buttons do nothing at all.** Open **Detect Buttons…**. If nothing shows up when you press a button, the mouse may need its vendor software to be uninstalled, or set to "default" or "generic" buttons.
- **The gesture switches too early or too late.** Run **Calibrate…**, then change `cmPerStep` in the config.
- **Something feels wrong.** Click the menu bar icon and untick **Enabled**. Your mouse goes back to normal straight away.

## Roadmap

- v2: a settings window to record buttons and pick actions without editing JSON
- Homebrew tap
- A signed and notarized download, if there's enough interest

## Contributing

Presets for more mice are very welcome. Add a JSON file to [`presets/`](presets) and paste your **Detect Buttons…** output in the pull request.

To build from a checkout: `scripts/build.sh` creates `build/MovseMeh.app`.

## License

[MIT](LICENSE)
