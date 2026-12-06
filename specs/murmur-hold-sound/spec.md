# Murmur hold sound

Status: implemented. A Command hold that starts Murmur listening plays a short, leveled form of the Murmur sound already shipped in this repo.

## Decision

Hold to speak is the Superwhisper gesture: hold the key (Right Command by default), speak, release. The moment listening starts plays `Sources/Zeus/Sounds/StartClassic.m4a`. The matching release or cancel plays `Sources/Zeus/Sounds/StopClassic.m4a`. Press to start and stop keeps the Settings page cue (Crystal, Glass, and the rest).

Those Classic files are AAC in an m4a container. Playback uses `AVAudioPlayer`, which decodes the m4a. The checkout file is preferred over the installed Superwhisper.app path.

The raw start file peaks near 0.05 and runs about 1.16 seconds, most of that silence. Before it is played for a hold, the silent pad is cut, the cut is faded, and the loudest point is brought to the Crystal peak (0.16) unless that would multiply the file by more than 6. The Settings volume slider then scales it, so the default 70 percent sits with the page chime. Talk (Control+Option) keeps the raw file.

The dictation sound switch, the global sound switch, meeting mode, a test mute, and the None style keep the hold quiet. A stop or cancel stays quiet when the start file never started. A hold does not open the volume HUD.

## Out of scope

No new settings row, no new gesture, and no change to Scribe. Soft Digests and Zeus Desk stay untouched.
