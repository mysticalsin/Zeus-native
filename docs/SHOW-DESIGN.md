# Show design

The design for Zeus shows: the paper board, the hologram, the page builder, the voice picker, onboarding and accessibility. This is section 2 of the build plan, copied as written. The paper board and its accessibility rules are what the Show Director (`Sources/Zeus/Show/`) implements. The other parts belong to later packages and are not built yet.


### Paper board
A pale green engineer's computation pad, not cream paper.

| Token | Day | Night |
|---|---|---|
| paper | `#E6EFDC` | `#10201C` |
| grid | `#C3D3B6` | `#21382F` |
| ink | `#14213D` | `#E6F0E2` |
| ink secondary | `#47546B` | `#A9BDB1` |
| force | `#A61B29` | `#FF8E86` |
| flow | `#1B55A8` | `#8FBCFF` |
| energy | `#7A4E00` | `#F0C04A` |
| highlighter | `#FFE66B`, day only, under ink text | 2 pt energy underline |

I computed contrast: every text colour is at least 6:1 on its paper. Red always means force, blue flow, amber energy. No other meaning colours.

- **Sheet:** virtual 1200 x 750. Width is 55% of the pointer screen, clamped to 760 to 1180 pt, 12 pt below the notch. Radius 6. Shadow y 18, blur 40, black 28%.
- **Grid:** 20 pt, 0.5 pt lines, every fifth 1 pt. Margin 48. Title block top left; provenance strip bottom, 28 pt high.
- **Type:**
  - Title: Plus Jakarta Sans ExtraBold 34/38, tracking -0.8, two lines at most.
  - Drawn labels: Noteworthy Bold 19/23, never below 15 rendered.
  - Caption: Jakarta Medium 16/23, 68 characters at most.
  - Numbers: Jakarta Bold 44 with monospaced digits, unit at 20.
- **Stroke:** 2.4 pt main, 1.4 pt detail, 3.6 pt force arrows. Two passes, 0.8 pt jitter, seeded by item ID so replays match. Hatching at 38 degrees, 7 pt apart.
- **Status:**
  - Real: solid outline.
  - Prototype: dashed 8/5 with a "Prototype" tag.
  - Claimed: dotted with "Claimed".
  - Estimate: "about" plus an "Estimate" tag.
  - Hypothetical: 55% ink with "What if".
- **Motion:**
  - Paper feed: 420 ms, `cubic-bezier(0.22, 0.8, 0.24, 1)`.
  - Stroke: 900 pt/s, clamped to 180 to 900 ms, ease-in-out. A 6 pt nib leads it.
  - Label: 160 ms fade after its stroke.
  - Beat change: earlier items fade to 38% over 240 ms.
  - Lift-off: paper drops to 30% opacity over 300 ms while the 3D object rises 40 pt with `MotionTokens.panelResize`.
- **States:**
  - Drafting: nib taps every 900 ms. No spinner.
  - Waiting: nib rests at the last mark.
  - Paused: "Paused" in the title block.
  - Failed: title stays, one plain sentence, "Try again".
  - Finished: chips fade in over 160 ms.

### Hologram
- Clear background and existing clay materials. One accent per beat.
- Labels must survive any wallpaper: solid `#0B0F14` pill at 92%, text `#F2F6FA`, Jakarta SemiBold 14, padding 10 x 6, radius 8, 1.5 pt leader with a 5 pt dot.
- A faint shaft of light, 24% white, joins the notch to the object for 320 ms on entry.
- Orbit on drag. Camera moves 700 ms ease-in-out, never while the user drags.

### Page builder
- The frame is a plain sheet, radius 6, with a 32 pt bar: title, width toggle (1180 or 390), Save, Open in browser.
- Each completed section replaces its wireframe with a 180 ms crossfade.
- The host picks an art direction from the topic hash and passes it in: palette of five, type pair, layout, one signature element.
- **Allowed fonts:** Charter, Didot, Rockwell, Avenir Next Condensed, New York, Plus Jakarta Sans.
- **Prompt bans:** purple gradients, cream with terracotta, three equal icon cards, emoji icons, invented testimonials, prices or addresses. Unknown details become visible "[Your address]" slots.

### Voice picker
- Grid of 220 x 132 cards, four across, gap 12, on `OB.dark.canvas`. A card's face is the real waveform of its clip, not an avatar.
- **Accents:** Steward `#C9D3E0`, Monolith `#FF5C46`, Beacon `#FFC65C`, Archivist `#B79BFF`, Quartermaster `#9CCB6B`, Spark `#FF8AC7`, Night Watch `#6FA8FF`, Relay `#4FD8C8`. In light mode the waveform uses text colour and the accent is a swatch.
- **States:** rest; focus (2 pt `OB.controlAccent` ring); playing (waveform fills left to right); selected (check plus "In use"); unavailable (reason in words).
- Click or keys 1 to 8 play. Return selects. Escape stops.

### Onboarding
Uses the existing 960 x 760 window, five screens, one primary action each:

1. Steward speaks a bundled line, captions on.
2. Pick a voice, four cards.
3. What can think: a truthful row per provider.
4. Three question chips, plus "Hold and ask".
5. The full Tesla show in the chosen voice.

"Set up later" is on every screen. No permission appears before the hold.

### Accessibility
- **Reduce Motion:** paper and beats appear complete in a 120 ms crossfade. No nib, camera tween, light shaft or lift-off. Beats still follow speech.
- **VoiceOver:** the board is one group, with each beat's sentence and item descriptions in order. Controls are named, at least 28 x 28 pt.
- Captions default on. Status always has words, never colour alone. Reduce Transparency makes pills and paper opaque.

