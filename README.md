# Disk LED for Omarchy 4

A bar widget for the Omarchy 4 shell: a blinking disk activity light, ported from the Rust `disk-led` app in `../disk-led-rs`, which in turn mirrors Disk LED Pro for macOS.

## Install

```sh
./install.sh            # asks: left, center or right
./install.sh right      # or name the section
```

Running it again with a different section moves the widget. You can also move it from **Style → Menu Bar**, by dragging it on the bar, or with `omarchy bar move nsoler.disk-led --section left`.

Once this folder is pushed to a git repo, Omarchy's own installer works too. It asks for the section itself:

```sh
omarchy plugin add https://github.com/<you>/omarchy-disk-led.git --enable
./install.sh left --git https://github.com/<you>/omarchy-disk-led.git
```

## Remove

```sh
./uninstall.sh
```

This takes the widget off the bar and deletes `~/.config/omarchy/plugins/nsoler.disk-led`.

## Using it

| Input | Action |
|---|---|
| Left click | Cycle the monitored disk: all disks, then each disk |
| Right click | Switch between one combined LED and one LED per disk |
| Middle click | Toggle separate read and write colours |
| Scroll | Cycle the LED style (Green/Red, Green/Yellow, Yellow/Red, Gray/Green, Gray/Yellow, Gray/Red, Custom) |
| Hover | Tooltip with read and write MiB/s for each disk |

Settings are saved inline on the widget's entry in `~/.config/omarchy/shell.json`, like every other bar widget. You can also set them from the command line:

```sh
omarchy bar set nsoler.disk-led style Custom
omarchy bar set nsoler.disk-led readColor "#00aaff"
omarchy bar set nsoler.disk-led idleColor "#303030"   # empty follows the theme's muted colour
```

## How it works

- **Disks:** `lsblk -J` lists the disks every 10 s. It keeps `type == disk` and skips loop, zram, ram, nbd, dm, md and optical devices. Each disk is labelled from its partition and LUKS/LVM filesystem labels, then its model, then its kernel name.
- **Counters:** `/proc/diskstats` is read once a second. Sector counts × 512 give bytes, which become MiB/s.
- **Blinking:** the blink rules are the same as the original. Under 0.1 MiB/s it stays idle; up to 1 MiB/s it blinks 2 frames; up to 10 MiB/s, ⌊rate+4⌋ frames; above that, ⌊rate+8⌋. The animation runs at 20 frames per second, and its timer stops while the disks are idle.
- **Code:** all logic is in `Model.js`, which has no Qt dependency. `Widget.qml` only does timers, file reads and drawing.

```sh
node test/model.test.js
```
