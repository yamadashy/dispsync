# Lyren version

Parts of Dispsync in the Lyren language: three commands, and the engine that is to replace `SyncEngine.swift` step by step ([issue 3](https://github.com/yamadashy/dispsync/issues/3)). The app uses that only behind a hidden switch, see [below](#the-engine-of-the-app).

- `nits` prints the built-in display's nits and the value a 400-nit monitor would get in the nits mode. It never writes to a display.
- `monitor` reads the brightness of an external monitor over DDC/CI, and can set it.
- `follow` keeps one monitor in step with the built-in display until Ctrl-C, and then puts its first brightness back.

| Folder | What is in it |
| --- | --- |
| [app/](app) | The programs, in Lyren |
| [native/](native) | A helper in C and a script, for what is not Lyren |
| [tests/](tests) | The tests. Some read the tables in [fixtures/](../fixtures), as the Swift tests do |

## Build

It needs Lyren `cd23f449fdd624523e58aeeafa9e75eec2bfd5d39f05c04344fdb70034d14704` (main, 2 January 2027) on Apple silicon. Older versions refuse the programs, and newer ones may. There is no Mac download, so build it in a folder of its own (about 30 seconds, 300 MB, needs Xcode's command line tools):

```sh
git clone https://github.com/lyren-lang/lyren.git && cd lyren
git checkout cd23f449fdd624523e58aeeafa9e75eec2bfd5d39f05c04344fdb70034d14704
./x boot
cat .work/boot-path   # PATH_TO_LYR below
```

Then, in the root of this repository:

```sh
scripts/lyren-build.sh PATH_TO_LYR          # into lyren/bin
DISPSYNC_LYREN=PATH_TO_LYR scripts/build-app.sh   # the app with the engine in it
scripts/lyren-test.sh PATH_TO_LYR           # all tests, needs no display
scripts/lyren-compare.sh PATH_TO_LYR        # many fixed inputs, against Swift; needs no display
scripts/lyren-compare.sh PATH_TO_LYR live   # reads the real displays, against `dispsync status`
```

In this folder, `LYREN_LD=$PWD/native/ld.sh PATH_TO_LYR task check` builds and tests what is Lyren, and `PATH_TO_LYR test tests/percent.lyr` runs one file.

## Use

```sh
export PATH="$PWD/lyren/bin:$PATH"   # they look for their helpers there
nits                                 # follows the brightness, Ctrl-C to stop
nits once 28.88 11.59                # one reading, with the app's Bright and Dark
monitor                              # DELL U2723QX: brightness 89 of 100
monitor dell                         # a part of the name, if there are several
monitor would-set 50                 # prints the bytes that would set 50, sends nothing
monitor set 50                       # CHANGES the brightness, and reads it back
monitor put-back 50                  # the same for an old brightness, also if the monitor is above its maximum now
scripts/lyren-try-set.sh PATH_TO_LYR # CHANGES the real Dell by 5 and puts it back
follow --dry-run                     # follows, and only says what it would send
follow dell                          # CHANGES the brightness until Ctrl-C
follow 28.88 11.59 dell              # the same with the app's Bright and Dark
scripts/lyren-try-follow.sh PATH_TO_LYR   # CHANGES the real Dell for 30 seconds and puts it back
```

Quit the Dispsync app before all that change something, since it writes to the monitor too. `follow` does not start while the app runs, except as a dry run. `set` does not save the old value, it only prints it.

A monitor that reports more than its own maximum, such as 101 of 100, could not be put back there. So `monitor set` refuses to change it, and `follow` leaves it alone, says why, and asks it again after 2 to 30 seconds. If that happens after the first change, `follow` sends nothing more until the monitor is within its maximum, and still puts the first brightness back at the end.

With `--verbose`, `follow` also says what it reads.

## The engine of the app

`sync` (`dispsync-sync` in the app) reads the built-in display, talks to the monitors and keeps all state by itself. It is one process that calls macOS directly and starts no commands. The app only tells it what the owner does, and shows its status ([SyncProgram.swift](../swift/Sources/NitsCore/SyncProgram.swift)).

To try it, build the app as above, install it, and then:

```sh
defaults write io.github.yamadashy.dispsync usesLyren -bool YES   # and open Dispsync again
defaults delete io.github.yamadashy.dispsync usesLyren            # back to Swift, and open it again
```

With `--no-write`, which changes nothing, the app has settings of its own. There, add `-usesLyren YES` behind it.

One engine runs for as long as the app does, never both. Only the guided setup is still missing in the engine in Lyren. It is turned off in the panel and the settings, which say so. Without the engine in the app, the panel says that it keeps stopping.

The app and the engine talk in lines. The app says:

| Line | |
| --- | --- |
| `sync on`, `sync off` | On also takes up a monitor again that was left alone |
| `panel on`, `panel off` | Whether the panel or the settings show the monitors, which are then read every 2 seconds |
| `settings KEY nits BRIGHT DARK BRIGHT DARK`, `settings KEY percent …` | Of the monitors with this key: whether they go by nits or by percentage, and **Bright** and **Dark** for nits and then for percentage. A model that is not known goes by percentage anyway. With a line that it cannot read, the engine leaves these monitors alone |
| `displays` | Displays have come or gone |
| `left ID` | Before the engine was started again, something else kept changing this monitor. So it stays left alone until the next `sync on` or `sync off` |
| `sleep`, `wake` | |
| `slide built-in N` | The owner puts the slider of the built-in display to N of 10,000 |
| `slide monitor N ID` | The same for this monitor, in its own units. It counts only without sync |
| `sensor on`, `sensor off` | Whether the monitors follow all changes of the built-in display, or only the owner's |
| `owner moves`, `owner done`, `reported` | macOS says that the owner changes the brightness, has just finished, or that it has changed for whatever reason. The app listens to this only after `sensor off` |

The engine says:

| Line | |
| --- | --- |
| `settings KEY known`, `settings KEY unknown` | It needs the settings of this monitor, and whether its model is known |
| `status {"lines":3,"syncOn":true,"canTellUserChanges":true,"nits":200,"monitors":[…]}` | When something has changed. While neither the panel nor the settings are open, numbers alone do not count, but a status always has the newest. `lines` is how many lines it had read, so that the app knows a status from before its last `sync`. `canTellUserChanges` is false once macOS has not reported some changes |

A slider that is dragged gives up to 60 lines a second, and macOS reports up to 120 changes. So the app says the first of a kind at once and then only the newest after a while, and always the last. The app listens to macOS, and not the engine, since that takes a block of Objective-C, and C cannot call Lyren yet.

By nits the monitor follows the light of the built-in display, and by percentage its slider. Both are a level and what 100 % of it is, so the same formula and the same proofs are for both ([percent.lyr](app/percent.lyr)). Reading the slider takes more time than all the rest of a look, so the engine does it only if one of its monitors goes by it, while somebody looks, or without the sensor.

With several monitors, each goes by its own mode and settings. Each also has its own memory of what was sent, when to ask it again, what its slider asks for, and whether something else keeps changing it. What follows one monitor gets only that, and can neither see nor change what belongs to another. Sync goes off once all monitors that are there were left alone. Two of one model without a serial number have the same settings, as in Swift, and are told apart by their ports.

One loop goes round all monitors. A task for each would gain nothing, since a program that calls C has only one thread on macOS: a timer of 50 ms goes off after 301 ms if another task is in a call of 300 ms. So the loop asks one monitor once and sends the value that follows from the answer, and then reads the lines of the app and the built-in display again before it turns to the next one. That takes about 0.1 s, also if a monitor does not answer. A change for one monitor can still have to wait until each of the others was asked once. Swift asks such a monitor up to four times in a row, and the others, the sliders and the built-in display wait. In the made-up days it once heard nothing for 484 ms with one monitor and for 967 ms with two, and the engine in Lyren never for more than 102 ms.

Without the sensor, [held.lyr](app/held.lyr) decides what the monitors are matched to. It has the rules of Swift, also for the seconds after the display came back, and for a macOS that reports nothing. What the slider of a monitor asks for goes through [policy.lyr](app/policy.lyr) like all that sync sends. Nothing that a monitor shows then is a conflict, since it is its owner's.

The engine ends when the app is gone, and starts no new change from then on. It also ends itself if a call of macOS takes longer than 10 seconds. The app starts it again after 1, 2, 4 … 30 seconds and tells it all it needs. After three failures in a row the panel says so.

[i2c.lyr](app/i2c.lyr) is the gate to the monitors, in place of `ddc.c`. Only it names the functions of macOS that send and read, and it knows only the two requests for the brightness. A connection keeps the last reply of its own monitor, which no other file can put in or change. A value is only sent with the proof that it is within the maximum in that reply, and after the bytes were built a second time and are the same. Before each request the engine looks whether the same monitor is still on that port, as Swift does. After a request that failed it makes a new connection for the next one. Setting the built-in display is a request of its own, and only [slider.lyr](app/slider.lyr) names the function for it.

What differs from Swift, besides what is missing:

- A monitor that reports more than its maximum is left alone, also while syncing, and has no slider.
- A value that lies exactly between two goes up. Swift uses floating point and gives the lower one for some of them: half of 255 with Bright -2 and Dark 2 is 128 here and 127 in Swift. A slider below 1/256 is rounded up to a whole part of 2^31 first, which can count there.
- Without the sensor, a slider that could not be read when the owner was last at it is taken from a later look. Swift then leaves a monitor by percentage as it is until the owner moves the brightness again, and does not say so.
- When the engine was started again, it does not remember that something else has changed the monitor once before. Without the sensor it then matches the monitor to the built-in display as it is at that moment.
- A monitor that cannot be opened shows as one that does not answer. Swift leaves it out.
- After the built-in display was off, or did not say where the slider is that a monitor by percentage needs, it reads the monitor before it sends something.
- It looks at the built-in display again for each monitor that it asks, and Swift once for all. So while that display goes dark, two monitors can keep another last value than in Swift, by a few steps.

`lyren-compare.sh` takes both engines through the same 1,400 made-up days with one, two or three monitors, half of them with an owner who uses the keys and the sliders and mostly without the sensor ([stories.swift](tests/stories.swift)). [sync.py](tests/sync.py) runs the program itself on a pretended Mac.

## What is not Lyren

- [ddc.c](native/ddc.c) carries the bytes to the monitor and back. It takes only the two requests for the brightness, builds the bytes again from the value, and refuses all others. Lyren can link IOKit now, but the calls take raw pointers, which it does not check. So this stays a small gate of its own, which the tests run with a pretended IOKit.
- [follow.sh](native/follow.sh) is the command `follow`. The program (`dispsync-follow`) ends on SIGINT, SIGTERM and SIGHUP (a closed terminal) itself, and puts the brightness back, also if nobody can read its output any more. It runs in a process group of its own, since Ctrl-C would otherwise cut a request to the monitor short. So the terminal does not reach it, and the script passes the signals on. SIGQUIT, which Lyren does not know, becomes SIGTERM. If the program ended without putting the brightness back, for example because it ran out of memory, the script does it. If the script is killed, the program puts it back.
- [ld.sh](native/ld.sh) is the linker of macOS with one more folder to look in. The functions for the brightness of the built-in display are in DisplayServices, one of Apple's private frameworks. Lyren can name a framework but not say where it is, so without this the build of `sync` ends with `framework 'DisplayServices' not found`. Our scripts set `LYREN_LD` to it.
- `ioreg`, a tool of macOS, reads the backlight level and lists the monitors.

## What is proved

The build refuses a program that breaks one of these. `lyren-test.sh` checks that with 52 changes.

- The percentage for the monitor is the right one, cut off at 0 and 100, and nothing on the way overflows. It is a fraction, so nothing is rounded there ([percent.lyr](app/percent.lyr), [answer.lyr](app/answer.lyr)).
- What is calculated from that is the value to the nearest for any maximum up to 65,535, and never above the maximum. This is the only rounding. That the function hands on what it has proved is only tested, as the type of its result says no more than the order of two values ([percent.lyr](app/percent.lyr)).
- Neither ever falls as the display gets brighter, for the same **Bright**, **Dark**, maximum, and headroom ([never_falls.lyr](app/never_falls.lyr)).
- A value in a request to set the brightness is at most the maximum given with it, and the retries end ([ddc.lyr](app/ddc.lyr), [bus.lyr](app/bus.lyr)).
- `follow` sends no value that the monitor should have already, none above the maximum, none while that value is above it, and none less than 150 ms after the last one ([policy.lyr](app/policy.lyr)). What the monitor should have, its maximum and the time since the last value come from the state, which no other file can read or change. `follow` can only tell it what happened and what time it is, or start again with a new one. That it does this rightly is only tested. The first brightness at the end does not wait 150 ms.
- While the built-in display is off, and before it was seen at all, there is no light and no slider for [policy.lyr](app/policy.lyr), so no value can be calculated from them. That it gets the right ones, and the right maximum, is only tested.
- What only reads does not change the monitor by mistake. A change is an effect of its own, `change_brightness`, which stands in the type of each function that makes one, also through others ([bus.lyr](app/bus.lyr)). What `monitor` and `monitor would-set` run and the looks of `follow` do not have it. That `monitor` picks the right one of its functions is only tested.
- What only reads can start no other command either. `monitor` and the whole loop of `follow` ask for one of five reading commands by its name. They have no `process` in their type, with which they could start any ([mac.lyr](app/mac.lyr)).
- `follow --dry-run` is the same program with other answers to three requests: to change the brightness, and to write and to remove the file with the first one. So a new change in `follow` is not sent in a dry run either, without asking whether it is one ([follow.lyr](app/follow.lyr)).
- Once `follow` is in the part that runs after the first change, it ends only by putting the first brightness back, by leaving the monitor to something else, or by leaving it to `follow.sh`. A way out that is none of these is refused, and so is one by running out of memory. Nothing is sent before the first brightness was given to be kept in the file for `follow.sh` ([owed.lyr](app/owed.lyr)).
- A restore cannot try for ever. Each function in the type of which `diverge` is missing must be shown to end, and only the two loops that follow the displays and the start of the program have it ([follow.lyr](app/follow.lyr)). That it tries three times and does not begin again after them is only tested, and that the commands it waits for end is not proved.
- Nothing that `follow` says can end it, as `log` would after the terminal was closed. It goes on, and soon ends in the usual way ([follow.lyr](app/follow.lyr)). That it sends nothing but the first brightness after a line that nobody took is only tested.
- In the engine of the app, what only looks at the built-in display or for monitors cannot change one: `change` stands in the type of each function that makes one ([world.lyr](app/world.lyr), [syncing.lyr](app/syncing.lyr)). It follows the same [policy.lyr](app/policy.lyr) as `follow`, for each monitor, and so does what the owner asks for with its slider: not the value that it has, not above its maximum, and not within 150 ms of the last one.
- Following a display never moves the built-in one. That is an effect of its own too, `slide`, which only the functions have that carry out a line of the app, and its slider cannot go above 100 %.
- That its requests are answered rightly is only tested, and so is what the functions of macOS get, since Lyren does not check what is behind them. `lyren-test.sh` compares all that the program takes from macOS with a list, in which only `IOAVServiceWriteI2C` and `DisplayServicesSetBrightness` can change a display.
- What asks for a change can give no other value than the one in the request to compare with what the monitor reports afterwards ([bus.lyr](app/bus.lyr)). That `bus.lyr` compares the right ones is only tested.

These are about mistakes and are no lock. The start of each program still has `process`, and so has `nits`, so `lyren-test.sh` looks that only `mac.lyr` and `bus.lyr` name `dispsync-ddc`. What these two do with it is only tested, and nothing says that the commands on `PATH` are the right ones. That `follow` goes into the part after the first change, and that it leaves the monitor alone for the right reason, is only tested. And no type covers a crash or a `kill -9`. `follow.sh` does.

Only tested: that `share_of` passes on the numbers it was given, that readings and replies are parsed correctly, the helpers, and that the results agree with Swift. That the maximum is the one the monitor just reported is not proved either, but no other file can make a request, neither from a number of its own nor from bytes. It could still make a reply up.

A program that calls macOS directly is built in another way, which has a limit too: about 900 million machine instructions for one of its steps, `coda_lower`. `sync` takes 260 million. Beyond it the build stops and says that it is out of fuel. Giving the address of a local variable to macOS makes that step about ten times as long for the whole program, so [kit.lyr](app/kit.lyr) does not.

The prover has 23,040 steps for a whole program. `follow` also passes with 15,000, and `never_falls.lyr` with 16,000 but not with 15,000. So a small change in `answer.lyr` or `percent.lyr`, even in the order of the conditions, can make the build fail although the program is right. This is also why the proof is checked on its own.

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
- It gets no messages from macOS. It takes more than 5 seconds without a look for sleep.
- When something else keeps changing the brightness, it ends, and does not put the first brightness back.
- It leaves a monitor that reports more than its maximum alone. The app syncs it, since syncing puts nothing back at the end. Where Swift does put something back, in the guided setup and in `dispsync once`, it leaves such a monitor alone too.
- It looks for the app only when it starts, and then after every 1,000 looks at the displays.

`lyren-compare.sh` also runs [scenarios.txt](tests/scenarios.txt) through both. [scenarios_known.txt](tests/scenarios_known.txt) has the lines that differ.

For `nits`, `lyren-compare.sh` expects exactly the known differences: 181 values and 500 shown nits in 83,227 rows, most of them chosen at the edges, and none in the DDC/CI bytes. For other maximums and by percentage it calculates 392,460 values once more in fractions. Those of Lyren are all right, and 186 that lie exactly between two are one lower in Swift.
