# Menu-bar toolkit, still open

Study only. The public feature list at `https://github.com/vorssaint/vorssaint-utils` (GPL-3.0-or-later) is a checklist. No source from that repository is copied. #754 stays on hold.

## Pattern desk, pass 2

The public feature list was read as a checklist. No source was copied. Soft Digests are not in this pack. #754 stays on hold and this branch does not touch it.

`MenuBarPatterns` is Zeus's own model for mixer, monitor, switcher, shelf, island and capture. They are drawn in the Music notch, the Machine tab, the existing app list, the Shelf tab, the notch sections and Record. Settings can show or hide each one. Hiding keeps what was stored. There is no second menu-bar icon. The reducer emits effects and does not open a device or sample the screen.

Pass 2 keeps that model and closes these edges: headphones leaving with no default lower the speakers once; follow reads the last switch; lanes past six are counted; a bad meter number is not a row; the display filter ignores case; a file URL parks as a file and a pin can be released; an empty island order keeps the sections; a refused text capture leaves color armed.

The portable tests cover that reducer on this branch. They are not a pass of tip `f808aa66`, and they are not device proof.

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
