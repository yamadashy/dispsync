# Step 1 report (2026-12-30, M5 Pro, macOS 27.0.1, DELL U2723QX)

## 1. Which number is the real SDR white?

**Neither `value` (381.8) nor `uncalMilliNits` (140).** Both are factory constants. The live number is `IOMFBBrightnessLevel` on the built-in (`disp0`) `IOMobileFramebufferShim`, in 16.16 fixed point, divided by the current HDR headroom.

Evidence that the two candidates are constants (very strong):
- The same registry node has `backlight-calibration-parameters`: `lMidPanel` 25021279 / 65536 = 381.79 and `lMidProduct` 9175040 / 65536 = 140.0.
- Both stayed the same while the brightness moved between about 1 and 539 nits.
- Others found the same on other Macs: [keydimmer #19](https://github.com/philzx/keydimmer/issues/19) (value only), [EyeCareAmber README](https://github.com/TzJ2006/EyeCareAmber) (both).

Evidence for `IOMFBBrightnessLevel` / headroom (strong, but no light meter was used):
- Once settled, it equals DisplayServices' linear brightness x 600, for example 539.44 = 0.89907 x 600. 600 is the top of the display's own `backlight-marketing-table`. The two can differ for a moment during fast changes.
- When HDR headroom rose to 1.2, the backlight rose from 497.3 to 596.8 while linear brightness did not move. 596.8 / 1.2 = 497.3. Without the division, HDR content would wrongly brighten the DELL.

This is not ambiguous, so there is no source flag. `status` and `watch` still show both candidates.

Not measured: actual light output. [macpow PR #29](https://github.com/k06a/macpow/pull/29) reports that the "slightly dim on battery" setting dims about 6% after this value, so it may read high on battery.

## 2. Do the values update live?

`IOMFBBrightnessLevel`, linear brightness and headroom do; `value` and `uncalMilliNits` do not. While `watch` ran, the brightness moved widely (about 8 to 539 nits). This tool did not cause it; whether it was the owner, automatic brightness or another app is unknown.

## 3. Rated maximum

400 cd/m2 (typical) for both models.
- U2723QX and U2723QE: [Dell user's guide](https://dl.dell.com/content/manual12109242-dell-u2723qe-monitor-user-s-guide.pdf?language=en-us), which covers both. Read directly.
- U2723QE: [Dell product page](https://www.dell.com/en-us/shop/dell-ultrasharp-27-4k-usb-c-hub-monitor-u2723qe/apd/210-bdpf/monitors-monitor-accessories). Seen through search results only.

## Real output

`status`, while HDR was on screen and the brightness was changing:

```
Built-in display
  SDR white:       297.9 nits   <- used
  backlight:       343.6 nits, HDR headroom 1.153
  cross-check:     301.6 nits (linear 0.5026 x 600)
  value:           381.8 nits (factory constant, not used)
  uncalMilliNits:  140.0 nits (factory constant, not used)
External display
  name:            DELL U2723QX
  brightness now:  66 of 100 (VCP 0x10)
  rated maximum:   400 nits
  target:          74 of 100
```

`once --dry-run`, at another moment:

```
dry run, nothing written. Would set DELL U2723QX: brightness 93 -> 100 of 100 for 539.4 nits (clamped: brighter than the monitor can go)
```

Tests: 10 run, 0 failures (mapping, and DDC packet bytes and replies).

## Not run

`once` without `--dry-run`, so **no DDC brightness write has ever been sent**. The packet bytes are unit-tested only. Also not tried: a U2723QE, two external displays, a closed lid, a monitor that does not answer DDC.

What could go wrong with the write:
- BetterDisplay's own sync is on and was moving the DELL during this work (95, 93, 0, 66). It will probably overwrite our value at the next brightness change, and could also change it between our write and the read-back, which `once` would report as a failure.
- The DELL may need longer than 100 ms before the read-back, giving a false "wrote X but reports Y".
- The monitor may ignore brightness writes in some of its modes, such as HDR.
- The match may look wrong, especially when dark: 0% on the DELL is not 0 nits. That is what calibration is for.
- To undo, run `status` first, note "brightness now", and set it back in the monitor's menu.

## Owner's check

```sh
cd /Users/yamadashy/ghq/github.com/yamadashy/nits-sync && swift build -c release
/Users/yamadashy/ghq/github.com/yamadashy/nits-sync/.build/release/nits-sync status
/Users/yamadashy/ghq/github.com/yamadashy/nits-sync/.build/release/nits-sync watch            # move the slider, then Ctrl-C
/Users/yamadashy/ghq/github.com/yamadashy/nits-sync/.build/release/nits-sync once --dry-run
# This one CHANGES the DELL's brightness. Set the built-in below 400 nits first, or it only clamps to 100.
/Users/yamadashy/ghq/github.com/yamadashy/nits-sync/.build/release/nits-sync once
```
