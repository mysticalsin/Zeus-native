# Murmur hold sound

Status: implemented. A Command hold that starts Murmur listening plays the Murmur sound already shipped in this repo.

## Decision

Hold to speak is the Superwhisper gesture: hold the key (Right Command by default), speak, release. The moment listening starts plays `Sources/Zeus/Sounds/StartClassic.m4a`. The matching release or cancel plays `Sources/Zeus/Sounds/StopClassic.m4a`. Press to start and stop keeps the Settings page cue (Crystal, Glass, and the rest).

The files are the Classic cues Tony bundled from the Superwhisper sounds (AAC in an m4a container). The player reads that in-repo path, then the app resource bundle copy of the same files. The installed Superwhisper.app path is only a fallback. Playback uses `AVAudioPlayer`, which decodes the m4a. A hold does not open the volume HUD.

## Out of scope

No new settings row, no new gesture, and no change to talk (Control+Option) or to Scribe. Soft Digests and Zeus Desk stay untouched.
