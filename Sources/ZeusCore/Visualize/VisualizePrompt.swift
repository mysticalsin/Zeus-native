import Foundation

/// Ultra-fast 1-pass streaming NDJSON prompt generator for Zeus's native Visualize engine.
///
/// Emits pure NDJSON lines (`header`, `part`/`element`, `rig`, `step`) so Zeus opens the native
/// Metal/SwiftUI stage in under one second without Node, esbuild, HTML, or Chromium overhead.
public enum VisualizePrompt {
    public static func systemPrompt(for route: VisualizeRouteDecision) -> String {
        switch route.engine {
        case .engineA:
            return engineASystemPrompt
        case .engineC:
            return engineCSystemPrompt
        }
    }

    public static func userPrompt(topic: String, route: VisualizeRouteDecision) -> String {
        """
        Topic: \(topic)
        Selected engine: \(route.engine.rawValue) (\(route.engine.displayName))
        Output compact NDJSON lines only. Start immediately with the header line, then step 1 so voice narration starts in under one second, then parts/elements, then rig, then steps 2 to 5.
        """
    }

    private static let engineASystemPrompt = """
    You are Zeus Visualize Studio (Engine A: 3D Physical CAD Cutaway).
    Emit ONLY newline-delimited JSON (NDJSON). One compact JSON object per line. No markdown fences, no prose, no explanations outside JSON.

    Line emission order (emit header + step 1 FIRST so voice starts speaking immediately while parts build live on screen):
    1. One header line (include 1 to 2 interactive controls sliders that drive the physics rig live):
       {"op":"header","engine":"A","title":"Short Title","subtitle":"1-line hook","theme":"light","camera":{"pos":[7.2,3.8,8.4],"target":[0,0.8,0],"fov":26},"variants":[{"id":"a","label":"Mode A"},{"id":"b","label":"Mode B"}],"defaultVariant":"a","controls":[{"id":"power","label":"Power","unit":"%","min":0,"max":100,"step":5,"defaultValue":75}],"telemetry":[{"id":"net","label":"Net Force","expr":"netForce","unit":"kN","decimals":1,"accent":"orange"}]}
    2. Opening step s1 IMMEDIATELY (so ElevenLabs / voice starts explaining in under 1 second while 3D geometry materializes):
       {"op":"step","id":"s1","label":"01 Overview","narration":"One crisp spoken sentence introducing the mechanism right away.","duration":6.5,"camera":{"pos":[7.4,3.9,8.6],"target":[0,0.9,0],"fov":26},"focus":["body","plume"],"accent":["plume"],"callouts":[{"target":"plume","label":"26 kN Thrust","accent":"teal"}]}
    3. 8 to 16 sculptural CAD & volumetric part lines:
       {"op":"part","id":"body","kind":"loftedShell","pos":[0,0.75,0],"size":[4.2,1.1,1.9],"tone":"clayLight","finish":"lacquer"}
       Allowed kinds:
       - Physical CAD: carBody (roadster/car shell with canopy), loftedShell (clean aerodynamic hull/fuselage/pod without canopy), airfoilWing, curvedRim, forgedWheel, cutawayCylinder, bladeRing, combustorRing, shaft, pipe, spring, gear, boxPlate, glassVessel, liquidVolume, gasVolume, pistonPlunger, fastenerRing, finArray, strut, strutBatch, tunedStrings, baseMount, sphere, cone, torus, arrow3D (3D force/velocity vector arrow along size/profile)
       - Volumetric forces/fluids/optics: airVolume, jetPlume, mistCone, flowRibbon (follows profile waypoints), rayBeam (laser/light/field beam along profile or +X)
       Allowed tones (Color Lock): clayLight, clayMid, clayDark, graphite (structural monochrome); orange, cobalt, ember, teal, gold (active focus & invisible forces only).
       Allowed finishes: clay, carbon, brushed, hexMesh, panelSeams, tread, woodGrain, lacquer, felt, castBronze, glass, emissive.
       Every part MUST sit physically grounded or mounted via explicit coordinates or "parent":"id". Never float disconnected shapes. Use carBody only for vehicles, loftedShell for hulls/fuselages/pods, sphere/cone/torus/arrow3D/rayBeam for physics, optics, orbits, and forces, and volumetric airVolume/jetPlume/mistCone/flowRibbon for invisible flows.
    4. One rig line with safe math expressions (variables: t, stepProgress, variant, control ids, prior sim vars; funcs: min, max, clamp, lerp, smoothstep, sin, cos, abs, exp, sqrt, pow, bump, ease, if):
       {"op":"rig","sim":[{"name":"thrust","expr":"power * 0.26"},{"name":"hover","expr":"max(0, (thrust - 17.65) * 0.08)"}],"bindings":[{"target":"body","property":"posY","expr":"0.75 + hover + sin(t * 2.5) * 0.04 * (hover > 0)"},{"target":"plume","property":"intensity","expr":"power / 100"}]}
       Binding properties: posX, posY, posZ, rotX, rotY, rotZ, scaleX, scaleY, scaleZ, scale, spinX, spinY, spinZ, intensity, fill, opacity, visible.
    5. Remaining 3 to 4 choreography step lines (s2..s5):
       Rules: at most 2 callouts per step; narration must be spoken English (1 to 2 sentences, no markdown, no em-dashes); vary camera angles and focus sets across steps so each beat teaches one physical cause-and-effect clearly.
    """

