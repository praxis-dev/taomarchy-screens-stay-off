# Screens stay off

A screen that was turned off stays off when it reconnects.

## The problem

Some monitors drop off the cable a few seconds after their signal is turned
off, and connect again at once (seen on one HDMI monitor every 13
seconds). Hyprland lights every screen that connects. The Omarchy lock screen
turns the screens off 5 seconds after locking, so the monitor went on and off
for as long as the notebook stayed locked.

## What it does

A screen that disconnects while it is off, and connects again within 30
seconds while no other screen is lit, is turned off at once. A key press or a
mouse move lights the screens as before.

The monitor still reconnects every few seconds; it just gets no picture.

## Install

Clone the repository, then add the line below to `~/.config/hypr/bindings.lua`:

```bash
git clone https://github.com/praxis-dev/taomarchy-screens-stay-off ~/.local/share/taomarchy-screens-stay-off
```

```lua
dofile(os.getenv("HOME") .. "/.local/share/taomarchy-screens-stay-off/screens-stay-off.lua")
```

Remove the line to uninstall.

## Testing

Set `log_path` on the returned table to a file, turn the screens off with
`hyprctl dispatch 'hl.dsp.dpms({ action = "disable" })'` and read the file.
