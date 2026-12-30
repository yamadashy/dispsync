# dispsync

Sets an external monitor to the same luminance, in nits, as a Mac's built-in display. One way: built-in to external. Apple silicon only.

There is a menu bar app that keeps the displays in sync, and a command-line tool for single steps.

## Menu bar app

```sh
./scripts/build-app.sh   # builds dist/dispsync.app, installs nothing
open dist/dispsync.app
```

The app is in English and Japanese. It follows the macOS language, also the one set for this app alone in System Settings, and falls back to English. The texts are in `Resources/`.

Building again does not disturb a running copy: the new bundle takes its place by renaming, and the old one stays as `dist/previous-*` until a later build finds it unused. Quit and reopen to get the new version.

<img src="docs/panel/panel-sync-on-en-light.png" width="320" alt="The panel with sync on">

Click the dispsync icon in the menu bar. Opening the app a second time also shows the panel.

- The monitor's nits (~) are an estimate from its rated 400 nits and your calibration, not a measurement. Minimum means 0%.
- **Sync Brightness** is off at first. Nothing is written to the monitor until you turn it on. The choice is remembered.
- **Advanced** is closed each time the panel opens. It holds **Match by Eye**, for when the two displays do not look alike: set the built-in display bright and adjust Bright, then set it dark and adjust Dark. The two ends do not affect each other.
- **Restore Original Brightness** turns sync off and puts back the brightness from before the first write.
- **Open at Login** opens the app at login. Move the app to its final place, such as `/Applications`, before turning this on.

**Turn off BetterDisplay's own brightness sync first.** If something else changes the monitor twice within 10 minutes, the app turns its sync off and says so, rather than fight.

The app only controls a Dell U2723QX or U2723QE. After the first write it stays with that one monitor until you put the original brightness back. To give up that value instead, quit the app and delete `~/Library/Application Support/dispsync/saved-brightness.json`.

<img src="docs/panel/panel-details-open-en-light.png" width="320" alt="The panel with the details open">

For testing, `dist/dispsync.app/Contents/MacOS/dispsync --no-write` never writes to a monitor, and `--render-panel DIR` draws the panel into PNG files in the language it runs in; add `-AppleLanguages '(ja)'` for another one.

## Command-line tool

```sh
swift build -c release
swift test
```

```sh
.build/release/dispsync status          # both displays and the target value; changes nothing
.build/release/dispsync watch           # prints a line when a built-in value changes; changes nothing
.build/release/dispsync once --dry-run  # shows what would be written; changes nothing
.build/release/dispsync once            # CHANGES the external monitor's brightness, once
.build/release/dispsync restore --dry-run  # shows what would be restored; changes nothing
.build/release/dispsync restore         # CHANGES the external monitor's brightness back
```

Before its first write, `once` saves the monitor's old brightness in `~/Library/Application Support/dispsync/saved-brightness.json`. Running `once` again keeps that first value, so `restore` always goes back to the original. `restore` removes the file once the monitor confirms the value. If the old value cannot be saved, nothing is written.

Use `--display NAME` if more than one external display is connected. The Dell U2723QX and U2723QE are known to be rated at 400 nits; for other monitors pass `--max-nits N`.

## How it works

- The built-in luminance is `IOMFBBrightnessLevel` from the I/O Registry divided by the current HDR headroom. HDR content raises the backlight, but ordinary white stays the same, so the division is needed.
- `BrightnessMilliNits` in the registry looks like the answer but holds factory constants that never change.
- The monitor's brightness is read and written over DDC/CI (VCP code 0x10).
- The mapping is a straight line from 0 to the monitor's rated maximum, moved at each end by the app's two sliders. Above that maximum it stays at 100%.
- The app looks at the built-in display 4 to 10 times a second while sync is on or the panel is open, and not at all otherwise. It writes only when the target changes, at most about 6 times a second, and reads the monitor back afterwards.

## Limits

- **Accuracy depends on calibration by eye.** The straight line is only a first guess: a monitor at 0% is not at 0 nits, and its real maximum differs from the rated one. The app's sliders under Advanced correct this; the command-line tool does not use them.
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
