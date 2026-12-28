# AGENTS.md

Guidance for AI coding agents working on this repository (Claude Code, Codex, Cursor…).

## What this is

Padbar is a menu bar app for the Mac. While a key is held, the trackpad (or the arrows, the wheel and the mouse) moves the controls of a Liquid Glass panel: brightness of every display, volume, what is playing, and what the app in front has open. An editor changes the panel, and writes a JSON file that people also edit by hand.

Native Swift and SwiftUI, macOS 26 or later, Apple silicon, no dependencies, no network.

## Layout and commands

- `Sources/PadCore`: config, grid, fingers, shapes, the held key. Pure logic. It imports only Foundation, and nothing about the Mac goes in here.
- `Sources/CTrackpad`: the private APIs, in C, loaded with `dlopen`. When one is missing the function returns false.
- `Sources/PadbarKit`: what touches the system. `Controller` joins everything; `HUD` and `Tile` draw the panel; `Editor/` is the editor; `AppList` reads tabs, chats and folders through accessibility.
- `Resources`: `en.lproj/config.json` and `es.lproj/config.json` are the first config of a new user. They must be equal except for `name` and `label`, and be exactly what the editor would write.
- `assets/Padbar.icon`: the icon, a bar and a trackpad that make a P. It opens in Icon Composer, which comes with Xcode. The one in the menu bar is drawn in `Agent.swift`.
- `site`: the website (GitHub Pages). `scripts/site/build.mjs` makes `site/docs/` and `site/images/` from `docs/`; they are not committed.
- `swift build`, `swift test`. `scripts/build.sh` makes `build/Padbar.app`, `scripts/install.sh` installs it.
- `version.txt`, `CHANGELOG.md` and `.release-please-manifest.json` belong to release-please. Do not edit them.

## Rules

- Everything in the repo is public and in English, with British spelling (colour, favourites). Never commit names of clients, employers, private projects, computers or people, or the titles of someone's tabs and chats.
- Texts of the app go through `tr("…")` and need their Spanish in `Resources/es.lproj/Localizable.strings`. A test checks it. The command line and the log are in English only.
- Tests must not need a trackpad, a permission, a certain display or an app. `Controller` takes `showsPanel: false` and a function that receives the actions.
- When you look at real apps to read their lists, print counts, never names.
- After changing how something looks, run the tests with `PADBAR_SHOTS=folder` and look at the pictures. Glass only shows on the screen.
- `osascript` commands stay under 1000 characters: some security software blocks longer ones.
- Commits: Conventional Commits, signed off (`git commit -s`).
