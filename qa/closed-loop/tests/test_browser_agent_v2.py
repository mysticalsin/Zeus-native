import pathlib
import re
import unittest


REPO = pathlib.Path(__file__).resolve().parents[3]


class BrowserAgentV2ContractTests(unittest.TestCase):
    def test_clean_room_boundary_and_zero_gpl_vendoring(self):
        doc = (REPO / "docs/BROWSER-AGENT-ENHANCEMENTS.md").read_text(encoding="utf-8")
        self.assertIn("GNU GPL-3.0-or-later", doc)
        self.assertIn("Zero repositories, source files", doc)

        forbidden = re.compile(r"webbrain-one/webbrain|webbrain\.one|Emre Sokullu|GNU General Public License", re.IGNORECASE)
        for root_name in ("Sources", "extension/src", "Tests"):
            root = REPO / root_name
            for path in root.rglob("*"):
                if path.is_file() and path.suffix in {".swift", ".ts", ".js", ".mjs", ".json"}:
                    content = path.read_text(encoding="utf-8", errors="ignore")
                    self.assertIsNone(
                        forbidden.search(content),
                        f"Unexpected GPL/third-party reference in {path.relative_to(REPO)}",
                    )

    def test_browser_agent_v2_settings_catalog_consumers_and_import_guard(self):
        catalog = (REPO / "Sources/Zeus/App/SettingsCatalog.swift").read_text(encoding="utf-8")
        features_page = (REPO / "Sources/Zeus/Settings/GSFeaturesPage.swift").read_text(encoding="utf-8")
        feature_settings = (REPO / "Sources/ZeusCore/FeatureSettings.swift").read_text(encoding="utf-8")
        settings_store = (REPO / "Sources/Zeus/App/SettingsStore.swift").read_text(encoding="utf-8")

        for setting_id in ("browserAgent.mode", "browserAgent.planBeforeAct", "browserAgent.watchesEnabled"):
            quoted = f'"{setting_id}"'
            self.assertIn(quoted, catalog, f"{setting_id} missing from SettingsCatalog.swift")
            self.assertIn(quoted, features_page, f"{setting_id} missing from GSFeaturesPage.swift")
            self.assertIn(quoted, feature_settings, f"{setting_id} missing from FeatureSettings.swift")

        import_block_match = re.search(
            r"static let neverEnabledByImport:\s*Set<String>\s*=\s*\[(.*?)\]",
            settings_store,
            re.DOTALL,
        )
        self.assertIsNotNone(import_block_match, "neverEnabledByImport set not found")
        self.assertIn('"browserAgent.watchesEnabled"', import_block_match.group(1))

    def test_extension_inspect_never_reads_input_values_and_blocks_incognito(self):
        page_ts = (REPO / "extension/src/page.ts").read_text(encoding="utf-8")
        sw_ts = (REPO / "extension/src/sw.ts").read_text(encoding="utf-8")

        inspect_start = page_ts.index("export function inspectPage(")
        inspect_end = page_ts.index("export function mediaState()", inspect_start)
        inspect_body = page_ts[inspect_start:inspect_end]
        self.assertNotIn(".value", inspect_body, "inspectPage must never read form input .value")
        self.assertNotIn(".defaultValue", inspect_body, "inspectPage must never read form input .defaultValue")

        sw_start = sw_ts.index('case "page.inspect":')
        sw_end = sw_ts.index('case "tab.back":', sw_start)
        sw_body = sw_ts[sw_start:sw_end]
        self.assertIn("preTab.incognito", sw_body, "page.inspect must reject incognito tabs before validatedTarget")
        self.assertIn("active.incognito", sw_body, "page.inspect must reject active incognito tabs before captureTarget")
        self.assertIn("ensureScriptable", sw_body, "page.inspect must enforce scriptable URLs")


if __name__ == "__main__":
    unittest.main()
