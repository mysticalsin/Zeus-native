# Menu-bar toolkit capability map

Study date: 29 November 2026. The public feature list at `https://github.com/vorssaint/vorssaint-utils` (GPL-3.0-or-later) was read as a checklist only. No source from that repository was copied, vendored, or read into Zeus. The project name, logo and look are not used in the app. `THIRD_PARTY_NOTICES` is unchanged: no MIT or Apache code was adapted for this pack.

Zeus homes are the notch, the spark, and Settings. This map does not add a second menu-bar app.

Standing holds for later packs: Cap3 KEEP DELETED. Invent remasure PARK. Leave Métis. Soft Digests OFF. Canopy earbuds and HeyClicky pointing are already Zeus-owned. They stay on ZEU-1 pack-gap #748 and Toto Mac end-to-end. Do not reinvent them here.

## This pack

Sound desk, in `Sources/ZeusCore/TopBar/SoundDesk.swift`. Home: the Music notch, beside the output list Zeus already has. The reducer stores per-app volume up to twice unity, a pin order, a per-app output choice, and a microphone word. It emits effects. It does not open a device. A mute is confirmed only when the input's mute switch reads muted.

The writer in `SoundDeskWriter.swift` carries those effects to a port and reads the microphone back. The Music section draws `SoundDeskNotch`, whose words come from `SoundDeskReadout`. The Mac port writes the default input's mute and gain, attempts a per-app route, and refuses a per-app level: a level past unity needs a process tap, and this pack does not open one. There is still no second menu-bar icon.

Machine glance, in `MachineGlance.swift`. A notch tab named Machine, off until it is switched on, listed beside Usage. It shows CPU, memory and battery in the menu-bar meter's words. No graph, GPU, fan, temperature or network.

## Checklist

| Public feature | Zeus today | Verdict | Proposed home |
| --- | --- | --- | --- |
| Per-app volume, louder than unity, pins | Equaliser shapes tone per app. Menu-bar sound lists who is playing and does not set a level. | The desk stores the level. The Mac port refuses the gain until a process tap exists. | Music notch, sound desk |
| Per-app output | `OutputList` switches the system default only. | The desk stores the choice. The Mac port attempts the route and reports a refusal. | Music notch, sound desk |
| Output switcher and headphone disconnect | Default output list and volume HUD already live in the notch. | Covered for the system default. Disconnect-to-lower is a follow-up on the same list. | Music notch, existing output list |
| Mic mute that must be confirmed | Menu-bar sound reads the switch. Fast path mutes the output, not the input. | The Mac port writes the input switch and gain, then the desk reads the switch. A gain of zero is not confirmation. | Music notch, sound desk. Shortcut may ask while the section is closed. |
| Music launch blocker | Not present. | Deferred. | Settings, Sounds |
| CPU, memory, battery glance | `MenuBarMeters` already draws those three. | Covered as a menu-bar glance. | Keep it. Do not add a second item. |
| CPU, GPU, temperature, battery health, history, power-hungry apps in the notch | Usage tab is agent tokens, not the machine. | CPU, memory and battery are the Machine tab. GPU, temperature, history and power-hungry apps stay later. | Notch tab beside Usage, reusing `MenuBarReading` |
| Fan control and fan speed | Not present. | Deferred. Hardware write needs its own consent note. | Settings, then a notch readout |
| Network traffic, local address, speed test | Not present. | Deferred. | Notch monitor pack, after the glance |
| Load, heat, disk and battery alerts | Notch alerts exist for other sources. | Deferred. | Alerts tab, fed by the monitor pack |
| App and window switcher | `MenuBarAppSwitcher` lists apps. Live window previews need capture consent. | Partly covered. Previews deferred. | Notch or the existing switcher. No new icon. |
| Window layouts, move between displays | Tiling tab. | Covered for keyboard layouts. Edge and modifier-drag gestures deferred. | Tiling tab |
| Dock preview and Dock clicks | Not present. | Deferred. Capture consent. | Tiling tab |
| Fill the screen without a new Space | Not present. | Deferred. | Tiling tab |
| Fixed Space order, quit on close, quit protection | Not present. | Deferred. | Settings, Windows |
| Text snippets | Not present. | Deferred. | Notch, or the spark caption |
| Mouse wheel, acceleration, side buttons, debounce | HeyClicky pointing is Zeus-owned (ZEU-1 #748). | Covered there. Do not reinvent. | Pointing. Out of this study. |
| Clipboard history | Clipboard notch tab and `MenuBarClipboard`. | Covered. | Clipboard tab |
| Auto-clear, paste plain, clean URL | Not separated from clipboard history. | Deferred. | Clipboard tab |
| Shelf | Shelf notch tab. | Covered. | Shelf tab |
| Finder cut and paste, disk-image install | Not present. | Deferred. | Shelf or Settings |
| Notch: music, notices, calendar, timers, downloads | Home, Music, Alerts, Calendar, Focus, agents. | Covered. | Existing tabs |
| Earbud companion | Canopy is Zeus-owned (ZEU-1 #748). | Covered. Do not reinvent. | Canopy. Out of this study. |
| Agent activity in the notch | Agents and Usage tabs. | Covered for Zeus agents. | Agents tab |
| Command bar | Spark and voice fast path. A single search field over files and menus is not built. | Deferred. | Spark |
| Quick toggles, quit list, radial menu, scratchpad, cleaning lock | Not present as a set. Lock screen has its own plan. | Deferred. | Spark for toggles. Settings for the lock. |
| Screen capture, recording, OCR, color picker | Recordly records a region. OCR and a color value are absent. | Partly covered. OCR and color deferred. | Recordly |
| Camera preview | Face presence uses the camera for lock, not a call mirror. | Deferred. | Notch, off by default |
| App updates, cleaner, uninstaller, Homebrew, ports | Not present. | Deferred. No package manager in the notch until a later pack. | Settings |
| Keep awake, lid closed | Insomnia tab. | Covered. | Insomnia |
| Per-display brightness and extra brightness | Volume and brightness HUD exist. Per-display software dimming does not. | Deferred. | Notch HUD |
| Bluetooth off during sleep | Not present. | Deferred. | Insomnia |

## Follow-ups, in order

1. Per-app level still needs a process tap before the Mac changes what an app plays. The route write still needs a Mac to show that the device took it. Input mute and gain still need a Mac to show the switch readback.
2. Graphs, GPU, fans and network stay behind the Machine glance.
3. Snippets, then command-bar search on the spark.
4. Recordly OCR and color value.
5. Window extras on the Tiling tab: Dock preview only after capture consent is explicit.
