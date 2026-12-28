# When something does not work

Start with this. It says what Padbar can and cannot control on your Mac:

```sh
/Applications/Padbar.app/Contents/MacOS/padbar check
```

The last line, the permission, is about the terminal that runs it, not about Padbar.

## Nothing happens when I hold the key

- **Look at the icon in the menu bar.** If it is dim, open it: either Padbar is paused or it is missing the permission.
- **The permission is on, but it still asks for it.** That is an old permission, from before an update. Remove it and allow Padbar again:

  ```sh
  tccutil reset Accessibility io.github.akamachinecode.padbar
  ```

- **Your keyboard has no right <kbd>⌘</kbd>, or sends another key.** Choose a different one in Settings.
- **Another app holds the same key.** Apps like Karabiner-Elements can change it before Padbar sees it.
- **A password field is active.** macOS hides the keyboard from every app until you leave it.

## macOS says that it cannot check Padbar

It is not notarized by Apple. Go to **System Settings › Privacy & Security** and choose **Open Anyway**, or use the [installer](install.md#from-the-terminal), which does not have this step.

## The brightness of my display does not change

External displays need DDC/CI. Turn it on in the display's own menu if it has that option. Some docks, KVM switches and DisplayLink adapters do not let it through. Then Padbar darkens the picture instead.

## The volume shows “—”

The output has no volume that Padbar can change. With a display, check DDC/CI as above. With an amplifier or an audio interface, use its own knob.

## The tabs or the chats do not appear

- The first time after opening the app, wait two seconds and open the panel again.
- The pictures need the screen recording permission, and only the tabs you have already looked at have one.
- An update of the app may have moved its list. [Tell us](https://github.com/akamachinecode/padbar/issues/new/choose) which app and which version.

## It got worse after a macOS update

Padbar uses private parts of macOS that can change. Run `check`, see if there is a [new version](https://github.com/akamachinecode/padbar/releases/latest), and if not, [open an issue](https://github.com/akamachinecode/padbar/issues/new/choose) with what `check` says.

## From the terminal

```sh
padbar                         # start (opening the app does the same)
padbar check                   # check the config, the trackpad, the displays and the permission
padbar run <control> [value]   # try a control: 0-100 for a slider, back or forward for steps
padbar touches                 # show what the trackpad reports for 10 seconds
padbar login <on|off>          # open Padbar at login, or stop doing it
padbar render <png> [page]     # draw the panel of a page into a file
padbar editor <png>            # draw the editor into a file
padbar version
```

`padbar` is `/Applications/Padbar.app/Contents/MacOS/padbar`. For the short name, add this to `~/.zshrc`:

```sh
alias padbar=/Applications/Padbar.app/Contents/MacOS/padbar
```
