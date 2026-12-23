# Screens stay off

A screen that was turned off stays off when it reconnects.

## The problem

Some monitors drop off the cable a few seconds after their signal is turned
off, and connect again at once (seen on one HDMI monitor every 13
seconds). Hyprland lights every screen that connects. The Omarchy lock screen
turns the screens off 5 seconds after locking, so the monitor went on and off
for as long as the notebook stayed locked.

## What it does

A screen that disconnects while every screen is off is set aside: Hyprland
does not take it back when it reconnects. It returns as soon as a screen is
lit again, by a key press or a mouse move. In between nothing connects or
disconnects, so the bar and the lock screen are not rebuilt every few seconds.

A monitor in deep sleep may drop off the cable once more as it is woken, or
come back listed but with no picture, and then stays dark. So a screen counts
as back only when it has a picture. Until then it is given back again every
two seconds, with the mode, position and scale it had, and a screen that is
listed but dark is turned off and on again. After ten tries, if its cable is
still connected, Hyprland's configuration is reloaded once and the tries go on.

On a laptop with its lid closed the external screen is the only one. Omarchy
then turns the laptop screen on in its place; it is turned off again at once
and waits, dark under the lid, for a key press. The key press brings the
external screen back and Omarchy turns the laptop screen off again. Without
this the two screens replaced each other, with a reload of Hyprland each
time, for as long as the notebook stayed locked: the lock screen blinked on
the monitor and the notebook ran hot under its lid.

A machine with one screen and no lid cannot set it aside. There the screen is
turned off again each time it reconnects within 30 seconds; it still
reconnects every few seconds, it just gets no picture.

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
`bash tests/run.sh` runs the script against a stand-in for Hyprland.
