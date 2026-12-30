<div align="center">
  <img src="Resources/icon/AppIcon.svg" alt="dispsync" width="160" />
  <h1>dispsync</h1>
  <p>
    <b>Keep your external monitor as bright as your MacBook</b>
  </p>
</div>

<hr />

☀️ **dispsync** is a macOS menu bar app that matches an external monitor to the built-in display. Change the brightness of your MacBook, and the monitor follows.

It matches the actual brightness in nits, not the slider percentage, so the two screens look alike.

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/panel/panel-sync-on-en-dark.png">
    <img src="docs/panel/panel-sync-on-en-light.png" alt="The dispsync panel, showing both displays in nits" width="320" />
  </picture>
</div>

## 🖥️ Requirements

- A MacBook with Apple silicon, macOS 14 or later
- A Dell U2723QX or U2723QE

Other monitors are not supported by the app yet.

## 🚀 Quick Start

There is no download yet. Build it with Xcode or its command line tools:

```bash
git clone https://github.com/yamadashy/dispsync.git
cd dispsync
./scripts/build-app.sh
open dist/dispsync.app
```

Click the icon in the menu bar and turn on **Sync Brightness**. Nothing is written to the monitor until you do.

If another app such as BetterDisplay also syncs the brightness, turn that off first.

## 📊 Usage

- **Restore Original Brightness** stops syncing and puts the monitor back as it was.
- The gear button opens the settings:
  - **Language**: English or Japanese, or the same as your Mac.
  - **Open at Login** starts dispsync with your Mac. Move the app to `/Applications` first.
  - **Match by Eye** fine-tunes the match, for bright and dark separately.

There is also a command line tool. See [docs/cli.md](docs/cli.md).

## 🔍 How it works

dispsync reads the built-in display's brightness from macOS and sets the monitor's over DDC/CI. The monitor's nits are an estimate from its rated maximum. Details are in [docs/how-it-works.md](docs/how-it-works.md).

## 📜 License

[MIT](LICENSE). The DDC/CI code is based on [m1ddc](https://github.com/waydabber/m1ddc); see [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES).
