<div align="center">
  <img src="swift/Resources/icon/AppIcon.svg" alt="Dispsync" width="160" />
  <h1>Dispsync</h1>
  <p>
    <b>Keep your external monitors as bright as your MacBook</b>
  </p>
</div>

<hr />

☀️ **Dispsync** is a macOS menu bar app that matches external monitors to the built-in display. Change the brightness of your MacBook, and the monitors follow.

For monitors it knows, it matches the actual brightness in nits, not the slider percentage, so the screens look alike. Other monitors follow the percentage.

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/panel/panel-sync-on-en-dark.png">
    <img src="docs/panel/panel-sync-on-en-light.png" alt="The Dispsync panel, showing both displays in nits" width="320" />
  </picture>
</div>

## 🖥️ Requirements

- A MacBook with Apple silicon, macOS 14 or later
- An external monitor that supports DDC/CI, turned on in the monitor's menu

Any such monitor should work by percentage. Matching in nits needs the monitor's maximum, which is known only for the Dell U2723QX and U2723QE. Only the U2723QX has been tried, and several monitors at once have not been tried on real hardware.

Many TVs, some hubs, AirPlay and DisplayLink do not support DDC/CI.

## 🚀 Quick Start

1. Download the `.zip` from [Releases](https://github.com/yamadashy/dispsync/releases) and unzip it.
2. Move `Dispsync.app` to `/Applications` and open it. macOS blocks it the first time; close the message without moving the app to the Trash.
3. Open **System Settings > Privacy & Security**, scroll down to **Security** and click **Open Anyway**. Confirm, and enter your login password if asked.

The button is there for about an hour after you try to open the app. You may need to repeat this after an update.

Dispsync is not signed with an Apple Developer ID and **not notarized**, so Apple has not checked it for malware. Open it only if you trust this repository, or build it yourself.

The first time a monitor is connected, Dispsync offers to match it to your MacBook in about a minute. Or click the icon in the menu bar and turn on **Sync Brightness**. Nothing is written to a monitor until you press **Start**, turn sync on or move that monitor’s slider.

If another app such as BetterDisplay also syncs the brightness, turn that off first.

### Build from source

With Xcode or its command line tools:

```bash
git clone https://github.com/yamadashy/dispsync.git
cd dispsync
./scripts/build-app.sh
open dist/Dispsync.app
```

## 📊 Usage

- The panel’s sliders set the built-in display’s brightness, and with sync off each monitor’s own.
- Turning sync off or quitting leaves the monitors at their current brightness.
- **Settings…** (⌘,) opens the settings:
  - **General**:
    - **Language**: English or Japanese, or the same as your Mac.
    - **Open at Login** starts Dispsync with your Mac. Move the app to `/Applications` first.
    - **Follow Automatic Brightness**: turn it off if the monitors should change only when you adjust your Mac’s brightness, not with the light around you. They still match your MacBook once after it wakes.
  - **Displays** has a page for each connected monitor. Its settings are remembered when you plug it in again:
    - **Match Color & Brightness**, also in the panel, guides you through both, full screen. Nothing is saved until you choose **Use These Settings**.
    - **Sync Based On**: by brightness in nits, or by percentage.
    - **Brightness** fine-tunes the match by eye, for bright and dark separately.
    - **Color** adjusts the monitor's color. **Match Color…** finds it for you: click the closest patch, three times. The sliders fine-tune it: warmer or cooler, greener or pinker.
  - **About Dispsync** has a button that checks GitHub for a newer version. Dispsync never checks by itself.

There is also a command line tool. See [docs/cli.md](docs/cli.md).

## 🔍 How it works

Dispsync reads the built-in display's brightness from macOS and sets each monitor's over DDC/CI. A monitor's nits are an estimate from its rated maximum. Details are in [docs/how-it-works.md](docs/how-it-works.md).

## 📜 License

[MIT](LICENSE). The DDC/CI code is based on [m1ddc](https://github.com/waydabber/m1ddc); see [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES).
