# Hidden Bar

Too many icons in your menu bar? Hidden Bar puts one arrow there. Click it, and every icon on its left is gone. Click again, and they are back. Free and open source, with no ads and no account, and it collects no data.

<p>
<img src="img/readme/macos27-shown.png" width="100%" alt="A menu bar with two system monitors, a calendar, a coffee cup and a clipboard icon left of the Hidden Bar arrow">
<br><br>
<img src="img/readme/macos27-hidden.png" width="100%" alt="The same menu bar after a click: those icons are gone, the arrow and everything right of it stay">
</p>

<p>
<a href="https://github.com/consolelabs/hidden/releases/latest/download/Hidden-Bar-macos.zip"><img src="img/readme/get-github.svg" height="40" align="absmiddle" alt="Download from GitHub"></a>
<a href="#homebrew"><img src="img/readme/get-homebrew.svg" height="40" align="absmiddle" alt="Install with Homebrew"></a>
<a href="https://apps.apple.com/app/hidden-bar/id1452453066"><img src="img/readme/appstore.svg" height="40" align="absmiddle" alt="Download on the Mac App Store"></a>
<b>macOS&nbsp;13&nbsp;to&nbsp;26&nbsp;only</b>
</p>

**On macOS 27, take the download or Homebrew.** The App Store version hides nothing there.

- **Download** (3 MB, notarized by Apple): unzip it, drag it to Applications, open it.
- <a name="homebrew"></a>**Homebrew:** run this.

  ```sh
  brew install --cask hiddenbar
  ```

Then follow the part for your Mac: **[macOS 27](#macos-27)**, **[macOS 13 to 26](#macos-13-to-26)** or **[macOS 10.13 to 12](#macos-1013-to-12)**.

## macOS 27

**Did it stop hiding icons?** You may have the App Store version. Quit it, move it to the Trash, and install the download or Homebrew version. It offers to [import your settings](docs/MANUAL.md#switching-from-the-app-store-version).

1. Allow Accessibility when Hidden Bar asks. Without it, nothing hides.
2. Hold <kbd>⌘</kbd> and drag icons to the left of the arrow. The clock, Wi-Fi and other macOS icons always stay.
3. Click the arrow to hide them, and again to show them.

**Rather pick from a list?** Open Settings > Icons. To see an Always hidden app, Option-click the arrow.

<img src="img/readme/macos27-icons.png" width="680" alt="The Icons tab in Settings: a list of apps, each set to Visible or Hidden, with the menu for Maccy open on Visible, Hidden and Always hidden">

**Need one hidden icon?** Set a shortcut in Settings > General > Find a hidden icon. Press it, type a few letters, press Return.

<img src="img/readme/macos27-find.png" width="560" alt="A search panel under the arrow that lists four hidden apps: Itsycal, KeepingYouAwake, Maccy and Stats">

**Where is the `|` separator?** Gone on purpose. The arrow is the border now.

**Icons right of the arrow vanish too?** macOS 27 does that to Focus, Now Playing, Live Activities and apps outside Applications, such as the menu bar part of iStat Menus. [A pause switch](docs/macos27-known-limits.md) keeps them, but then nothing hides while they show.

**On the macOS 27.4 beta?** Hiding does not work, because Apple blocks it. Every icon stays visible. Follow [#646](https://github.com/consolelabs/hidden/issues/646).

## macOS 13 to 26

1. Hold <kbd>⌘</kbd> and drag icons to the left of the separator, `|`.
2. Click the arrow to hide them, and again to show them.

<img src="img/readme/macos26-shown.png" width="100%" alt="The menu bar on macOS 26: two system monitors, a clipboard icon and a coffee cup, then the separator, then the arrow">

**A new app's icon is missing?** Click the arrow, then <kbd>⌘</kbd>-drag the icon to the right of the separator, once per app.

**Still missing, on a MacBook with a notch?** Right-click the arrow and choose Show Notch Items. The App Store version does not have this.

## macOS 10.13 to 12

Get [version 1.10](https://github.com/consolelabs/hidden/releases/tag/v1.10), the last one for these systems.

## On every Mac

Icons hide again after 10 seconds. Settings > General changes that, adds a keyboard shortcut, and can show icons when you rest, scroll or shake the pointer on the menu bar.

Every setting is in [the manual](docs/MANUAL.md). Something wrong? Try [the fixes](docs/MANUAL.md#troubleshooting), then [open an issue](https://github.com/consolelabs/hidden/issues).

**Get it only from us:** this repository, [hidden.console.so](https://hidden.console.so), the Homebrew cask `hiddenbar` or the Mac App Store. `hiddenbar.app` is not our site.

To change the code, start with [CONTRIBUTING.md](CONTRIBUTING.md) and [how hiding works on each macOS](docs/ARCHITECTURE.md).

[MIT](LICENSE), by [Console Labs](https://console.so).