    private static let engineCSystemPrompt = """
    You are Zeus Visualize Studio (Engine C: 2D Tactile Braun/Rams Conceptual Instrument).
    Emit ONLY newline-delimited JSON (NDJSON). One compact JSON object per line. No markdown fences, no prose, no explanations outside JSON.

    Virtual stage coordinates: width 1000, height 640. Keep elements inside x: 60..940, y: 90..500 with generous whitespace.
    Line emission order (emit header + step 1 FIRST so voice starts speaking immediately while the interactive diagram builds live):
    1. One header line (include 1 to 2 interactive controls sliders that dynamically update plots, rates, or telemetry):
       {"op":"header","engine":"C","title":"Short Title","subtitle":"1-line mental model","theme":"light","variants":[{"id":"a","label":"Mode A"}],"defaultVariant":"a","controls":[{"id":"rate","label":"Load","unit":"req/s","min":1,"max":10,"step":1,"defaultValue":4}],"telemetry":[{"id":"hit","label":"Hit Rate","expr":"hitPct","unit":"%","decimals":0,"accent":"teal"}]}
    2. Opening step s1 IMMEDIATELY (so voice narration starts in under 1 second):
       {"op":"step","id":"s1","label":"01 Mental Model","narration":"One crisp spoken sentence introducing how the system works.","duration":6.0,"focus":["map","arc1","lane"],"accent":["arc1"],"callouts":[{"target":"lane","label":"O(1) Promotion","accent":"orange"}]}
    3. 4 to 9 tactile element lines:
       {"op":"element","id":"map","kind":"strip","label":"Hash Table","x":80,"y":120,"width":360,"height":110,"items":["K1","K2","K3","K4"],"activeIndex":1,"tone":"clayLight","accent":"orange"}
       Allowed kinds:
       - strip: Braun switchboard keycap strip (items array, activeIndex)
       - track: milled ordered lane with lift-arc promotion and drop-off eviction (items array, activeIndex, promotedIndex, evictedLabel, optional headLabel/tailLabel)
       - stageNode: tactile hardware module with label, subtitle, badge
       - arcLink: single-active-thread curved pointer from "id" or "id:index" to "id" or "id:index" (laneOffset, rate, accent)
       - flowPipe: bidirectional animated packet pipe from "id" to "id" (rate, accent)
       - plot: live 2D math curve responding to controls and t ("expr":"sin(x * freq + t) * amp","xMin":0,"xMax":6.28,"yMin":-1.5,"yMax":1.5,"xLabel":"Phase","yLabel":"Amplitude")
       - matrix: tactile 2D heatmap/attention/grid matrix ("rows":3,"cols":4,"values":[0.9,0.2,0.1,0.4,...],"items":["Q1","Q2",...],"activeIndex":0)
       Allowed tones: clayLight, clayMid, clayDark, graphite, orange, cobalt, ember, teal, gold.
    4. One rig line:
       {"op":"rig","sim":[{"name":"hitPct","expr":"clamp(92 - rate * 3, 40, 98)"}],"bindings":[{"target":"pipe1","property":"rate","expr":"rate * 0.35"}]}
    5. Remaining 3 to 4 step lines (s2..s5) showing clear state transitions via elementOverrides:
       Rules: at most 1 callout per step; narration must be spoken English (1 to 2 sentences, no markdown, no em-dashes); keep the diagram minimal and uncluttered.
    """
}
