# Lyren version

Prints the built-in display's nits and the value a 400-nit monitor would get in the nits mode. It never writes to a display.

Built with Lyren `893a624db6a71f6f5d44baaac2c15b95cb7bbba38508d66ffb9dd69766cb3361` (main, 30 December 2026) on Apple silicon. There is no Mac download, so build it in its own folder (about 30 seconds, 85 MB, needs Xcode's command line tools):

```sh
git clone https://github.com/ubugeeei-prod/lyren.git && cd lyren
git checkout 893a624db6a71f6f5d44baaac2c15b95cb7bbba38508d66ffb9dd69766cb3361
./x boot
cat .work/boot-path   # PATH_TO_LYR below
```

Then, in this folder:

```sh
./build.sh PATH_TO_LYR
PATH="$PWD:$PATH" ./nits                    # follows the brightness, Ctrl-C to stop
PATH="$PWD:$PATH" ./nits once 28.88 11.59   # one reading, with the app's Bright and Dark
PATH_TO_LYR test percent_test.lyr           # unit tests, also readings_test.lyr and rising_test.lyr
./test.sh PATH_TO_LYR                       # unit tests, refused changes and made-up readings
./compare.sh PATH_TO_LYR                    # about 83,000 fixed inputs, against Swift
./compare.sh PATH_TO_LYR live               # the real display, against `dispsync status`
```

## What is not Lyren

- [headroom.c](headroom.c) reads the HDR headroom with the function the Swift version uses, and prints it as a whole number. `nits` runs it as `dispsync-headroom`, so it must be on `PATH`. Without it `nits` reports an error.
- `ioreg`, a tool of macOS, reads the backlight level.

Lyren cannot replace the C part yet. It can call C functions that take and return integers, but the headroom is a float in a framework: floats and pointers in a call do not compile, and programs are linked with `libSystem` only.

## Differences from Swift

- `nits` calculates in whole numbers and rounds once. Swift uses floating point, so a value exactly between two percentages can fall to the lower one: at 58 nits Swift gives 14, `nits` 15.
- **Bright** and **Dark** are rounded to a millionth of a percent. This can move the value by 1 when it is that close to a rounding edge.
- A shown value halfway between two tenths is rounded up; Swift prints 0.25 as 0.2.
- The monitor is assumed to have 400 nits and values from 0 to 100. Swift reads its range over DDC/CI.
- The level and the headroom are read by two programs, one after the other, so they can disagree for a moment while HDR content comes or goes.

## What is proved

[percent.lyr](percent.lyr) calculates and [readings.lyr](readings.lyr) parses; [nits.lyr](nits.lyr) only runs programs and prints. `percent` returns an `answer` ([answer.lyr](answer.lyr)): the percentage together with the numbers it was calculated from. The build refuses an `answer` whose percentage is not the right one, rounded and cut off, so these hold for every percentage `nits` prints:

- It is from 0 to 100, and no sum or product on the way to it overflows.
- It never falls as the display gets brighter, for the same **Bright**, **Dark** and headroom. [never_falls.lyr](never_falls.lyr) proves this for any two answers with the same line and headroom; `build.sh` checks it before it builds `nits`.

Not proved, only tested: that `percent` passes on the level, line and headroom it was given (`percent_test.lyr`, `rising_test.lyr` with 100,000 random pairs), that the readings are parsed correctly, and that the result agrees with Swift (`compare.sh`).

The prover has 23,040 steps for a whole program, of which `nits` uses 18,696 and `never_falls.lyr` 19,383. It also splits only the latest two conditions with "or". So a small change in `answer.lyr` or `percent.lyr`, even in the order of the conditions, can make the build fail although the program is right.
