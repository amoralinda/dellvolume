# Contributing

Fork the repository, make your change and open a pull request. Issues and pull requests in English or Portuguese are welcome. Contributions are published under the MIT License.

## Before opening a pull request

1. Build with `./build.sh`.
2. With a compatible monitor connected and its volume above 0, run `build/DellVolume.app/Contents/MacOS/DellVolume --selftest`. It changes volume, mute and brightness for a moment and restores them.
3. Say which monitor, Mac, macOS version, cable (USB-C or HDMI) and HDR state you tested.

All DDC calls must run on `DellDDC.queue`: volume, brightness and the other controls share one channel.

## Useful things to work on

- Confirm the Audio Profile and Smart HDR names against the monitor's own menu.
- Test over HDMI, with HDR off and with other Dell models.
- Add a language: copy `Resources/en.lproj`, translate it using `Resources/pt.lproj` as the full list of texts, and add the language to `CFBundleLocalizations` in `Info.plist`.

## Other monitors

The maintainer only has an S3225QC, so support for other models is not planned here. Anyone who wants to take that on is welcome.

A Dell that reports the same codes already works, with no change. `Monitor.compatible` in `Sources/Monitor.swift` decides this: standard codes (`0x10`, `0x62`, `0x87`) must use a 0-100 scale, and Dell's own codes must list every value the app uses. For different codes, start with `VCP` in `Sources/DDC.swift` and the options in `PanelModel` (`Sources/ControlPanel.swift`).

Be careful when writing unknown DDC codes. Some reset the monitor, switch its input or turn it off. Read the current value first, and write it back after testing.
