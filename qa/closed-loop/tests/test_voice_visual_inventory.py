#!/usr/bin/env python3
"""Recount live explain-draw sources against docs/VOICE-VISUAL-INVENTORY.md.

This reads files. It does not compile Swift, play audio, or draw a window.
A match here is not a PASS for any commit.
"""
from pathlib import Path
import re
import unittest


ROOT = Path(__file__).resolve().parents[3]
INVENTORY = ROOT / "docs/VOICE-VISUAL-INVENTORY.md"
HOST = ROOT / "Sources/Zeus/App/VoiceTurnExplainHost.swift"
PRESENT = ROOT / "Sources/ZeusCore/Present"
ROUTER = ROOT / "Sources/ZeusCore/VoiceVisual/VoiceVisualExplain.swift"
SCENE = ROOT / "Sources/ZeusCore/VoiceVisual/VoiceVisualScene.swift"
TALK = ROOT / "Sources/ZeusCore/Present/TalkDraw.swift"
SCHEDULE = ROOT / "Sources/ZeusCore/Present/ExplainShowcase.swift"

MEMBERS = ("var draw:", "var schedule:", "func boltCaption", "func guideBolt")
SYNC = re.compile(r"<!-- explain-draw-sync\n(?P<body>.*?)\n-->", re.S)


def sync_block(text):
    match = SYNC.search(text)
    if match is None:
        raise AssertionError("inventory is missing the explain-draw-sync block")
    rows = {}
    for line in match.group("body").splitlines():
        key, value = line.split(":", 1)
        rows[key.strip()] = value.strip()
    return rows


def csv(value):
    return [part for part in value.split(",") if part]


def plan_extensions(text):
    return re.findall(r"(?m)^extension (\w+): ExplainDrawPlan \{\}", text)


def plan_structs():
    found = []
    omitted = []
    for path in sorted(PRESENT.glob("*Draw.swift")):
        text = path.read_text()
        names = re.findall(r"(?m)^public struct (\w+Draw)\b", text)
        if len(names) != 1:
            raise AssertionError(f"{path.name} declares {names}")
        if all(member in text for member in MEMBERS):
            found.append(names[0])
        else:
            omitted.append(names[0])
    return found, omitted


def route_groups(text):
    groups = {}
    for match in re.finditer(r"static let explainAskRoutesGroup(\d+):", text):
        start = match.end()
        end = text.find("\n    ]", start)
        groups[int(match.group(1))] = text[start:end].count("ExplainAskRoute(match:")
    return groups


def talk_shapes(text):
    start = text.find("public enum Shape")
    end = text.find("public struct Mark", start)
    return re.findall(r"case (ring|arrow|ink|card)\b", text[start:end])


def projection(text):
    start = text.find("private static func mark(")
    switch = text.find("switch object.kind", start)
    end = text.find("private static func mentionsOnScreen", switch)
    body = text[switch:end]
    groups = {}
    undrawn = []
    for match in re.finditer(r"case ((?:\.(\w+),?\s*)+):\n(?P<body>.*?)(?=\n        case |\n        \})", body, re.S):
        kinds = re.findall(r"\.(\w+)", match.group(1))
        chunk = match.group("body")
        shape = re.search(r"shape: \.(ring|arrow|ink|card)\b", chunk)
        if shape:
            groups[shape.group(1)] = kinds
        elif "return nil" in chunk:
            undrawn = kinds
        else:
            raise AssertionError(f"unreadable projection for {kinds}")
    return groups, undrawn


def kind_cases(text):
    match = re.search(r"public enum VoiceVisualKind:.*?\{(?P<body>.*?\n)\}", text, re.S)
    if match is None:
        raise AssertionError("VoiceVisualKind is missing")
    names = []
    for line in match.group("body").splitlines():
        found = re.match(r"\s*case ([a-zA-Z0-9, ]+)", line)
        if found:
            names.extend(part.strip() for part in found.group(1).split(","))
    return names


def speech_kinds(text):
    match = re.search(r"let draws = (?P<expr>kinds\.contains\(\.\w+\)(?: \|\| kinds\.contains\(\.\w+\))*)", text)
    if match is None:
        raise AssertionError("speech-while-drawing expression is missing")
    return re.findall(r"kinds\.contains\(\.(\w+)\)", match.group("expr"))


class VoiceVisualInventoryTests(unittest.TestCase):
    def test_inventory_matches_live_explain_draw_plans(self):
        host = HOST.read_text()
        inventory = INVENTORY.read_text()
        block = sync_block(inventory)
        extensions = plan_extensions(host)
        structs, omitted = plan_structs()
        groups = route_groups(host)
        shapes = talk_shapes(TALK.read_text())
        router = ROUTER.read_text()
        projected, undrawn = projection(router)
        spoken = speech_kinds(router)
        gap = re.search(r"static let gap: TimeInterval = ([0-9.]+)", SCHEDULE.read_text())
        marks = re.search(r"static let maxMarks = (\d+)", TALK.read_text())
        comment = re.search(r"drives all (\d+) card animations", host)

        self.assertIsNotNone(gap)
        self.assertIsNotNone(marks)
        self.assertIsNotNone(comment)
        self.assertEqual(len(extensions), len(set(extensions)))
        self.assertEqual(extensions, structs)
        self.assertEqual(int(comment.group(1)), len(extensions))
        self.assertEqual(int(block["plans"]), len(extensions))
        self.assertEqual(csv(block["omit"]), omitted)
        self.assertEqual([int(part) for part in csv(block["groups"])], sorted(groups))
        self.assertEqual(int(block["routes"]), sum(groups.values()))
        self.assertEqual(csv(block["shapes"]), shapes)
        self.assertEqual(block["max-marks"], marks.group(1))
        self.assertEqual(block["gap-seconds"], gap.group(1))
        self.assertEqual(csv(block["speech-kinds"]), spoken)
        for shape in shapes:
            self.assertEqual(csv(block[f"project-{shape}"]), projected[shape])
        self.assertEqual(csv(block["undrawn"]), undrawn)
        self.assertEqual(set(projected) | {"undrawn"}, set(shapes) | {"undrawn"})
        covered = [kind for kinds in projected.values() for kind in kinds] + undrawn
        declared = kind_cases(SCENE.read_text())
        self.assertEqual(sorted(covered), sorted(declared))
        self.assertEqual(len(covered), len(declared))
        self.assertIn('text: "Question"', router)
        self.assertEqual(block["fallback"], "Question")
        self.assertIn("f808aa66", inventory)
        self.assertIn("not a PASS", inventory)
        self.assertIn("ExplainDrawPlan", inventory)
        self.assertNotIn("#754", inventory)
