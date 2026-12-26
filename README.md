# coreboot for the ThinkPad X230 with a 1080p eDP mod

A build recipe for coreboot 26.12 that shows the boot splash, the SeaBIOS boot menu and GRUB on the
**built-in** 1080p panel of a modded X230.

![Boot splash](splash/bootsplash.jpg)

> **This can brick your laptop.** It is only for an X230 whose panel is wired to the dock's
> DisplayPort (DP-3), such as the Nitrocaster board. It will not drive a stock LVDS panel. Have an
> external flasher and a verified backup before you start. No warranty.

## The problem

The laptop works, but the screen stays black until Linux loads. Older ROMs for this mod can have two
separate faults:

1. **Wrong panel in the video BIOS.** The Intel video BIOS still expects an LVDS panel, so the
   splash, boot menu and GRUB never reach the DisplayPort one. Linux works because it uses its own driver.
2. **Unreadable splash.** The decoders reject progressive JPEGs. They need baseline, 4:2:0.

This build uses coreboot's `X230 eDP Mod (2K/FHD)` board with libgfxinit in place of the Intel video
BIOS, and a splash both decoders accept.

## Status

Tested on one X230 with a Nitrocaster board and a 1080p panel, flashed internally from an older coreboot.

| Feature | Result |
|---|---|
| Boots Linux | Works |
| Splash on the built-in panel | Works |
| SeaBIOS boot menu (`Esc`) | Works |
| Suspend and resume | Not tested |
| Dock, external monitor | Not tested |

coreboot's release notes up to 25.03 list open X230 bugs for rebooting on suspend, the dock upsetting
the internal display, and hanging at boot with an external monitor. Leave both unplugged for the first boot.

## Build

Needs a Linux PC with about 3 GB free. On Debian or Ubuntu:

```
sudo apt install git build-essential flex bison m4 patch python3 curl xz-utils bzip2 \
  pkg-config zlib1g-dev libssl-dev
./build.sh                  # or: ./build.sh my-splash.jpg
```

libgfxinit is written in Ada. If GNAT isn't installed, the script unpacks a copy into `work/` without
needing root (Debian and Ubuntu only). It never flashes anything. The results go in `out/`:

| File | Use |
|---|---|
| `coreboot-x230-edp-12mb.rom` | Flashing from Linux on the X230 |
| `coreboot-x230-edp-top-4mb.rom` | External flasher, **top chip only** (nearest the screen) |

## Flash from Linux

This is for an X230 **already running coreboot**. Lenovo's BIOS blocks it; see coreboot's
[Ivy Bridge guide](https://doc.coreboot.org/mainboard/lenovo/Ivy_Bridge_series.html) for a first install.

Boot the X230 with `iomem=relaxed` on the kernel command line and keep the charger plugged in.

1. Back up twice. The checksums must match. Keep a copy on another machine:
   ```
   sudo flashrom -p internal --ifd -i bios -r dump1.rom
   sudo flashrom -p internal --ifd -i bios -r dump2.rom
   sha256sum dump1.rom dump2.rom
   ```
2. Write, and wait for `VERIFIED`:
   ```
   sudo flashrom -p internal --ifd -i bios -N -w coreboot-x230-edp-12mb.rom
   ```
3. Shut down fully, then power on. The first start can be slower.

- **Never leave out `--ifd -i bios`.** The first 8 MB of the ROM file is blank, and writing it would
  wipe the flash layout, Ethernet and Management Engine areas.
- **`-N` is needed** where those areas are read-protected. Without it, flashrom tries to read the
  whole chip and stops with a read error. The BIOS area is still verified.
- "Multiple flash components detected" is normal. The X230 has two chips.
- If a write fails, **don't reboot**. Restore with the same command and `dump1.rom`.
- Remove `iomem=relaxed` when you're done.

For external recovery, write the last 4 MB of your backup (`tail -c 4194304 dump1.rom`) to the top
chip. Remove the battery and charger, use 3.3 V only, and never power on with the clip attached.

## GRUB in the corner of the screen

GRUB gets no preferred resolution from this BIOS and picks 640x480, drawn in the top-left corner.
In `/etc/default/grub`, set this and run `sudo update-grub`:

```
GRUB_GFXMODE=1024x768
```

## Your own splash

The image must be a **1024x768 baseline JPEG with 4:2:0 colour**. `build.sh` checks this first.

```
splash/make_splash.py --title coreboot --tagline "Your name here"
convert input.png -resize 1024x768 -background black -gravity center -extent 1024x768 \
  -type TrueColor -interlace none -sampling-factor 4:2:0 -strip -quality 90 my-splash.jpg
```

**Why not 1080p?** Both JPEG decoders need sides divisible by 16, and 1080 isn't. SeaBIOS also only
shows a splash that matches a video mode it offers. The boot screen is therefore capped at 1024x768,
and the graphics chip scales it up to the panel's height. Linux still runs at full resolution. 1920x1072
should also work, with smaller menu text, but is untested.

## Credits

[coreboot](https://coreboot.org), [libgfxinit](https://review.coreboot.org/plugins/gitiles/libgfxinit/),
[SeaBIOS](https://www.seabios.org) and [Skulls](https://github.com/merge/skulls). Not affiliated with
or endorsed by any of them, or by Lenovo.
