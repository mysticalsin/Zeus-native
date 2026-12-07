"""The top-bar daily pages keep a control that speaks the weather and the agenda already on screen."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[3]


class DailyPagePickupLint(unittest.TestCase):
    def test_today_weather_and_calendar_pages_expose_hear_controls(self):
        today = (ROOT / "Sources/Zeus/TopBar/TodayPages.swift").read_text()
        pages = (ROOT / "Sources/Zeus/TopBar/TopBarViews.swift").read_text()
        home = (ROOT / "Sources/Zeus/TopBar/HomeWidgetViews.swift").read_text()
        pickup = (ROOT / "Sources/ZeusCore/Present/DailyPagePickup.swift").read_text()
        self.assertIn('identifier: "today.hear"', today)
        self.assertIn("speakBrief()", today)
        self.assertIn('identifier: "weather.hear"', pages)
        self.assertIn("sayForecast()", pages)
        self.assertIn('identifier: "calendar.hearAgenda"', pages)
        self.assertIn("speakAgenda()", pages)
        self.assertIn('identifier: "agenda.hear"', home)
        self.assertIn("func degrees(celsius: Double, useCelsius: Bool)", pickup)
        self.assertIn("func weather(degrees: Int, phrase: String, place: String, ready: Bool)", pickup)
        self.assertIn("DailyPagePickup.weather", pages)
        self.assertIn("DailyPagePickup.briefWeather", (ROOT / "Sources/Zeus/TopBar/TodayController.swift").read_text())
        self.assertNotIn("Soft Digest", pickup)
        self.assertNotIn("#754", pickup)


if __name__ == "__main__":
    unittest.main()
