import Testing
@testable import ZeusCore

@Suite("Music and Murmure gray card")
struct HomeGraySelectionTests {
    @Test func musicAndMurmurWearTheHomeCardAndTheLastFourShareSelection() {
        #expect(HomeGraySelection.cardTabs == ["dictation", "music"])
        #expect(HomeGraySelection.wraps(rawTab: "dictation"))
        #expect(HomeGraySelection.wraps(rawTab: "music"))
        #expect(!HomeGraySelection.wraps(rawTab: "home"))
        #expect(!HomeGraySelection.wraps(rawTab: "Murmure"))
        #expect(!HomeGraySelection.wraps(rawTab: "Music"))
        #expect(!HomeGraySelection.wraps(rawTab: "Dictation"))
        #expect(!HomeGraySelection.wraps(rawTab: ""))

        for tab in HomeGraySelection.knownTabs {
            let wrapped = tab == "dictation" || tab == "music"
            #expect(HomeGraySelection.wraps(rawTab: tab) == wrapped)
        }
        for tab in ["today", "calendar", "todo", "weather", "focus", "chat", "clipboard", "agents", "shelf"] {
            #expect(!HomeGraySelection.wraps(rawTab: tab))
        }

        #expect(HomeGraySelection.cluster == ["today", "music", "calendar", "todo", "weather"])
        #expect(HomeGraySelection.lastFour == ["music", "calendar", "todo", "weather"])
        #expect(HomeGraySelection.lastFourSymbols == ["music.note", "calendar", "checklist", "cloud.sun.fill"])
        #expect(Set(HomeGraySelection.lastFourSymbols).count == HomeGraySelection.lastFour.count)
        let reserved = ["square.grid.2x2.fill", "sun.horizon.fill", "water.waves"]
        #expect(Set(HomeGraySelection.lastFourSymbols).isDisjoint(with: Set(reserved)))

        #expect(HomeGraySelection.pillRed == 53)
        #expect(HomeGraySelection.pillGreen == 53)
        #expect(HomeGraySelection.pillBlue == 55)
        let gray = (red: HomeGraySelection.pillRed, green: HomeGraySelection.pillGreen, blue: HomeGraySelection.pillBlue)
        for tab in HomeGraySelection.lastFour {
            #expect(HomeGraySelection.sharesSelection(tab))
            #expect(HomeGraySelection.selectedFill(rawTab: tab) == gray)
        }
        for tab in ["today", "dictation", "home", "chat", "Murmure", ""] {
            #expect(!HomeGraySelection.sharesSelection(tab))
            #expect(HomeGraySelection.selectedFill(rawTab: tab) == nil)
        }
        let fills = HomeGraySelection.lastFour.compactMap { HomeGraySelection.selectedFill(rawTab: $0) }
        #expect(Set(fills.map { "\($0.red),\($0.green),\($0.blue)" }).count == 1)
    }
}
