# Murmur hold sound

Status: polish pass 2. A Command hold that starts Murmur listening plays a short, leveled form of the Murmur sound already shipped in this repo.

## Decision

Hold to speak is the gesture: hold the key (Right Command by default), speak, release. The moment listening starts plays `Sources/Zeus/Sounds/StartClassic.m4a`. The matching release or cancel plays `Sources/Zeus/Sounds/StopClassic.m4a` once, and only after that start actually began. Press to start and stop keeps the Settings page cue (Crystal, Glass, and the rest).

Those Classic files are AAC in an m4a container. Playback uses `AVAudioPlayer`. The checkout file is preferred over the installed Superwhisper.app path.

A reading of the checkout files, through the same trim and level math as `MurmurHoldPolish`, put the start at 0.206 seconds and the stop at 0.178 seconds, both with a peak of 0.16. The raw files are 1.16 seconds and peak near 0.052 and 0.044. Crystal's start file peaks near 0.16 and lasts 0.26 seconds. The lift stays under 6×. A constant bias is removed before the peak is measured, and anything past 0.28 seconds is cut from the tail. The Settings volume slider then scales the result. Talk (Control+Option) keeps the raw file.

The dictation sound switch, the global sound switch, meeting mode, a test mute, and the None style keep the hold quiet. Reduce Motion does not. A hold does not open the volume HUD.

This reading is not a Swift test result, and it is not a pass of tip `f808aa66`.

## Out of scope

No new settings row, no new gesture, and no change to Scribe. Soft Digests were not added. Menu-bar toolkit item 754 was not implemented.
