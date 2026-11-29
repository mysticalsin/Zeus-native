# Zeus Desk

Zeus Desk is the menu-bar utilities program that ships beside Zeus. It is a separate
executable, bundle id `app.zeus.desk`, name **Zeus Desk**. It is not linked into the
Zeus executable.

The source is the GPL-3.0-or-later work from
https://github.com/vorssaint/vorssaint-utils
Copyright (C) 2026 Vorssaint. The license is `LICENSE` in this directory. Zeus Desk is
not an official build of that project. It does not use that project's name, logo, icon,
bundle identifier, signing identity, or update feed. See `TRADEMARKS.md`.

Zeus itself is not relicensed. Zeus includes the JARVIS particle orb under a
non-commercial license (`NOTICES.md`), which cannot sit inside a GPL combined work.
Zeus Desk therefore stays its own program. Build it from this directory with
`./build.sh` on a Mac. Do not add this package as a dependency of the Zeus target.
