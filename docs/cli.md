# Command line tool

The `dispsync` command does single steps of what the menu bar app does.

```sh
swift build --package-path swift -c release
swift/.build/release/dispsync status
```

| Command | What it does | Changes the monitor |
| --- | --- | --- |
| `status` | Shows both displays and the target value | No |
| `watch` | Prints a line when a built-in value changes. Ctrl-C to stop | No |
| `once --dry-run` | Shows what `once` would write | No |
| `once` | Sets the monitor to match, once | **Yes** |
| `restore --dry-run` | Shows what `restore` would write | No |
| `restore` | Puts the saved brightness back | **Yes** |

- `--display NAME` (`status`, `once`): part of the monitor's name. Needed if more than one external display is connected.
- `--max-nits N` (`status`, `once`): the monitor's maximum in nits. The Dell U2723QX and U2723QE are known to be 400. Other monitors need this option.

The tool does not use the app's **Brightness** adjustment.

## The saved value

Before its first write, `once` saves the monitor's old brightness in `~/Library/Application Support/dispsync/saved-brightness.json`. If the value cannot be saved, nothing is written. Nothing is written either if the monitor reports more than its own maximum, such as 101 of 100, because `restore` could not go back there.

The app neither reads nor writes this file. A value that an earlier version of the app saved there stays, and `restore` goes back to it. While the app is syncing, it undoes what `once` and `restore` write, so turn its sync off first.

Running `once` again keeps the first value, so `restore` always goes back to the original. `restore` removes the file once the monitor confirms the value. If it fails, the file stays.

## Tests

```sh
swift test
```

The tests need Xcode. They use no real display.
