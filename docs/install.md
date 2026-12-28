# Install Padbar

Padbar needs a Mac with **Apple silicon** and **macOS 26 or later**.

## From the terminal

```sh
curl -fsSL https://akamachinecode.github.io/padbar/install.sh | sh
```

It downloads the [latest release](https://github.com/akamachinecode/padbar/releases/latest), checks it against its checksum, puts it in Applications and opens it. Run it again to update. [Read the script](https://github.com/akamachinecode/padbar/blob/main/site/install.sh) first if you like.

## From the disk image

1. Download `Padbar-x.y.z.dmg` from the [latest release](https://github.com/akamachinecode/padbar/releases/latest), open it and drag Padbar to Applications.
2. Open Padbar. macOS says that it could not check it, because it is not notarized by Apple. Close that message.
3. Go to **System Settings › Privacy & Security**, scroll down and choose **Open Anyway**.

macOS asks this only for apps downloaded with a browser, so the installer above skips it.

## Allow it

Padbar needs one permission, to notice the key and to hold the pointer still while the trackpad is a panel. The window that opens the first time takes you there: **System Settings › Privacy & Security**, and then

| macOS | Name of the permission |
|---|---|
| 26 | Accessibility |
| 27.0 to 27.2 | Device Control and Data Access |
| 27.3 and later | System & App Protection Override |

Turn on Padbar and it starts by itself. Hold the right <kbd>⌘</kbd> and slide a finger on the trackpad.

Two more are optional, and macOS asks for them the first time they are needed:

- **Screen recording**, for the small pictures of your browser's tabs. Without it you get their titles.
- **Automation**, for the control that changes the volume of Spotify or Music without touching the rest.

[What it does with them](how-it-works.md#privacy).

## Open it at login

In Padbar's **Settings**, turn on **Open at login**. Or, from the terminal:

```sh
/Applications/Padbar.app/Contents/MacOS/padbar login on
```

## Update

Run the installer again, or replace the app with the one in the new disk image. Your controls stay as they are.

**macOS will ask for the permission again.** It ties the permission to the signature of the app, and without a paid Apple certificate every version has a different one. The installer clears the old permission for you. If you updated by hand and Padbar does not react:

```sh
tccutil reset Accessibility io.github.akamachinecode.padbar
```

Then open Padbar and allow it again.

## Uninstall

```sh
curl -fsSL https://akamachinecode.github.io/padbar/install.sh | sh -s -- --remove
```

Or quit it from its icon in the menu bar and drag it to the Trash. Your controls are in `~/.config/padbar`; delete that folder if you do not want them.

## Verify a download

Each release has a `checksums.txt`, and GitHub signs a proof that its files were built from this repository by its public workflow. With the [GitHub CLI](https://cli.github.com):

```sh
gh attestation verify Padbar-*.dmg --repo akamachinecode/padbar
```

## Build it yourself

With Xcode 26 or later:

```sh
git clone https://github.com/akamachinecode/padbar && cd padbar
scripts/install.sh
```

If your Mac has an Apple Development certificate (Xcode makes a free one when you sign in with your Apple Account), the build is signed with it and the permission survives the updates.
