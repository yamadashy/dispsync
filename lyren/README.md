# Lyren version

Parts of Dispsync in the Lyren language, as commands. The app does not use them.

- `nits` prints the built-in display's nits and the value a 400-nit monitor would get in the nits mode. It never writes to a display.
- `monitor` reads the brightness of an external monitor over DDC/CI, and can set it.

| Folder | What is in it |
| --- | --- |
| [app/](app) | The programs, in Lyren |
| [native/](native) | Two helpers in C, for what Lyren cannot do yet |
| [tests/](tests) | The tests. Some read the tables in [fixtures/](../fixtures), as the Swift tests do |

## Build

It needs Lyren `893a624db6a71f6f5d44baaac2c15b95cb7bbba38508d66ffb9dd69766cb3361` (main, 30 December 2026) on Apple silicon. Newer versions refuse both programs. There is no Mac download, so build it in a folder of its own (about 30 seconds, 85 MB, needs Xcode's command line tools):

```sh
git clone https://github.com/lyren-lang/lyren.git && cd lyren
git checkout 893a624db6a71f6f5d44baaac2c15b95cb7bbba38508d66ffb9dd69766cb3361
./x boot
cat .work/boot-path   # PATH_TO_LYR below
```

Then, in the root of this repository:

```sh
scripts/lyren-build.sh PATH_TO_LYR          # into lyren/bin
scripts/lyren-test.sh PATH_TO_LYR           # all tests, needs no display
scripts/lyren-compare.sh PATH_TO_LYR        # many fixed inputs, against Swift; needs no display
scripts/lyren-compare.sh PATH_TO_LYR live   # reads the real displays, against `dispsync status`
```

In this folder, `PATH_TO_LYR task check` builds and tests what is Lyren, and `PATH_TO_LYR test tests/percent.lyr` runs one file.

## Use

```sh
export PATH="$PWD/lyren/bin:$PATH"   # they look for their helpers there
nits                                 # follows the brightness, Ctrl-C to stop
nits once 28.88 11.59                # one reading, with the app's Bright and Dark
monitor                              # DELL U2723QX: brightness 89 of 100
monitor dell                         # a part of the name, if there are several
monitor would-set 50                 # prints the bytes that would set 50, sends nothing
monitor set 50                       # CHANGES the brightness, and reads it back
scripts/lyren-try-set.sh PATH_TO_LYR # CHANGES the real Dell by 5 and puts it back
```

Quit the Dispsync app before the last two, since it writes to the monitor too. `set` does not save the old value, it only prints it.

## What is not Lyren

- [headroom.c](native/headroom.c) reads the HDR headroom with the function the Swift version uses, and prints it as a whole number. Lyren cannot take a float from a C function.
- [ddc.c](native/ddc.c) carries the bytes to the monitor and back, because Lyren cannot pass bytes to a C function or link IOKit. It takes only the two requests for the brightness, builds the bytes again from the value, and refuses all others.
- `ioreg`, a tool of macOS, reads the backlight level and lists the monitors.

## What is proved

The build refuses a program that breaks one of these. `lyren-test.sh` checks that with 14 changes.

- The percentage of `nits` is the right one, rounded and cut off at 0 and 100, and nothing on the way overflows ([percent.lyr](app/percent.lyr), [answer.lyr](app/answer.lyr)).
- It never falls as the display gets brighter, for the same **Bright**, **Dark** and headroom ([never_falls.lyr](app/never_falls.lyr)).
- A value in a request to set the brightness is at most the maximum given with it, and the retries end ([ddc.lyr](app/ddc.lyr), [monitor.lyr](app/monitor.lyr)).

Only tested: that `percent` passes on the numbers it was given, that readings and replies are parsed correctly, the C helpers, and that the results agree with Swift. That the maximum is the one the monitor just reported is not proved either, but no other file can build the request from a number of its own.

The prover has 23,040 steps for a whole program, of which `nits` uses 18,696 and `never_falls.lyr` 19,383. So a small change in `answer.lyr` or `percent.lyr`, even in the order of the conditions, can make the build fail although the program is right. This is also why the proof is checked on its own.

## Differences from Swift

- `nits` calculates in whole numbers and rounds once. Swift uses floating point, so a value exactly between two percentages can fall to the lower one: at 58 nits Swift gives 14, `nits` 15.
- **Bright** and **Dark** are rounded to a millionth of a percent. This can move the value by 1 when it is that close to a rounding edge.
- A shown value halfway between two tenths is rounded up; Swift prints 0.25 as 0.2.
- `nits` assumes a monitor with 400 nits and values from 0 to 100. Swift reads its range over DDC/CI.
- The level and the headroom are read by two programs, one after the other, so they can disagree for a moment while HDR content comes or goes.
- If one monitor has DDC/CI and another does not, `monitor` asks for a name, while `dispsync` picks the first kind by itself.

`lyren-compare.sh` expects exactly the known differences: 181 values and 500 shown nits in 83,227 rows, most of them chosen at the edges, and none in the DDC/CI bytes.
