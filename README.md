# omarchy-tweaks

Personal customizations for [Omarchy](https://omarchy.org/) (Arch + Hyprland).

| Path | What it is |
|------|------------|
| [`plugins/moe.clock/`](plugins/moe.clock/) | Bar clock with a calendar popup that lets you add notes/events per day, pick a time, and get a desktop notification when it's due. Clone of the stock `omarchy.clock`. |
| [`scripts/browser-keybindings`](scripts/browser-keybindings) | `Super + H` cheat-sheet: a searchable menu of browser (Brave/Chromium) keyboard shortcuts, mirroring the stock `Super + K` keybindings menu. |

---

## plugins/moe.clock — calendar notes + timed reminders

Extends the stock clock widget:

- **`Panel.qml`** – calendar popup + notes/events UI + `scheduleReminderTimer()`, which
  schedules a one-shot `systemd --user` timer per event.
- **`TimePicker.qml`** – custom time-picker component (new).
- **`Model.js`** – event data + persistence.

Notes are stored in `~/.local/state/omarchy/calendar-notes.json` (per-machine — not
tracked here). On startup the plugin re-reads that file and recreates the timers, so
reminders survive reboots.

### Install

```sh
# 1. Drop the plugin in place
mkdir -p ~/.config/omarchy/plugins
cp -r plugins/moe.clock ~/.config/omarchy/plugins/

# 2. Point the bar at it: edit ~/.config/omarchy/shell.json
#    - "bar": { "centerAnchor": "moe.clock" }
#    - in "layout": { "center": [ ... ] } change the clock entry's
#      "id": "omarchy.clock"  ->  "id": "moe.clock"

# 3. Reload the shell
omarchy restart shell
```

### Requirements

Stock on Omarchy: `omarchy-notification-send`, `systemd --user`, and
`canberra-gtk-play` (optional — reminder sound).

### Notes

- `manifest.json` records `"clonedFrom": "omarchy.clock"`, so `omarchy update` leaves
  this copy alone (you also won't get upstream clock changes automatically).
- Inspect scheduled reminders: `systemctl --user list-timers 'omarchy-cal-*'`

---

## scripts/browser-keybindings — Super + H cheat-sheet

Curated static list (browsers don't expose their bindings programmatically). Edit the
`entries` array in the script to add/change shortcuts. `--print` dumps the list to stdout.

### Install

```sh
# 1. Put the script on PATH
cp scripts/browser-keybindings ~/.local/bin/
chmod +x ~/.local/bin/browser-keybindings

# 2. Bind it — add to ~/.config/hypr/bindings.lua
#    (Super + H is free by default; Super + Ctrl + H = Hardware menu)
#      o.bind("SUPER + H", "Browser keybindings", "browser-keybindings")

# 3. Reload Hyprland
hyprctl reload
```

### Requirements

Stock on Omarchy: `omarchy-menu-select`, `hyprctl`, `jq`.
