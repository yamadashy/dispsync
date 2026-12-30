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
./test.sh PATH_TO_LYR                       # made-up readings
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

The build proves that the value is from 0 to 100. That it never falls as the display gets brighter is not proved.
