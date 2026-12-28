# Use Padbar

Hold the right <kbd>⌘</kbd> and the panel appears. Let go and it is gone. In between, the trackpad is the panel: its left edge is the left edge of the panel, and so on, so after a day you will not look at it.

![The panel, with brightness, what is playing, warmth, microphone, sound output and volume](images/panel-light.webp)

Shortcuts with the right <kbd>⌘</kbd> still work: the panel waits 0.15 seconds, and any other key closes it.

## With the trackpad

- **Sliders** count how far your finger moves, not where you put it, so a touch never makes the volume jump. Move your finger away from the slider while you slide and it goes slower, to fine-tune.
- **Buttons** act when you lift your finger. Slide from one to another to choose, or slide off to cancel.
- **Lists** move one step every few millimetres, with a tap you can feel. Lift your finger and let go of the key to open the one you chose.
- **Two fingers** scroll and zoom, as always.

Palms, and fingers that were already resting there, do not count.

## With the keyboard and the mouse

For when the laptop is closed. Everything while you hold the right <kbd>⌘</kbd>:

| You | It |
|---|---|
| <kbd>↑</kbd> <kbd>↓</kbd> or the wheel | changes the highlighted control: the last one you used, or the volume |
| <kbd>←</kbd> <kbd>→</kbd> | goes to another control |
| move the mouse | points at a control; the real pointer stays where it is |
| click and drag | does the same as a finger |
| <kbd>↩</kbd> | presses the button, or accepts |
| let go of <kbd>⌘</kbd> | accepts and closes |
| <kbd>Escape</kbd> | closes and leaves things as they were |

## Keep it open

Tap the right <kbd>⌘</kbd> twice and the panel stays without holding the key. Another tap, <kbd>Escape</kbd> or 20 seconds without using it close it.

## The controls

- **Brightness** moves all your displays at once and in proportion: the one you keep dimmer stays dimmer. External displays really change, through the cable (DDC). If one does not allow it, Padbar darkens its picture instead.
- **Volume** is that of whatever is sounding, even a display that macOS cannot turn up or down. If the display does not obey, it shows “—”.
- **Now playing** works with any app, and with videos in the browser. Slide to jump to any point. When there is no next one, as in a single video, the side buttons jump 10 seconds.
- **Warmth** is Night Shift, from none to a lot.
- **Output** changes between speakers, headphones and displays. **Microphone** does the same with what you speak into, and **Mic** mutes it in every app.
- **Tabs** shows those of your browser as small pictures. The browser only draws the one you are looking at, so Padbar takes its picture then; the ones you have not seen yet show their title. It takes none of private windows.
- **In this app** shows what the app in front has open: chats, channels, folders or lists. The dot marks where you are.

There are more in the gallery of the editor, such as the light of the keyboard, the volume of Spotify or Music only, placing a window, and drawing a shape that does something. [Change the controls](customise.md).

## A page for each app

Padbar shows a page made for the app in front, and the general one everywhere else. The first time you open it, it sets up the ones for the apps you have:

| Page | What it adds |
|---|---|
| Browser | Your tabs, in small pictures |
| Slack | Channels and direct messages, and which microphone you use |
| Microsoft Teams | Chats, camera, raise hand and which microphone you use |
| Microsoft Outlook | Folders, with what you have not read |
| Notion | Its tabs |
| Calendar | Back, forward and today, and day, week, month or year |
| Reminders | Your lists |
| Claude | The chats in its sidebar |
| T3 Code | Threads, with their project and state |
| Rex | Its sessions |
| Portplane | The servers that are running; choose one to open it in the browser |

![The page of a browser, with its tabs in small pictures](images/browser-light.webp)

The tabs work in Safari, Chrome, Brave, Firefox, Zen, Helium and Ardia. Edge and Vivaldi are on the page too, but nobody has tried them yet: [tell us](https://github.com/akamachinecode/padbar/issues) how it goes. Where Padbar cannot read the tabs or the chats, the control moves through them with the app's own shortcuts.
