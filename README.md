# DellVolume

[Português](README.pt-BR.md)

A small macOS menu bar app that makes the normal volume, mute and brightness keys control a **Dell S3225QC**, and adds a control panel for the monitor's own settings.

> **It only works with the Dell S3225QC** (Dell 32 Plus 4K QD-OLED). The app identifies the monitor by its EDID and ignores every other display. To support another model, see [CONTRIBUTING.md](CONTRIBUTING.md).

![Control panel in light and dark mode](docs/panel.png)

## What it does

- **Volume and mute keys** control the monitor when it is the sound output. With any other output, the keys go back to macOS.
- **Brightness keys** (F1/F2) control the monitor whenever it is connected.
- **Option+Shift** with volume or brightness moves a quarter step, as in macOS.
- **Volume follows you:** switching to the Dell keeps the volume of the previous output.
- **Control panel** in the menu bar: volume, brightness, Audio Profile, Spatial Audio, Smart HDR and Sharpness, plus the resolution, refresh rate and HDR state in use.
- **On-screen indicator** in Liquid Glass.

The interface is in Brazilian Portuguese; monitor settings keep Dell's English names.

## Install

Requires an Apple Silicon Mac, macOS 26 or later and a Dell S3225QC with **DDC/CI turned on** (monitor menu: Others → DDC/CI).

1. Download the `.pkg` from [Releases](https://github.com/amoralinda/dellvolume/releases/latest) and open it.
2. The installer is not notarized by Apple. If macOS blocks it, go to System Settings → Privacy & Security → Open Anyway.

The app opens at login by default; you can turn that off in the panel. It does not ask for Accessibility or Input Monitoring and makes no network requests. The info button opens Dell's product page in your browser.

To uninstall, quit it from the panel (which gives the keys back to macOS) and move it to the Trash.

## Build

Requires Xcode.

```bash
./build.sh
```

This creates `build/DellVolume.app`. It signs with your first code signing certificate, or ad hoc if you have none. Before sharing a build, use `SIGN_ID=- ./build-pkg.sh`: a certificate embeds its owner's name and organization in the app. `./build-pkg.sh` also creates the installer in `dist/`.

| Option | What it does |
|---|---|
| `--panel` | Opens the app with the panel showing |
| `--hud` | Shows the on-screen indicator without touching the monitor |
| `--selftest` | Briefly changes volume, mute and brightness on the monitor, then restores them |

## How it works

| Part | How | Files |
|---|---|---|
| Talking to the monitor | DDC/CI over I2C, using the private `IOAVService` API | `DDC.swift`, `DellControls.swift` |
| Keys | While active, a temporary HID remap turns the media keys into F16–F20, received as global hotkeys | `MediaKeys.swift` |
| Sound output | CoreAudio reports the default output and its volume | `AudioOutput.swift`, `DellVolume.swift` |
| Brightness | With HDR on, the monitor ignores DDC brightness, so the app uses macOS's private `DisplayServices`; otherwise DDC | `DellBrightness.swift` |
| Panel | SwiftUI inside an `NSGlassEffectView` | `ControlPanel.swift`, `PanelWindow.swift` |
| Indicator | `NSGlassEffectView` with a private variant and a frosted center | `HUD.swift` |

### DDC codes on the S3225QC

| Code | Setting | Values |
|---|---|---|
| `0x10` | Brightness | 0–100 (ignored with HDR on) |
| `0x62` | Volume | 0–100 |
| `0x87` | Sharpness | 0–100 |
| `0x69` | Audio Profile | `20` Standard, `22` Movie, `23` Game, `24` Music, `21` Voice, `2F` Custom Audio |
| `0x94` | Spatial Audio | `03` off, `04` on |
| `0xF0` | Smart HDR | `34` Desktop, `31` Movie HDR, `32` Game HDR, `39` Custom Color HDR, `36` DisplayHDR True Black, `3A` HDR Peak 1000 |

The monitor accepted and reported back the values listed for the last four rows (Sharpness was tested at a few values). The monitor only reports numbers: Standard, Desktop and Spatial Audio off match its menu, and the other names were inferred from the order of the lists in Dell's manual. Corrections are welcome.

## Known limits

- The private Apple APIs can change in any macOS update.
- The monitor ignores the DDC mute command (`0x8D`), so mute sets the volume to 0 and restores it later.
- Switching to or from HDR Peak 1000 disconnects the display for about 5 seconds.
- If the app is force-quit, the keys stay remapped. Open and quit it again, or restart the Mac.
- Tested on one Mac, over USB-C with HDR on. HDMI and HDR off are untested.

## License and trademarks

Code under the [MIT License](LICENSE). This is an unofficial project, not affiliated with or endorsed by Dell or Apple. Dell and its logo are trademarks of Dell Inc. and are **not** covered by the MIT License; replace `AppIcon.png` and `DellLogo` if you distribute your own version. The logo outline comes from [Simple Icons](https://simpleicons.org).

Requested by: Paulo · 2026-12-23 · Ref.: ISO/IEC 27001 A.9 (least privilege)
