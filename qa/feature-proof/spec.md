# Spec: Canopy and HeyClicky proofs

Canopy is the earbud overlay that may take the notch slot. HeyClicky, in this
repository, is the pointing hold: Control+Option begins a turn, a foreign key
spoils it, and the session drops a late callback. Zeus does not take the
HeyClicky name, mark, or layout.

## Canopy

- A connect over an empty slot is shown for 4 seconds and queues nothing.
- A connect over each protected cue is dropped. The occupant stays.
- Levels stay on the connected id. After a disconnect, the next levels update is dropped.
- A levels update for a different id is dropped.
- A blank id is dropped. An id that is only a zero-width space plus text is kept.
- A dropped blank id says Blank, including over a protected cue. A levels update on an empty slot says Empty, on another cue says Elsewhere, after a disconnect says Disconnected, and on another device says Other device. A shown offer says nothing in that sentence. A protected hold with a real id stays with the hold sentence. The device name is not in these words.
- An empty session does not adopt a visible earbuds cue. A remembered id that trims to blank is empty. After a connect, a clear notch still accepts levels for that device, and a different id or a blank id is dropped.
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
