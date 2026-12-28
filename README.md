<div align="center">

<img src="docs/images/icon.png" alt="" width="112" height="112">

# Padbar

**Hold a key and your trackpad becomes the controls.**

A free Mac app. Hold the right <kbd>⌘</kbd> and one finger moves the brightness of every display, the volume, what is playing, and the tabs and chats of the app in front. Let go, and it is a trackpad again.

[**Download**](https://akamachinecode.github.io/padbar/#download) · [Website](https://akamachinecode.github.io/padbar/) · [Docs](https://akamachinecode.github.io/padbar/docs/) · [Changelog](CHANGELOG.md)

[![Latest release](https://img.shields.io/github/v/release/akamachinecode/padbar?color=00869a&label=release)](https://github.com/akamachinecode/padbar/releases/latest)
[![CI](https://github.com/akamachinecode/padbar/actions/workflows/ci.yml/badge.svg)](https://github.com/akamachinecode/padbar/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-5b5e67)](LICENSE)
![macOS 26 or later](https://img.shields.io/badge/macOS-26%2B-5b5e67)

</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.webp">
  <img src="docs/images/panel-light.webp" alt="The panel: brightness and volume at the sides, and what is playing, warmth, microphone and sound output in the middle">
</picture>

## What it does

- **Every display at once.** One slider moves the brightness of all of them, external ones too, and keeps the difference between them.
- **What is playing, in any app.** Also videos in the browser: pause, next, and a bar that jumps to any point.
- **It knows which app is in front.** Your browser's tabs in small pictures; channels in Slack; chats, camera and raise hand in Teams; folders in Outlook; and pages for Notion, Calendar, Reminders, Claude, T3 Code, Rex and [Portplane](https://github.com/akamachinecode/portplane).
- **The laptop can be closed.** The same panel works with the arrows, the wheel and the mouse.
- **You can change all of it.** Drag and stretch the controls in the editor, add shortcuts, commands or shapes you draw, and make a page for any app. It is all in one JSON file.
- **It never connects to the internet.** No accounts, no telemetry.

[Try it on the website](https://akamachinecode.github.io/padbar/), with a panel you can move.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/browser-dark.webp">
  <img src="docs/images/browser-light.webp" alt="The page of a browser, with its tabs in small pictures" width="49%">
</picture>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/teams-dark.webp">
  <img src="docs/images/teams-light.webp" alt="The page of Microsoft Teams, with the chats, the camera and the button to raise your hand" width="49%">
</picture>

## Install

You need a Mac with Apple silicon and macOS 26 or later.

```sh
curl -fsSL https://akamachinecode.github.io/padbar/install.sh | sh
```

Or download the [disk image](https://akamachinecode.github.io/padbar/#download). Padbar is not notarized by Apple, so with the disk image you have to choose **Open Anyway** in System Settings the first time.

Then allow it in the window that opens, hold the right <kbd>⌘</kbd> and slide a finger on the trackpad. The [install guide](https://akamachinecode.github.io/padbar/docs/) has every step, and how to update or remove it.

## Questions

<details>
<summary><b>Why does it need the Accessibility permission?</b></summary>

To notice that you hold the key, and to keep the pointer still while the trackpad is a panel. It reads the names of your tabs and chats with the same permission. They stay in memory, and nothing you type is stored. [More about privacy](docs/how-it-works.md#privacy).
</details>

<details>
<summary><b>Do my shortcuts with the right ⌘ still work?</b></summary>

Yes. The panel waits 0.15 seconds, and any other key closes it. You can also choose another key.
</details>

<details>
<summary><b>Does it work with a Magic Trackpad?</b></summary>

It should: Padbar reads every trackpad that macOS sees, but so far it has only been tried with the one in the laptop. [Tell us](https://github.com/akamachinecode/padbar/issues) how it goes. The keyboard and the mouse can be any.
</details>

<details>
<summary><b>Why does macOS ask for the permission again after an update?</b></summary>

macOS ties it to the signature of the app, and without a paid Apple certificate every version has a different one. The installer clears the old permission, so you only have to turn it on.
</details>

<details>
<summary><b>Why is it not in the App Store?</b></summary>

It uses [private parts of macOS](docs/how-it-works.md#private-apis) that the App Store does not accept: there is no public way to read the fingers on the trackpad.
</details>

## Status

Padbar is young (v0.x). It is made with a MacBook Pro and three external displays, and nobody has every display, keyboard and app: if something fails, [tell us](https://github.com/akamachinecode/padbar/issues). It speaks English and Spanish.

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md), and [AGENTS.md](AGENTS.md) for the map of the code.

```sh
git clone https://github.com/akamachinecode/padbar && cd padbar
swift test           # everything CI checks
scripts/install.sh   # builds it and installs it on this Mac
```

Report security problems in private: [SECURITY.md](SECURITY.md).

## License

[Apache-2.0](LICENSE). Padbar is not made by Apple, and the names of the apps belong to their owners.
