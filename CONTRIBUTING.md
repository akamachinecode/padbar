# Contributing to Padbar

Thanks for helping! The most useful things right now:

- **Try it with your apps, displays and keyboards**, and [say what fails](https://github.com/akamachinecode/padbar/issues/new/choose). Nobody has every monitor.
- **A page for an app you use.** Make it in the editor, and share the part of your `config.json` in a [Discussion](https://github.com/akamachinecode/padbar/discussions) or a pull request.
- **A translation.** Copy `Resources/es.lproj` to your language, and add it to `Resources/Info.plist` and to the test in `Tests/PadbarKitTests/TranslationTests.swift`.

## Set up

You need a Mac with Apple silicon, macOS 26 or later and Xcode 26 or later.

```sh
swift test               # everything CI checks
scripts/install.sh       # builds Padbar and installs it on this Mac
scripts/package.sh       # the .dmg and the .zip of a release, in dist/
scripts/pictures.sh      # makes the pictures of the README and the website again
```

`PADBAR_SHOTS=folder swift test` also leaves a picture of every screen in that folder. Look at them after changing how something looks.

The website needs Node 24 or later:

```sh
npm --prefix scripts/site ci
npm --prefix scripts/site run build     # then open site/index.html
```

[AGENTS.md](AGENTS.md) is the map of the code, for people and for coding agents.

## Rules

- **Everything is public and in English.** Never include names of clients, employers, private projects, computers or people, or the titles of your tabs and chats.
- **No dependencies** in the app, and nothing that connects to the internet.
- **A private API can disappear.** Load it while running, and let everything else work without it.

## Commits and pull requests

- The title of a pull request follows [Conventional Commits](https://www.conventionalcommits.org/) (`feat(editor): …`, `fix: …`, `docs: …`). It becomes the commit and the line in the changelog.
- Sign off every commit (`git commit -s`): it certifies the [Developer Certificate of Origin](https://developercertificate.org/). The project is licensed under [Apache-2.0](LICENSE); there is no CLA.
- Keep them small. For something large, open an issue or a Discussion first.

## Releases

Every change on `main` updates a release pull request with the next version and the changelog. Merging it publishes the release: the workflow builds, signs and uploads the files, and the website offers them right away.

Signing with an Apple certificate is optional. With these secrets in the repository the app is signed with a Developer ID and notarized, so macOS opens it without questions and keeps its permission after an update: `MACOS_CERTIFICATE` (the `.p12`, in base64), `MACOS_CERTIFICATE_PASSWORD`, `NOTARY_KEY` (the `.p8` of App Store Connect), `NOTARY_KEY_ID` and `NOTARY_ISSUER`.
