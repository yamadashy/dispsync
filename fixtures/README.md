# Fixtures

Inputs with their expected answers. The tests of the Swift app ([FixtureTests.swift](../swift/Tests/NitsCoreTests/FixtureTests.swift)) and of the Lyren version ([mapping_table.lyr](../lyren/tests/mapping_table.lyr), [ddc_tables.lyr](../lyren/tests/ddc_tables.lyr)) both read them. Cells are separated by tabs, and `-` means none.

The answers come from the rules below and not from either program. [check-fixtures.py](../scripts/check-fixtures.py) works them out again with exact fractions. Run it after a change.

## mapping.tsv

The value for a monitor with 400 nits and values from 0 to 100.

- `level`: the built-in display's level as macOS gives it, in nits times 65536
- `headroom`: the HDR headroom times 2^23. Below 1 it counts as 1.
- `bright`, `dark`: the two adjustments in percent. Bright is limited to -70 to 100, Dark to -200 to 25.
- `percent`: `dark + (100 + bright - dark) * white / 400`, where `white` is level / headroom in nits. Rounded to the nearest, a half up, and cut off at 0 and 100.
- `nits`: `white` to a tenth, a half up
- `differs`: who gives another answer, and which one. There are only three reasons, and the script accepts no other:
  - `swift percent`: exactly halfway between two percentages, floating point can fall to the lower one.
  - `swift nits`: exactly halfway between two tenths, Swift prints the even one.
  - `lyren percent`: Lyren rounds Bright and Dark to a millionth of a percent, which matters this close to an edge.

## ddc-replies.tsv

What a reply to "how bright are you" means: `NOW MAXIMUM`, `unsupported` or `invalid`. A good reply is `6e 88 02 RESULT 10 TYPE MAX MAX NOW NOW CHECKSUM`, with the high byte first. The checksum is the XOR of `50`, `6e`, `88` and the bytes from `02` on. Some monitors send `51` in place of `88`. Result 0 is an answer, 1 means unsupported. A maximum of 0 is no answer.

## ddc-requests.tsv

The request that sets the brightness to `value` after this `reply`: `84 03 10 VALUE VALUE CHECKSUM`, or `none` if the reply is not good, its maximum is lower, or the monitor is above that maximum itself. It could not be put back there, so it is not changed. To put an older value back is still allowed then, which is not in this table. The checksum is the XOR of `6e`, `51` and the bytes before it. The first row is the request that reads the brightness.
