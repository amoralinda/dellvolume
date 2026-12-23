# Contributing

Fork the repository, make your change and open a pull request. Issues and pull requests in English or Portuguese are welcome. Contributions are published under the MIT License.

## Before opening a pull request

1. Build with `./build.sh`.
2. With an S3225QC connected and its volume above 0, run `build/DellVolume.app/Contents/MacOS/DellVolume --selftest`. It changes volume, mute and brightness for a moment and restores them.
3. Say which Mac, macOS version, cable (USB-C or HDMI) and HDR state you tested.

All DDC calls must run on `DellDDC.queue`: volume, brightness and the other controls share one channel.

## Useful things to work on

- Confirm the Audio Profile and Smart HDR names against the monitor's own menu.
- Test over HDMI and with HDR off.
- Add an English interface.
- Support other monitors.

## Adapting to another monitor

1. Change the EDID check in `Sources/DDC.swift` (`edidID`, bytes 8–11 of the EDID).
2. Change the vendor and model numbers in `Sources/DellBrightness.swift` (`display`).
3. Change the sound output name in `Sources/AudioOutput.swift` (`dellName`).
4. Review the codes in `VCP` (`Sources/DDC.swift`) and the options in `PanelModel` (`Sources/ControlPanel.swift`). `0x10`, `0x62` and `0x87` are standard; the others are Dell's own and may mean something else on another model.
5. Change the name and product page in `ControlPanel.swift` and `DisplayInfo.swift`.

Be careful when writing unknown DDC codes. Some reset the monitor, switch its input or turn it off. Read the current value first, and write it back after testing.
