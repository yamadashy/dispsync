# Lyren version report (2026-12-30, M5 Pro)

Following changes works in Lyren alone. `lyren/nits.lyr` only runs `ioreg` and prints; nothing was written to a display.

## Run it

```sh
cd /Users/yamadashy/ghq/github.com/yamadashy/nits-sync/lyren && ./nits
```

Rebuild with `$(cat ~/ghq/github.com/ubugeeei-prod/lyren/.work/boot-path) build --dialect full nits.lyr --out nits`.

## Next to the Swift tool

Both ran at the same time. Nobody working on this moved the brightness; the level changed because HDR content came and went.

```
nits                                  Swift watch (some lines left out)
built-in 172.6 nits, monitor 43 %     17:17:02  SDR white 143.8  backlight 172.6  headroom 1.200
built-in 169.5 nits, monitor 42 %     17:17:54  SDR white 144.8  backlight 171.0  headroom 1.181
built-in 161.2 nits, monitor 40 %     17:17:55  SDR white 145.1  backlight 159.8  headroom 1.101
built-in 152.0 nits, monitor 38 %     17:17:56  SDR white 144.5  backlight 152.0  headroom 1.052
built-in 144.0 nits, monitor 36 %     17:17:57  SDR white 144.0  backlight 144.0  headroom 1.000
```

- It agrees with Swift's `backlight`, and with `SDR white` when the headroom is 1. The lines in the middle were read at slightly different moments.
- **With HDR on screen it is wrong for matching**: 43 % here, where 36 % is right. The slider had not moved. This has to be solved before this version may drive a monitor.
- `status` could not be compared: it ended with "no external display with a DDC connection was found".
- The mapping was compared with `Mapping.swift` for every level from 1 to 30,000,000. Four levels differ by 1 %, which fits floating-point rounding of exact halves in Swift.

## Tests

`lyren/test.sh` passes: 19 canned readings through a stand-in `ioreg`. They cover no change, jitter, a change, 400 nits, 539 nits (100 %), no disp0, disp0 without a level, garbage, a bad or too large number, cut-off output, bytes that are no text, a failed `ioreg`, 0 nits, and recovery. Errors are printed once and it keeps trying.

`reject.lyr` (the limit raised to 27,000,000) is refused with N30. The proof is exact: a limit of 26,345,471 builds and 26,345,472, the first level that would give 101, is refused.

Ctrl-C in a terminal, and SIGINT to the program alone: 24 stops at different moments, no process left. It ends by the signal, in about 1 ms.

## Numbers

| | |
| --- | --- |
| Interval | 0.5 s plus the `ioreg` run |
| Threshold | 1 nit from the last printed level |
| CPU, with child processes | 5.3 % of one core over 40 s, including the measuring itself (Swift `watch`: 0.2 %) |
| Memory | 2.6 MB, constant over 40 s |
| Source | 87 lines |
| Program | 498,184 bytes, plus 2.3 MB of build cache in `lyren/.work`; both git-ignored |

Almost all the CPU is `ioreg`, about 35 ms per run. `ioreg -rn disp0 -d 2` would take about a third less; it was not used, to stay with the tested command.

The threshold means the last line can be up to 1 nit old, so the percentage can be 1 off near a rounding edge.

## Lyren

- No workaround was needed. `process.sleep` in the standard library waits without a child process. The endless loop is a function that calls itself, with the effect `diverge`.
- Lyren here has no way in this program to call the macOS function for the HDR headroom; whether the language can call C functions was not looked into.
- Two bugs in the starting `nits.lyr`, not in Lyren, are fixed: it cut off instead of rounding (35 % where Swift says 36), and took the level of an external display if disp0 had none.
- No Lyren defect or proof hole was found.

Version: `9e61f1baaab0545d2516c70ed95019971283d3fa99079042d02769879cdbb7b7`.

## Not verified

A brightness change by the slider, a closed lid, sleep and wake, an `ioreg` that hangs (the program would wait silently), and runs longer than about a minute.
