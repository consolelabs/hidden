<div align="center">

<img src="img/icon_512@2x.png" alt="Hidden Bar icon" width="128">

# Hidden Bar

Hide the menu bar icons you do not need, and show them again with one click. Free, for macOS.

[![Release](https://img.shields.io/github/v/release/consolelabs/hidden?label=release)](https://github.com/consolelabs/hidden/releases/latest)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple)](#install)
[![CI](https://github.com/consolelabs/hidden/actions/workflows/ci.yml/badge.svg?branch=develop)](https://github.com/consolelabs/hidden/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<img src="img/hero.gif" alt="The menu bar: a click on the arrow shows the hidden icons, another click hides them" width="960">

</div>

## Why Hidden Bar

- **One arrow, and nothing new to learn.** Put icons left of it, click, and they are gone.
- **Small.** The download is about 3 MB.
- **Free and open source.** No ads, no account, and it collects no data.
- **Works on macOS 27.** Apple changed the menu bar there; the Homebrew and GitHub build hides icons the new way.
- **In 15 languages**, from Arabic to Vietnamese.

## Install

```sh
brew install --cask hiddenbar
```

Or [download the latest release](https://github.com/consolelabs/hidden/releases/latest), drag Hidden Bar to Applications and open it. The app is notarized by Apple.

It is also on the [Mac App Store](https://apps.apple.com/app/hidden-bar/id1452453066), for macOS 13 to 26. **On macOS 27, use Homebrew or the download:** the App Store sandbox does not let the app hide icons there.

| Your Mac | Get it from |
|---|---|
| macOS 27 | Homebrew or GitHub |
| macOS 13 to 26 | Homebrew, GitHub or the App Store |
| macOS 10.13 to 12 | [Version 1.10](https://github.com/consolelabs/hidden/releases/tag/v1.10), the last one for these systems |

Coming from the App Store version? Quit it and move it to the Trash first. The new copy offers to import your settings: [how to switch](docs/MANUAL.md#switching-from-the-app-store-version).

> [!IMPORTANT]
> Console Labs publishes Hidden Bar only through [hidden.console.so](https://hidden.console.so), GitHub Releases, the Homebrew cask `hiddenbar` and the Mac App Store. Any other site, for example `hiddenbar.app`, is not ours.

## Use it

1. Hold `⌘` and drag an icon to the left of the separator `|`. On macOS 27 there is no separator: drag it to the left of the arrow.
2. Click the arrow to hide those icons. Click it again to show them.
3. Option-click the arrow for the always-hidden section, a second group that stays hidden when the others show. Turn it on in Settings first.

On macOS 27, Hidden Bar asks for the Accessibility permission. It needs it to see where your icons are.

## What it does

| You want to | How |
|---|---|
| Hide icons again by themselves | After 5 seconds to 1 minute, or never |
| Show icons without the arrow | A keyboard shortcut, or rest the pointer, scroll or shake it on the menu bar |
| Change the look | Arrow, chevron, dot or line, and a faded arrow while icons are hidden |
| Start with your Mac | Open Hidden Bar at login |

With the Homebrew or GitHub build on macOS 27 you can also:

- **Choose for each app** if it is visible, hidden or always hidden, in a list.
- **Find a hidden icon** by name and open its menu from the keyboard.
- **Decide about new apps:** show, hide, or ask you once.
- **Present:** hide every app icon while you share your screen, and keep sensitive apps hidden.

<p align="center"><img src="img/store/3-settings.png" alt="The General tab of the Settings window, with a drawing of the three sections of the menu bar" width="640"></p>

## Known limits

- macOS 27 hides some items whenever any app hides icons: Focus, Now Playing, Live Activities, and apps that run from outside `/Applications`. A pause switch helps: [what stays hidden and why](docs/macos27-known-limits.md).
- On the macOS 27.4 beta, macOS can refuse to hide icons. Hidden Bar then says so and keeps every icon visible ([#646](https://github.com/consolelabs/hidden/issues/646)).
- On a MacBook with a notch, macOS does not draw icons that do not fit. The [manual](docs/MANUAL.md#troubleshooting) says how to reach them.

Every setting, the Terminal-only options and more fixes: [the manual](docs/MANUAL.md).

## For developers

Hidden Bar is a Swift app. Open `Hidden Bar.xcodeproj` in Xcode, and run the unit tests with:

```sh
scripts/test.sh --unit-only
```

- [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md): how to send a change. The default branch is `develop`.
- [Architecture](docs/ARCHITECTURE.md): how hiding works on each macOS.
- [Runbook](docs/RUNBOOK.md): build, check and release.

Thank you to [everyone who has contributed](https://github.com/consolelabs/hidden/graphs/contributors), and to the people who translate Hidden Bar.

## More small Mac apps

[Blurred](https://blurred.console.so) dims the windows you are not using. [VimMotion](https://github.com/consolelabs/VimMotionApp) presses any button from the keyboard. [Hacker Bar](https://hackerbar.console.so) puts Hacker News in the menu bar. [Spacedown](https://spacedown.console.so) shows Markdown in Quick Look.

## License

[MIT](LICENSE). Made by [Console Labs](https://console.so).
