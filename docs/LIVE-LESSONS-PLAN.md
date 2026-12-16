# Live Lessons plan

Status: approved plan, in progress. Package L1 (pure core) lands first.

A Live Lesson is a narrated, beat-by-beat 3D explanation that Zeus builds while it speaks. A
mechanism builds up one idea at a time in a borderless "hologram" panel under the notch, the voice
and the scene stay in step, and the person can orbit, pan and zoom the object at any moment. It
extends the existing Visualize Studio (native SceneKit, no web view) and ports the idea and the
state machine of Deskbuddy's Live Lessons (MIT, Tony's own repository; see `NOTICES.md`).

This file adapts section 3.2 of the approved integration plan and lists the work packages.
`AGENTS.md` still applies to every package: fail-first tests, evidence, `./tools/check.sh`, no
permission prompts, synthetic test data.

## Grammar (NDJSON, one object per line)

Lines use an `op` or `type` key as today: `header`, `part`, `element`, `rig`, `step`. In lesson
mode `step` is the beat; the alias `beat` already parses.

New header fields: `"mode": "lesson"` and `"presentation": "hologram" | "studio"`. A lesson header
without a presentation defaults to `hologram` (decision U2); a Studio header defaults to `studio`.

Beat-held reveal: a `part` line that arrives after a `step` line belongs to that step (positional,
like Deskbuddy's "statements after a `say()`"). An explicit `"beat": "<stepId>"` on the part
overrides it when that step already exists; a beat naming a step that has not arrived yet keeps the part at its position until that step arrives, then moves it there (it can only move later, never earlier than the part was first shown). Lines before the first step belong to step 0. The
parser records the reveal step per part id (`VisualizeScene.revealStepByPart`); the presenter keeps
a part hidden until the lesson plan seeks to its step, 120 ms before the voice. Studio streams
record nothing and parse exactly as before.

Later packages add these ops (bounds in brackets): `cutaway` (<= 12 per scene), `flow` (<= 12),
`motion` (alias `animate`, <= 32), `label` (<= 2 visible per beat, <= 24 total), `highlight`,
`view`, `ghost` and `remove`, `photo`. They also add optional part fields `attach`, `inside`,
`repeat`, `role`, `solid` and `params`.

Bounds for lesson mode: 96 parts (Studio stays 64), 10 steps, a 600k estimated triangle budget
(measured by `VisualizeSceneMetrics`), and a 36k triangle cap for sculpted parts.

## Beat and voice sync

`VisualizeLessonPlan` (pure, in `ZeusCore/Visualize`) is a token-guarded state machine ported from
Deskbuddy's `LessonNarrationPlan`.

- Inputs: `start`, `stageReady`, `stageFailed`, `beatsAppended(count)`, `beatStreamEnded`,
  `beatSpeechFinished(token)`, `userPaused`, `userResumed`, `userSelectedBeat(k)`, `lessonClosed`.
- Commands: `speakIntro(text)`, `seekBeat(k)`, `speak(k, token)`, `prefetch(k)`, `stopSpeech`,
  `pauseStage`, `finished`.
- Rules: the stage is on screen at once. The intro line ("Let's look at how <topic> works.")
  starts immediately. `seekBeat(k)` is issued 120 ms (`sceneLeadSeconds`) before `speak(k)`, and
  `prefetch(k + 1)` rides along. A late beat plays on arrival. The lesson finishes only after the
  stream ended and the last beat was spoken. After one narrated pass, motion loops silently.
- `VisualizeLessonTiming.labelRevealOffsets` places each label on the speech clock: first mention
  of the whole label, else the part id words, else the last word, plural-insensitive; position
  over total words times the audio duration, falling back to 2.6 words per second.

## Hologram panel

A borderless, non-activating, clear `NSPanel` about 55% of the pointer screen wide, centred under
the notch (`VisualizeHologramLayout`), hidden from screen sharing like the stage. Left-drag orbits,
right-drag pans, scroll zooms, Option-drag or the move handle moves the window
(`VisualizePointerGesture`). Esc closes when the panel is key or hovered, else pauses the voice.

## Metrics and preview

`VisualizeSceneMetrics` (pure) reports parts, estimated triangles, floating parts, parts escaping a
housing, glass enclosures, motion parts, framing fit, skipped lines and per-beat part counts. The
fixtures under `Tests/ZeusCoreTests/Fixtures/visualize-lessons/` are asserted against these budgets
on Linux. A later package adds an offscreen preview harness; its output is labelled "offscreen
render", not device proof.

## Work packages

| Package | Scope | Status |
|---|---|---|
| R0 | This plan, the Deskbuddy notice, the part-kind count fix | done with L1 |
| L1 | Lesson core (pure): grammar, beat-held reveal, plan state machine, timing, metrics, hologram layout, pointer gestures, two samples and fixtures (bicycle, jetengine) | this change |
| L2 | Hologram stage, narrator, entry points (`zeus://lesson`, `visualize.lesson` tag), push-to-talk pause, preview harness (app) | next, after L1 |
| L3 | Lesson ops (`cutaway flow motion label highlight view ghost remove photo`), cutaways, enclosure rule, motion defaults, kit registry | after L2 |
| L4 | Part kit A: generic geometry, mechanical, containers | after L3, parallel with L5 |
| L5 | Part kit B: electrical, natural, sculpt | after L3, parallel with L4 |

## Open points carried from the plan

- Tier 2 cutaways (shader-modifier clip planes with PBR and 4x MSAA) must be probed in L3 on day
  one; tiers 1 (constructive sections) and 3 (ghost glass) cover every kit part without it.
- `prefetch` maps to whatever prefetch the speech layer offers; if none exists it is a no-op and
  the gap is measured in the preview report.
