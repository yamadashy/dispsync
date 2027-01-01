# How it works

## The built-in display's nits

Dispsync reads `IOMFBBrightnessLevel` of the built-in display (`disp0`) from the I/O Registry. It is in nits, in 16.16 fixed point. This is the backlight level, which rises while HDR content is on screen although ordinary white stays the same. So Dispsync divides it by the current HDR headroom.

- `BrightnessMilliNits` in the registry (`value` and `uncalMilliNits`) looks like the answer, but holds factory calibration constants that do not change with the brightness. `status` and `watch` show them for comparison only.
- Once settled, the level matches the linear brightness from DisplayServices times the top of the display's `backlight-marketing-table`. The two can differ for a moment during fast changes.
- This was not checked with a light meter. [macpow](https://github.com/k06a/macpow/pull/29) reports that "Slightly dim the display on battery" dims the screen by about 6% after this value, so it may read high on battery.

## The monitors

A monitor's brightness is read and written over DDC/CI (VCP code 0x10), up to the maximum the monitor reports, which is not always 100. DDC/CI must be on in the monitor's menu. Some monitors ignore brightness writes in some modes, such as HDR. Only a monitor that answers a brightness read is ever written to.

The Dell U2723QX and U2723QE are rated at 400 nits typical ([user's guide](https://dl.dell.com/content/manual12109242-dell-u2723qe-monitor-user-s-guide.pdf?language=en-us)).

## Nits and percentage

Each monitor is matched in one of two ways, chosen in the settings.

**Brightness (nits)**, the default, needs the monitor's rated maximum. The first guess is a straight line: 0 nits is 0%, the rated maximum is 100%. Above the maximum the monitor stays at 100%. It is only a guess: a monitor at 0% is not at 0 nits, and its real maximum differs from the rated one. So the nits shown for the monitor are an estimate, marked with `~`, and 0% is shown as **Minimum**.

**Percentage** gives the monitor the same percentage as the built-in display's brightness slider. The value comes from `DisplayServicesGetBrightness`, which HDR content does not move. It is not the linear brightness: a slider at 75% is about 37% of the maximum luminance.

A monitor whose maximum is not known is matched by percentage without changing the saved choice.

**Brightness** in the settings moves each end of the line: set the built-in display bright and adjust **Bright**, then set it dark and adjust **Dark**. Each monitor keeps its own values, separately for the two ways.

## Sliders

The built-in display's slider sets the same 0 to 1 value as the system's, through `DisplayServicesSetBrightness`, and with sync on the monitors follow as usual. It is hidden while that display is off or the lid is closed, but not when the slider itself has turned the display dark.

Each monitor has a slider only while sync is off, because sync would undo what it does. It writes the monitor's DDC/CI brightness, keeping only the newest value while the last write is recent. What it writes is not taken for another app's change when sync is turned on.

## Automatic brightness

With **Follow Automatic Brightness** on, the default, the monitors follow every change of the built-in display, also those by the light sensor. With it off, they follow only yours: the brightness keys, Control Center, System Settings and the panel's slider.

macOS tells the two apart itself. CoreBrightness, the private framework behind automatic brightness, sends `DisplayServicesUserBrightness` as soon as you change the brightness, and `DisplayServicesUserBrightnessCommit` about a second after the last change. It sends neither for the sensor. The app listens for them only while the setting is off, and this needs no permission. Between the two the monitors follow, and then they hold that brightness. If the second does not come, they hold after 2 seconds.

**After wake** or opening the lid with the setting off, the monitors match the built-in display once and then hold again. The app waits until the brightness has stood still for 2.5 seconds, because macOS and the sensor may still be moving it, but for 12 seconds at most. A key pressed meanwhile counts too. They also match once when you turn sync on or start the app.

If this macOS does not have these notifications, the setting cannot be turned off. If two changes in a row come without any notification, the monitors follow everything until the app is opened again.

## Color

The two sliders under **Color** change the monitor's white through its gamma table in macOS, not over DDC/CI. The monitor's own settings stay as they are. The adjustment belongs to the monitor: it is the same for both ways of matching, and applies whenever the app runs, with sync on or off. A monitor without DDC/CI is not in the settings, so it cannot be adjusted.

The app scales the table that is there, which may hold a calibration. The strongest colour stays at its level and the others are lowered, so nothing clips, but white gets a little darker. From a 6500 K white, the ends of the sliders come to about:

| End | White | Brightness |
|---|---|---|
| Warm | 5550 K | -9% |
| Cool | 7950 K | -17% |
| Green | greener | -3% |
| Pink | pinker | -8% |
| Cool and Pink | 8300 K, pinker | -24% |

These are calculated for an sRGB monitor with a gamma of 2.2, not measured. The brightness match does not make up for the darker white; use **Bright** for that.

On some Macs, reported for M5 Pro and M5 Max, macOS accepts the table but the picture does not change ([discussion](https://github.com/waydabber/BetterDisplay/discussions/5217)), and the app cannot detect this. On an M5 Pro with macOS 27.0.1, a Dell U2723QX did change.

With both sliders at 0 the app does not read or write the table at all. Setting them to 0 or quitting puts the old table back, on that monitor only. If the app crashes, macOS is expected to do so; if the tint stays, log out and in.

The table is applied again after wake and after a change of display, resolution or colour profile. It is not watched in between. So if another app such as f.lux writes its own table, that one stays, until one of these events or until a slider is moved.

### Match Color

**Match Color…** shows a plain grey, at 85%, on the built-in display and up to nine patches of that grey on the monitor: warmer to cooler from left to right, greener to pinker from top to bottom, with the present tint in the middle. Click the closest one, or use the arrow keys and Return. After three rounds the monitor shows the result over the whole screen, and only **Use This** saves it. Esc cancels, and so do sleep and a change of the displays.

- **Steps**: 12, 5 and 2 on the sliders' scale. From 0 they reach every tint in the range to within 1, and each round covers more than the round before can have left. A step of 2 is roughly the smallest difference one can see (about 0.001 in u′v′). At the end of the range the grid has fewer patches.
- **Brightness**: the patches of one round have the same calculated luminance, so only the colour differs. The result is shown as bright as the tint will make it.
- **Colours**: the patches are drawn in the monitor's own colour space, so macOS does not convert them. A tint that is already on stays on: the app reads the table, divides that tint out of what it draws, and writes nothing until **Use This**.
- It needs the built-in display on and neither screen mirrored. Brightness sync carries on meanwhile, and so do automatic brightness and True Tone.

## Match Color & Brightness

**Match Color & Brightness** in the settings opens a full-screen window on both screens and goes through the color (the three rounds of the picker above, and a check), a bright level and a dark level. Then it shows your own desktop again, with a small bar to compare with before.

**Color check.** After the third round, both screens show the same six ordinary colors, and the monitor has its new tint. Unlike the patches of the picker, which are raw values so that nothing converts the two whites, these go through each screen’s color profile, like your windows and photos. **Choose Again** goes back to the first round.

**Motion.** Patches, swatches and the bar move for less than about half a second, and nothing waits for it: a click during the motion gets the patch that is seen there. Only positions and opacity are animated, so the colors at the end are exact. The greys of the brightness steps are never animated. With **Reduce Motion** on, nothing moves.

**Levels.** The app sets the built-in display itself:

| Monitor | Bright | Dark |
|---|---|---|
| Matched in nits | 70% of its maximum (280 nits at 400) | 20% of its maximum (80 nits at 400) |
| Matched by percentage | 200 nits | 50 nits |

At 70% and 20%, the whole range of **Bright** or **Dark** alone fits between the monitor's 0% and 100%, so it has room both ways. Nearly any monitor reaches 200 nits, and text is still easy to read at 50. A Mac that cannot reach a level is compared at the closest it can.

**Solving for both.** **Bright** and **Dark** are the ends of the line, and each acts on every level between them. So in the dark step the line turns around the bright match, which stays as it was, and both values are worked out from the two matches. They can lie outside the range of the sliders in the settings.

**Holding the level.** Only the slider of the built-in display can be set, and the nits it gives differ between Macs. So the app moves it, measures, and moves it again. Until both displays are at rest, the screens say **Preparing the screens…** and the controls are off. Automatic brightness stays on; the app undoes its small steps on the slider before they can be seen. After a change by hand, or of more than about 12% for a second, it prepares the screens again.

**Keeping still.** While you compare, the monitor does not follow the built-in display: only the slider and the arrows move it. **Next** takes the level of the built-in display at that moment, from the last second’s readings, so a small drift is part of the match. (The readings wander by about 1% while HDR content comes or goes.)

**Following.** While a level is being prepared and in the last step, the monitor follows the built-in display, even with sync off. Other monitors are left as they are until it ends. **Use These Settings** saves and turns sync on.

**Putting back.** Any other way out restores the built-in brightness, the monitor's brightness and its tint; the settings were never changed. That covers Cancel, Esc, sleep, unplugging, mirroring, switching users and quitting. The old values are also saved while the setup runs, so after a crash the next launch puts them back, and an unplugged monitor gets its own when it returns while the app runs. A display that shows something the setup did not write is left alone.

A monitor that reports more than its own maximum, such as 101 of 100, could not be put back. The setup does not start on it, and the panel says why. Sync puts nothing back when it is turned off, so it changes such a monitor like any other.

**Opening by itself.** The setup opens once for each new monitor that answers over DDC/CI. To find one, the app reads the monitors for about 10 seconds after launch and after a change of displays. It waits while an app is in full screen or the screen is recorded or shared, as far as macOS tells. It does not open for a monitor with saved settings, nor, after an update, for the monitors first found then.

## When it reads and writes

The app looks at the built-in display 4 to 10 times a second while sync is on, the panel or settings are open or the guided setup runs, once a second while that display is off, and otherwise only for about 10 seconds after launch and after a change of displays. It writes to a monitor only when its target changes or its slider is moved, so nothing is written until you turn sync on, move that monitor's slider or start the guided setup. It writes at most about 6 times a second, and reads the monitor back afterwards.

## Several monitors

Every monitor that answers over DDC/CI is synced. One that does not answer is asked again, less and less often, up to every 30 seconds; the others carry on. A screen without a DDC/CI connection is only mentioned when there is no other monitor.

This was tested with fake monitors only, never with two real ones.

## Telling monitors apart

Settings are saved under a hash of the EDID vendor, model name and serial number, so a monitor is found again on another port or dock and after a reboot. The model name is used rather than the product code, which may differ between a monitor's inputs.

Without a serial number, monitors of the same model share their settings. They are still synced and stopped one by one.

A calibration saved before there were settings per monitor moves to the first known model connected.

Apart from the guided setup, the app does not remember the brightness a monitor had before. Turning sync off or quitting leaves the monitors as they are.

## Other apps

If something else changes a monitor twice within 10 minutes, the app stops syncing that monitor and says so, rather than fight. When no monitor is left to sync, it turns sync off. Turn off brightness sync in the other app, such as BetterDisplay, then turn sync off and on.

## Private APIs

Dispsync uses private Apple APIs (IOAVService, DisplayServices, CoreDisplay, CoreBrightness) and undocumented registry keys. A macOS update can break it.

## Testing flags

Run these on `dist/Dispsync.app/Contents/MacOS/dispsync`:

- `--no-write`: never writes to a monitor, sets the built-in display's brightness, touches a gamma table or registers the login item. It has its own settings, so the guided setup opens once there too, except with `--open-panel`. Quit a running copy first.
- `--render-panel DIR`: draws the panel, the settings window, the color picker and the guided setup with made-up values into PNG files in an existing folder, and quits. It touches no display. Add `-AppleLanguages '(ja)'` for Japanese.

## Lyren experiment

[lyren/app/nits.lyr](../lyren/app/nits.lyr) is a display-only version in the Lyren language. It prints the built-in nits, corrected for HDR, and the matching value for a 400-nit monitor. A small program beside it reads the HDR headroom. See [lyren/README.md](../lyren/README.md).
