# Murmur listen-start image

Status: stereo polish. A Command hold that starts Murmur listening plays both ears of the Classic file already shipped in this repo.

## Decision

Hold to speak is the gesture: hold the key (Right Command by default), speak, release. The moment the microphone opens plays `Sources/Zeus/Sounds/StartClassic.m4a`. The matching release or cancel plays `StopClassic.m4a` once, and only after that start actually began. A start that never plays does not unlock the stop. Press to start and stop keeps the Settings page cue (Crystal, Glass, and the rest).

Those Classic files are stereo AAC. The bright onset is not the same on both ears, and a later note sits more on one side. Summing the ears cancels that onset or buries the note under the low body. The hold trims the shared pad (a frame counts when either ear is audible), drops a per-ear DC bias, fades the cut with a 2 ms attack so the onset still arrives, and sets the louder ear to Crystal's peak (0.16) unless the lift would exceed 6×. The quieter ear keeps the same gain. Anything past 0.28 seconds is cut. The Settings volume slider then scales it, the same slider the page cue uses. Playback is a stereo WAV through `AVAudioPlayer`. The checkout file is preferred over the installed Superwhisper.app path. Talk (Control+Option) keeps the raw file.

The key-down only preloads. The start is inside `DictationCueRule.beginCapture`, immediately before the microphone opens. If that open throws after the start has sounded, the stop closes the pair.

The dictation sound switch, the global sound switch, meeting mode, a test mute, and the None style keep the hold quiet. Reduce Motion does not. A hold does not open the volume HUD.

This is not a pass of tip `f808aa66`. Linux does not play the file and does not prove the cue on a Mac.

## Out of scope

No new settings row, no new gesture, and no change to Scribe. Soft Digests were not added. Menu-bar toolkit item 754 was not implemented.
