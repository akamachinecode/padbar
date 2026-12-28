# Change the controls

Open Padbar, or choose **Edit Controls…** in its menu bar icon.

![The editor, with the panel in the middle and the options of the selected control at the side](images/editor-light.webp)

- Press **+** or an empty cell to open the gallery.
- Drag a control onto another to swap them, and drag its edges to resize it.
- With the editor in front, hold the key and touch the trackpad: it selects what is under your finger.
- With the keyboard: arrows move the control, <kbd>⇧</kbd> and the arrows resize it, <kbd>⇥</kbd> goes to the next one, <kbd>⌫</kbd> removes it and <kbd>⌘Z</kbd> undoes.

Everything is saved as you go. <kbd>⌘Q</kbd> closes the editor, and Padbar keeps running.

**Add page** makes one for an app. It starts with the layout of the general page and shares its controls. Change one there, and it changes only on that page.

In **Settings** you choose the key, how long it waits, the size of the panel or a smaller view, and how strong the taps are.

## The file

The editor writes `~/.config/padbar/config.json`, and you can edit it too. Padbar reads it again each time the panel opens. If there is a mistake, it says what is wrong and goes on with the last version that worked. It can be a link, for example to a repository with your dotfiles.

`layout` draws the grid with words. Each word is a cell, a word that repeats takes several, and a `.` is empty:

```json
"layout": [
  "brightness  song   song    volume",
  "brightness  notes  output  volume"
],
"controls": {
  "notes": { "button": { "open": "Notes" }, "label": "Notes", "icon": "note.text", "color": "yellow" },
  "output": { "choose": "output", "label": "Output", "icon": "hifispeaker.fill" }
}
```

### Controls

| Control | Values |
|---|---|
| `slider` | `screens` (all of them), `brightness` (the one with the pointer), `volume`, `music`, `warmth`, `mic`, `keyboard`, `track`, or `{ "get": "…", "set": "…" }` with your own commands |
| `button` | an action |
| `choose` | `output`, `input`, `apps`, `tabs` (with pictures) or `list` (names) |
| `steps` | `{ "back": …, "forward": … }`, with an action each |
| `draw` | a list of `{ "shape": …, "do": … }`. Shapes: `circle`, `triangle`, `check`, `caret`, `z`, `l`, `up`, `down`, `left`, `right`, or the ones you draw in the editor |
| `place` | `window` |

All of them take a `label`, an `icon` (the name of an [SF Symbol](https://developer.apple.com/sf-symbols/)) and a `color`: `red`, `orange`, `yellow`, `green`, `mint`, `teal`, `cyan`, `blue`, `indigo`, `purple`, `pink`, `brown` or `gray`. `choose` and `steps` take `every`, the millimetres of each step. With `"closes": true` the panel closes before it acts.

### Actions

| Action | Example |
|---|---|
| `keys` | `"cmd+shift+4"` |
| `media` | `playPause`, `next`, `previous` |
| `toggle` | `mute`, `micMute` |
| `system` | `missionControl`, `appWindows`, `desktop`, `lock`, `sleepDisplay` |
| `open` | an app, a file or a web address |
| `type` | text to write |
| `shortcut` | the name of a shortcut in the Shortcuts app |
| `shell` | a command |
| `page` | another page |

### A slider of your own

`get` prints a number from 0 to 100 and `set` receives it in `$VALUE`. For example, for a lamp with its own command:

```json
"lamp": {
  "slider": { "get": "lamp level", "set": "lamp level $VALUE" },
  "label": "Lamp", "icon": "lamp.desk.fill", "color": "orange"
}
```

### Pages

`pages` holds the ones for each app. `apps` are their bundle identifiers, and a control that is not there comes from the general page:

```json
"pages": [
  {
    "name": "Notes",
    "apps": ["com.apple.Notes"],
    "layout": ["brightness  new  new  volume"],
    "controls": {
      "new": { "button": { "keys": "cmd+n" }, "label": "New note", "icon": "square.and.pencil" }
    }
  }
]
```

`osascript -e 'id of app "Notes"'` prints the identifier of an app.
