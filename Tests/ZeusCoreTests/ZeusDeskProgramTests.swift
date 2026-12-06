import Testing
@testable import ZeusCore

@Suite("Zeus Desk program")
struct ZeusDeskProgramTests {
    @Test func theSiblingKeepsItsOwnIdentity() {
        #expect(ZeusDeskProgram.bundleIdentifier == "app.zeus.desk")
        #expect(ZeusDeskProgram.executableName == "ZeusDesk")
        #expect(ZeusDeskProgram.displayName == "Zeus Desk")
        #expect(ZeusDeskProgram.sourcePath == "Utilities/ZeusDesk")
        #expect(!ZeusDeskProgram.bundleIdentifier.contains("vorssaint"))
        #expect(ZeusDeskProgram.executableName != "Vorssaint")
    }
}
