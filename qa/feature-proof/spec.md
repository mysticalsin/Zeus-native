# Spec: Canopy and HeyClicky proofs

Canopy is the earbud overlay that may take the notch slot. HeyClicky, in this
repository, is the pointing hold: Control+Option begins a turn, a foreign key
spoils it, and the session drops a late callback. Zeus does not take the
HeyClicky name, mark, or layout.

## Canopy

- A connect over an empty slot is shown for 4 seconds and queues nothing.
- A connect over each protected cue is dropped. The occupant stays.
- Levels stay on the connected id. After a disconnect, the next levels update is dropped and the decision says Disconnected. An empty slot and any other cue use that same word.
- A levels update for a different id is dropped and the decision says Different.
- A levels update over a protected cue is dropped and the decision names that cue. A blank id still says Blank.
- A blank id is dropped, including a levels update over the connected cue, and the decision says Blank. An id that is only a zero-width space, or a zero-width space plus text, is kept, and the decision stays quiet.
- A connect or a disconnect refused over a protected cue stays quiet on this line. The hold readout names the cue.
- A presence cue that carries levels becomes a levels update. The cue's description does not include the device name.

The TopBar path calls `CanopySlot.offer` before an earbud cue is shown. Pixel proof is pending on a Mac.
Live Bluetooth is pending on a Mac. Neither is claimed here.

## HeyClicky

- An exact Control+Option hold begins listening at generation 1.
- Releasing the chord finishes listening, then playback moves the session to speaking and back to idle.
- A foreign key cancels the gesture and the session discards capture. It does not finish listening.
- A second key-down while already listening does not start another generation.
- A callback carrying an older generation is dropped.
- Escape during speech stops output.
- A hold timeout finishes listening.
- A new hold during speech stops output and listens.

The overlay ring, capture, Accessibility target, and `scripts/pointing-selftest.sh`
receipt are pending on Toto. This spec does not call them passed.
