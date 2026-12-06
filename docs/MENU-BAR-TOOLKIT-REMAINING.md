# Menu-bar toolkit, still open

Study only. The public feature list at `https://github.com/vorssaint/vorssaint-utils` (GPL-3.0-or-later) is a checklist. No source from that repository is copied. #754 stays on hold.

## Pattern desk

The same public list was read again as a checklist. No source was copied. Soft digests are void and are not in this pack. #754 stays on hold and is not merged.

`MenuBarPatterns` is Zeus's own model for six patterns: mixer, monitor, switcher, shelf, island and capture. They are drawn in the Music notch, the Machine tab, the existing app list, the Shelf tab, the notch sections and Record. Settings can show or hide each one. Hiding keeps what was stored. There is no second menu-bar icon. The model emits effects and does not open a device, sample the machine, or read the screen. A mute is confirmed only when the switch reads muted. A level past unity is stored and is not applied here, because that needs a process tap. Previews and text capture wait for screen recording. The camera mirror waits for camera consent. After a monitor alert, samples during the quiet period do not count, and the next alert waits for three new hot samples.

The portable tests cover that reducer on the commit that contains them. They are not a pass of tip `f808aa66`, and they are not device proof.

This note is the gap list after the text-tools pack. It does not replace the sound-desk map on #750 and #815.

## In draft, not on main

| Pack | Where | What it covers |
| --- | --- | --- |
| #750 | Rebased onto `6b3e97df`. Draft until CI is green. | Per-app volume, pin, per-app output choice, honest mic mute. |
| #815 | Draft. CI was still queued. | Same desk, plus a writer, Music notch rows, and a CPU, memory and battery glance. |
| #816 | Draft. CI was still queued. | Per-display hardware level and software shade. |

## Still missing

- Mac writer for per-app level past unity (a process tap). #815 refuses that level on purpose.
- Graphs, GPU, temperature, fans, network totals, and load alerts.
- Music launch blocker.
- Dock preview, Dock clicks, and fill-without-a-new-Space. Tiling already covers keyboard layouts.
- Mouse-wheel, acceleration, and side-button behavior. HeyClicky pointing stays on ZEU-1 #748. Do not reinvent it.
- Canopy earbuds stay on ZEU-1 #748.
- Auto-clear of the live clipboard, and paste-without-formatting. History itself is already on main.
- Finder cut and paste, and disk-image install.
- One search field over apps, files, and menus. The spark and the voice fast path stay as they are.
- Quick toggles, quit-all, a radial menu, a scratchpad, and a cleaning lock.
- OCR and a color value. Recordly already records a region.
- Camera preview before a call.
- App updates, leftover cleaner, uninstaller, Homebrew, and port stop.
- Per-display brightness keys and extra brightness. #816 stores a level and a shade. It does not write the hardware yet.
- Bluetooth off during sleep. Insomnia already covers keep-awake and the lid.

## Landed as Zeus already

Clipboard history, shelf, tiling, insomnia, the notch music and calendar and focus surfaces, agent usage, the output list, the volume HUD, and the menu-bar meters.
