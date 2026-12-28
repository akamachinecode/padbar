# How it works

Padbar is a small native app in Swift, with no dependencies.

## From the key to the control

1. An event tap notices that the right <kbd>⌘</kbd> is held on its own. If any other key arrives within 0.15 seconds, it was a shortcut, and Padbar stays out of it.
2. While the panel is open, the tap keeps the pointer still and the trackpad gives the position of each finger, in millimetres. Padbar ignores palms and the fingers that were already there.
3. The place of the finger on the trackpad is its place on the panel. Sliders add up how far it moves, and the further away it is from the slider, the finer the steps.
4. When you let go of the key, the event tap goes back to only watching for it.

If you quit Padbar, or it stops for any reason, macOS removes the taps and the trackpad is as it always was.

## Private APIs

macOS has no public way to do some of this, so Padbar uses private ones:

| For | It uses |
|---|---|
| Reading the fingers and the vibration | MultitouchSupport |
| The brightness of Apple displays and the light of the keyboard | DisplayServices and CoreBrightness |
| The brightness and volume of external displays | DDC/CI, through IOAVService |
| Warmth | Night Shift, in CoreBrightness |
| What is playing | MediaRemote |

They load while Padbar runs. If a new macOS changes one, that control stops working and the others go on. `padbar check` says which. It is also why Padbar cannot be in the App Store.

## The lists of each app

Tabs, chats and folders are read through accessibility, the same way a screen reader does, and with the same permission. Portplane and Ardia give theirs with their own command. Web apps, such as Slack or Teams, do not prepare that information until something asks for it, so the first time takes about two seconds.

## Privacy

- **Padbar never connects to the internet.** It has no accounts, no telemetry and no update check.
- It watches the keyboard only to notice its key, the ones that move the panel, and whether another key means that you wanted a shortcut. It does not store or log what you type.
- The names of your tabs and chats, and the pictures of the pages, stay in memory and go when Padbar closes. The log never has them.
- It takes no pictures of private or incognito windows.
- `shell` actions run the commands you write in your config, as you. Look at a config before you use one from someone else.

The log is `~/Library/Logs/padbar.log`.

## The code

| Folder | What is in it |
|---|---|
| `Sources/PadCore` | The config, the grid, the gestures and the shapes. Pure logic, with nothing from Apple's frameworks. |
| `Sources/CTrackpad` | The private APIs, in C. |
| `Sources/PadbarKit` | What touches the system: event taps, sound, displays, windows, the apps, the panel and the editor. |
| `Sources/Padbar` | The executable. |
| `Resources` | The first config and the texts in Spanish. |
| `site`, `docs` | This website. |

[AGENTS.md](https://github.com/akamachinecode/padbar/blob/main/AGENTS.md) has the rules for changing it.
