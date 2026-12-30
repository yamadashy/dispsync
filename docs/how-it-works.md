# How it works

## The built-in display's nits

dispsync reads `IOMFBBrightnessLevel` of the built-in display (`disp0`) from the I/O Registry. It is in nits, in 16.16 fixed point. This is the backlight level, which rises while HDR content is on screen although ordinary white stays the same. So dispsync divides it by the current HDR headroom.

- `BrightnessMilliNits` in the registry (`value` and `uncalMilliNits`) looks like the answer, but holds factory calibration constants that do not change with the brightness. `status` and `watch` show them for comparison only.
- Once settled, the level matches the linear brightness from DisplayServices times the top of the display's `backlight-marketing-table`. The two can differ for a moment during fast changes.
- This was not checked with a light meter. [macpow](https://github.com/k06a/macpow/pull/29) reports that "Slightly dim the display on battery" dims the screen by about 6% after this value, so it may read high on battery.

## The monitor

The monitor's brightness is read and written over DDC/CI (VCP code 0x10). DDC/CI must be on in the monitor's menu. Some monitors ignore brightness writes in some modes, such as HDR.

The Dell U2723QX and U2723QE are rated at 400 nits typical ([user's guide](https://dl.dell.com/content/manual12109242-dell-u2723qe-monitor-user-s-guide.pdf?language=en-us)).

## Estimate and calibration

The first guess is a straight line: 0 nits is 0%, the rated maximum is 100%. Above the maximum the monitor stays at 100%.

It is only a guess. A monitor at 0% is not at 0 nits, and its real maximum differs from the rated one. So the nits shown for the monitor are an estimate, marked with `~`, and 0% is shown as **Minimum**.

**Match by Eye** in the settings moves each end of the line: set the built-in display bright and adjust **Bright**, then set it dark and adjust **Dark**.

## When it reads and writes

The app looks at the built-in display 4 to 10 times a second while sync is on or the panel is open, once a second while that display is off, and not at all otherwise. It writes only when the target changes, at most about 6 times a second, and reads the monitor back afterwards.

## The saved value and the one-monitor rule

Before the first write, the monitor's brightness is saved. **Restore Original Brightness** writes it back and, once the monitor confirms it, removes it.

While a value is saved, dispsync changes only that monitor, so the value is never applied to another one or lost. To give up the value instead, quit the app and delete `~/Library/Application Support/dispsync/saved-brightness.json`.

## Other apps

If something else changes the monitor twice within 10 minutes, the app turns its sync off and says so, rather than fight. Turn off brightness sync in the other app, such as BetterDisplay, then turn sync on again.

## Private APIs

dispsync uses private Apple APIs (IOAVService, DisplayServices, CoreDisplay) and undocumented registry keys. A macOS update can break it.

## Testing flags

Run these on `dist/dispsync.app/Contents/MacOS/dispsync`:

- `--no-write`: never writes to a monitor, saves a brightness or registers the login item. Quit a running copy first.
- `--render-panel DIR`: draws the panel and the settings window with made-up values into PNG files in an existing folder, and quits. It touches no display. Add `-AppleLanguages '(ja)'` for Japanese.

## Lyren experiment

[lyren/nits.lyr](../lyren/nits.lyr) is a display-only version in the Lyren language that prints the built-in nits and the matching value for a 400-nit monitor. It does not divide by the HDR headroom, so it reads too high while HDR content is on screen; `lyren/test.sh PATH_TO_LYR` tests it.
