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
.build/release/nits-sync restore --dry-run  # shows what would be restored; changes nothing
.build/release/nits-sync restore         # CHANGES the external monitor's brightness back
```

Before its first write, `once` saves the monitor's old brightness in `~/Library/Application Support/nits-sync/saved-brightness.json`. Running `once` again keeps that first value, so `restore` always goes back to the original. `restore` removes the file once the monitor confirms the value. If the old value cannot be saved, nothing is written.

Use `--display NAME` if more than one external display is connected. The Dell U2723QX and U2723QE are known to be rated at 400 nits; for other monitors pass `--max-nits N`.

## How it works

- The built-in luminance is `IOMFBBrightnessLevel` from the I/O Registry divided by the current HDR headroom. HDR content raises the backlight, but ordinary white stays the same, so the division is needed.
- `BrightnessMilliNits` in the registry looks like the answer but holds factory constants that never change.
- The monitor's brightness is read and written over DDC/CI (VCP code 0x10).
- The mapping is a straight line from 0 to the monitor's rated maximum. Above that maximum it stays at 100%.

## Limits

- **Accuracy depends on calibration by eye.** The straight line is only a first guess: a monitor at 0% is not at 0 nits, and its real maximum differs from the rated one. `Mapping` accepts more points, but no command sets them yet.
- **It uses private Apple APIs** (IOAVService, DisplayServices, CoreDisplay) and undocumented registry keys. A macOS update can break it.
- Another app that controls the monitor's brightness, such as BetterDisplay, can overwrite the value, also after `restore`. If that happens within about a second of the write, the command says so.

DDC/CI code is based on [m1ddc](https://github.com/waydabber/m1ddc); see `THIRD_PARTY_LICENSES`.

## Lyren version (display only)

[lyren/nits.lyr](lyren/nits.lyr) follows the built-in display's brightness and prints the nits and the matching monitor value for a 400-nit monitor. It never writes to a display. Tested with Lyren `9e61f1ba`.

```sh
cd lyren
lyr=$(cat PATH_TO_LYREN/.work/boot-path)
$lyr build --dialect full nits.lyr --out nits
./nits          # Ctrl-C to stop
./test.sh $lyr  # canned ioreg output, and reject.lyr must not build
```

It runs `ioreg` every 0.5 s and prints a line when the level is at least 1 nit away from the last printed one. The build proves that the monitor value is at most 100.

**It does not divide by the HDR headroom**, which this version cannot read, so its values are too high while HDR content is on screen. Use the Swift tool then.
