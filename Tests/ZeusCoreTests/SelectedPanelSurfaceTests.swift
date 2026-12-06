import Testing
@testable import ZeusCore

@Suite("Murmur and Music gray selection")
struct SelectedPanelSurfaceTests {
    /// Every `TopBarTab` raw value. A new tab stays off this surface until the rule names it.
    private static let everyTab = [
        "home", "today", "agents", "chat", "notifications", "music", "calendar", "todo",
        "reminders", "weather", "clipboard", "shelf", "focus", "dictation", "teleprompter",
        "insomnia", "polyglot", "recordly", "scribe", "usage", "machine", "continuity",
        "waves", "tiling",
    ]

    @Test func murmurAndMusicUseTheGraySelection() {
        #expect(SelectedPanelSurface.wrapped == ["dictation", "music"])
        #expect(SelectedPanelSurface.wraps(rawTab: SelectedPanelSurface.murmur))
        #expect(SelectedPanelSurface.wraps(rawTab: SelectedPanelSurface.music))
        #expect(SelectedPanelSurface.usesHomeGray(rawTab: "home"))
        #expect(!SelectedPanelSurface.wraps(rawTab: "home"), "Home's cards already draw the surface")
        for tab in Self.everyTab {
            let wrapped = tab == "dictation" || tab == "music"
            #expect(SelectedPanelSurface.wraps(rawTab: tab) == wrapped)
            #expect(SelectedPanelSurface.usesHomeGray(rawTab: tab) == (tab == "home" || wrapped))
        }
        for tab in ["today", "calendar", "todo", "weather", "focus", "chat", "clipboard", "agents", "shelf", "notifications", "recordly", "scribe"] {
            #expect(!SelectedPanelSurface.wraps(rawTab: tab))
            #expect(!SelectedPanelSurface.usesHomeGray(rawTab: tab))
        }
        #expect(!SelectedPanelSurface.wraps(rawTab: "Murmure"))
        #expect(!SelectedPanelSurface.wraps(rawTab: "Music"))
        #expect(!SelectedPanelSurface.wraps(rawTab: "Dictation"))
        #expect(!SelectedPanelSurface.wraps(rawTab: ""))
    }
}
