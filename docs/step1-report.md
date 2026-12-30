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

`restore --dry-run`, with nothing saved (the real state now), and with a made-up saved value of 42 in a temporary home folder:

```
nits-sync: nothing to restore: no brightness is saved
dry run, nothing changed. DELL U2723QX is at 100; would set it back to 42 (saved 2026年12月30日 11:00)
```

Tests: 23 run, 0 failures (mapping, DDC packets, save and restore rules, read-back; the last two use a fake monitor).

## Not run

`once` and `restore` without `--dry-run`, so **no DDC brightness write has ever been sent**. Also not tried: a U2723QE, two external displays, a closed lid, a monitor that does not answer DDC.

Only a real write can show:
- whether the DELL accepts our packet at all, and in every mode (some monitors ignore brightness writes in HDR);
- whether it reports the new value within the one second we wait. If it is slower, the command wrongly says "did not take the value";
- whether `restore` really brings the old brightness back;
- how BetterDisplay's sync reacts. It was on and moving the DELL during this work, so it will probably overwrite our value at the next brightness change;
- how good the match looks. 0% on the DELL is not 0 nits, so expect it to be off, especially when dark. That is what calibration is for.

## Owner's check

Read-only first:

```sh
cd /Users/yamadashy/ghq/github.com/yamadashy/nits-sync && swift build -c release
/Users/yamadashy/ghq/github.com/yamadashy/nits-sync/.build/release/nits-sync status
/Users/yamadashy/ghq/github.com/yamadashy/nits-sync/.build/release/nits-sync watch            # move the slider, then Ctrl-C
/Users/yamadashy/ghq/github.com/yamadashy/nits-sync/.build/release/nits-sync once --dry-run
```

Then the real write:

1. For a fair test, turn off BetterDisplay's brightness sync yourself, or it may overwrite the value.
2. Set the built-in brightness so that `status` shows an SDR white below 400 nits. Above that the target is only clamped to 100, and `once` says it is not a useful match test.
3. Run these. Both CHANGE the DELL's brightness:

```sh
/Users/yamadashy/ghq/github.com/yamadashy/nits-sync/.build/release/nits-sync once      # prints the old value, then sets the new one
/Users/yamadashy/ghq/github.com/yamadashy/nits-sync/.build/release/nits-sync restore   # puts the old value back
```

`restore` goes back to the value from before the first `once`, however often `once` ran. If it fails, the value stays in `~/Library/Application Support/nits-sync/saved-brightness.json` and can be set in the monitor's own menu.
