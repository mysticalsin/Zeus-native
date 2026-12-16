import importlib.util
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[3]
_SPEC = importlib.util.spec_from_file_location("voice_latency_desktop", ROOT / "scripts/voice-latency.py")
voice_latency = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(voice_latency)

# Synthetic lines in the shape Zeus writes: milliseconds and counts only.
DESKTOP = (
    "2026-12-01T10:00:0{n}.000-05:00 voice-latency turn=d{n} key_up=0 transcript=120 request=- first_token=- "
    "first_sentence=- tts_request=- first_audio=- turn_end=900 ttfa=- route_decided={route} ax_snapshot=- "
    "frame_ready=150 model_first_line=- model_reply=- review_shown=- review_answered=- input_posted={posted} "
    "settle_done=300 verify_done=420 stop_requested={requested} stop_ack={ack} stop_ms={stop} rounds=1 brain=- model=- tts=- voice=- effect=- reason=\"-\""
)
VOICE_ONLY = (
    "2026-12-01T10:00:09.000-05:00 voice-latency turn=v1 key_up=0 transcript=300 request=320 first_token=780 "
    "first_sentence=1000 tts_request=1010 first_audio=1350 turn_end=4800 ttfa=1350 brain=anthropic-api "
    "model=m tts=e voice=v effect=60 reason=\"r\""
)


class DesktopLatencyScript(unittest.TestCase):
    def rows(self):
        lines = [DESKTOP.format(n=i, route=100 + i * 10, posted=200 + i * 20, requested="-", ack="-", stop="-") for i in range(1, 6)] + [VOICE_ONLY]
        return [voice_latency.parse(line) for line in lines]

    def test_desktop_rows_exclude_voice_only_turns(self):
        self.assertEqual(len(voice_latency.desktop_rows(self.rows())), 5)

    def test_summary_gives_p50_and_p95_per_reached_stage(self):
        text = voice_latency.desktop_summary(self.rows())
        self.assertIn("desktop turns: 5", text)
        route = [l for l in text.splitlines() if l.startswith("route_decided")][0]
        self.assertIn("130", route)  # p50 of 110..150
        self.assertIn("148", route)  # p95 interpolated
        posted = [l for l in text.splitlines() if l.startswith("input_posted")][0]
        self.assertIn("260", posted)
        self.assertNotIn("stop_ack", text)  # never reached: dashes are skipped
        self.assertNotIn("ax_snapshot", text)

    def test_summary_reports_the_stop_delta_when_a_stop_was_timed(self):
        stopped = DESKTOP.format(n=7, route=100, posted=200, requested=1000, ack=1045, stop=45)
        text = voice_latency.desktop_summary([voice_latency.parse(stopped)])
        stop_line = [l for l in text.splitlines() if l.startswith("stop_ms")][0]
        self.assertIn("45", stop_line)
        request_line = [l for l in text.splitlines() if l.startswith("stop_requested")][0]
        self.assertIn("1000", request_line)

    def test_no_desktop_turns_prints_nothing(self):
        self.assertEqual(voice_latency.desktop_summary([voice_latency.parse(VOICE_ONLY)]), "")

    def test_voice_summary_is_unchanged_by_desktop_rows(self):
        rows = self.rows()
        self.assertIn("turns: 6  with audio: 1", voice_latency.summary(rows))


if __name__ == "__main__":
    unittest.main()
