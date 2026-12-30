# nits-sync

Sets an external monitor to the same luminance, in nits, as a Mac's built-in display. One way: built-in to external. Apple silicon only.

This is step 1, a command-line proof. It runs once per command and does not keep the displays in sync.

## Build and test

```sh
swift build -c release
swift test
```

## Commands

```sh
.build/release/nits-sync status          # both displays and the target value; changes nothing
.build/release/nits-sync watch           # prints a line when a built-in value changes; changes nothing
.build/release/nits-sync once --dry-run  # shows what would be written; changes nothing
.build/release/nits-sync once            # CHANGES the external monitor's brightness, once
```

Use `--display NAME` if more than one external display is connected. The Dell U2723QX and U2723QE are known to be rated at 400 nits; for other monitors pass `--max-nits N`.

## How it works

- The built-in luminance is `IOMFBBrightnessLevel` from the I/O Registry divided by the current HDR headroom. HDR content raises the backlight, but ordinary white stays the same, so the division is needed.
- `BrightnessMilliNits` in the registry looks like the answer but holds factory constants that never change.
- The monitor's brightness is read and written over DDC/CI (VCP code 0x10).
- The mapping is a straight line from 0 to the monitor's rated maximum. Above that maximum it stays at 100%.

## Limits

- **Accuracy depends on calibration by eye.** The straight line is only a first guess: a monitor at 0% is not at 0 nits, and its real maximum differs from the rated one. `Mapping` accepts more points, but no command sets them yet.
- **It uses private Apple APIs** (IOAVService, DisplayServices, CoreDisplay) and undocumented registry keys. A macOS update can break it.
- Another app that controls the monitor's brightness, such as BetterDisplay, can overwrite the value.

DDC/CI code is based on [m1ddc](https://github.com/waydabber/m1ddc); see `THIRD_PARTY_LICENSES`.
