# Lyren version

Parts of Dispsync in the Lyren language, as commands. The app does not use them.

- `nits` prints the built-in display's nits and the value a 400-nit monitor would get in the nits mode. It never writes to a display.
- `monitor` reads the brightness of an external monitor over DDC/CI, and can set it.
- `follow` keeps one monitor in step with the built-in display until Ctrl-C, and then puts its first brightness back.

| Folder | What is in it |
| --- | --- |
| [app/](app) | The programs, in Lyren |
| [native/](native) | Two helpers in C and two scripts, for what Lyren cannot do yet |
| [tests/](tests) | The tests. Some read the tables in [fixtures/](../fixtures), as the Swift tests do |

## Build

It needs Lyren `2d54294fb1a6c79d7d1e22b864c30c6e1887d57057adb8823a9d7b569f9e1713` (main, 31 December 2026) on Apple silicon. Older versions refuse the programs, and newer ones may. There is no Mac download, so build it in a folder of its own (about 30 seconds, 300 MB, needs Xcode's command line tools and a newer Bash than that of macOS, as from `brew install bash`):

```sh
git clone https://github.com/lyren-lang/lyren.git && cd lyren
git checkout 2d54294fb1a6c79d7d1e22b864c30c6e1887d57057adb8823a9d7b569f9e1713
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
follow --dry-run                     # follows, and only says what it would send
follow dell                          # CHANGES the brightness until Ctrl-C
follow 28.88 11.59 dell              # the same with the app's Bright and Dark
scripts/lyren-try-follow.sh PATH_TO_LYR   # CHANGES the real Dell for 30 seconds and puts it back
```

Quit the Dispsync app before all that change something, since it writes to the monitor too. `follow` does not start while the app runs, except as a dry run. `set` does not save the old value, it only prints it. With `--verbose`, `follow` also says what it reads.

## What is not Lyren

- [headroom.c](native/headroom.c) reads the HDR headroom with the function the Swift version uses, and prints it as a whole number. Lyren cannot take a float from a C function.
- [ddc.c](native/ddc.c) carries the bytes to the monitor and back, because Lyren cannot pass bytes to a C function or link IOKit. It takes only the two requests for the brightness, builds the bytes again from the value, and refuses all others.
- [follow.sh](native/follow.sh) is the command `follow`. It takes the signals, since Lyren cannot, and tells the program (`dispsync-follow`) to stop. If that ended without putting the brightness back, for example because it ran out of memory, this does it. If the script is killed, the program puts it back. A program in Lyren may also only do a fixed number of steps, so the script starts it again every few minutes, and it goes on where it was.
- [nits.sh](native/nits.sh) is the command `nits`. It starts the program (`dispsync-nits`) again about every six hours, for the same reason. The present reading is then printed once more.
- `ioreg`, a tool of macOS, reads the backlight level and lists the monitors.

## What is proved

The build refuses a program that breaks one of these. `lyren-test.sh` checks that with 17 changes.

- The percentage of `nits` is the right one, rounded and cut off at 0 and 100, and nothing on the way overflows ([percent.lyr](app/percent.lyr), [answer.lyr](app/answer.lyr)).
- It never falls as the display gets brighter, for the same **Bright**, **Dark** and headroom ([never_falls.lyr](app/never_falls.lyr)).
- A value in a request to set the brightness is at most the maximum given with it, and the retries end ([ddc.lyr](app/ddc.lyr), [bus.lyr](app/bus.lyr)).
- `follow` sends no value that the monitor should have already, none above the maximum, and none less than 150 ms after the last one ([policy.lyr](app/policy.lyr)). What the monitor should have, its maximum and the time come from the state, and that these are right is only tested.

Only tested: that `percent` passes on the numbers it was given, that readings and replies are parsed correctly, the C helpers, and that the results agree with Swift. That the maximum is the one the monitor just reported is not proved either, but no other file can build the request from a number of its own.

The prover has 23,040 steps for a whole program, and `never_falls.lyr` uses 19,319 of them. `follow` is the closest to the limit, with room for about two more small proofs. So a small change in `answer.lyr` or `percent.lyr`, even in the order of the conditions, can make the build fail although the program is right. This is also why the proof is checked on its own.

## Differences from Swift

- `nits` calculates in whole numbers and rounds once. Swift uses floating point, so a value exactly between two percentages can fall to the lower one: at 58 nits Swift gives 14, `nits` 15.
- **Bright** and **Dark** are rounded to a millionth of a percent. This can move the value by 1 when it is that close to a rounding edge.
- A shown value halfway between two tenths is rounded up; Swift prints 0.25 as 0.2.
- `nits` assumes a monitor with 400 nits and values from 0 to 100. Swift reads its range over DDC/CI.
- The level and the headroom are read by two programs, one after the other, so they can disagree for a moment while HDR content comes or goes.
- If one monitor has DDC/CI and another does not, `monitor` asks for a name, while `dispsync` picks the first kind by itself.

`follow` has the rules and times of `SyncEngine.swift`: at most one value in 150 ms, reading back, waiting longer after each failure, giving way when something else keeps changing the brightness, and reading again after sleep, a closed lid or a pulled cable. What differs:

- A value stays if a display 0.5 % darker or brighter would ask for it. Without that, readings that go back and forth at a rounding edge make Swift send about three values a second.
- It follows one monitor, in the nits mode with 400 nits. After its first answer it never moves on to another monitor.
- It does not read the monitor while the built-in display is off, only afterwards.
- A maximum other than 100 can give a value that differs by 1, since it rounds to a whole percentage first.
- It gets no messages from macOS. It takes more than 5 seconds without a look for sleep.
- When something else keeps changing the brightness, it ends, and does not put the first brightness back.
- It looks for the app only when it starts, and every few minutes when the script starts it again.

`lyren-compare.sh` also runs [scenarios.txt](tests/scenarios.txt) through both. [scenarios_known.txt](tests/scenarios_known.txt) has the lines that differ.

For `nits`, `lyren-compare.sh` expects exactly the known differences: 181 values and 500 shown nits in 83,227 rows, most of them chosen at the edges, and none in the DDC/CI bytes.
