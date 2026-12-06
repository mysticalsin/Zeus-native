import Foundation
import Testing
@testable import ZeusCore

@Suite("Windows path layout")
struct ZeusPathLayoutTests {
    private let macHome = "/Users/ada"
    private let windowsAppData = #"C:\Users\ada\AppData\Roaming"#

    private func slash(_ path: String) -> String {
        path.replacingOccurrences(of: "\\", with: "/")
    }

    @Test func macOSSupportStaysUnderLibraryApplicationSupport() {
        let path = ZeusPathLayout.supportDisplayPath(home: macHome, appData: windowsAppData, override: nil, host: .macOS)
        #expect(path == "/Users/ada/Library/Application Support/Zeus")
        #expect(ZeusPathLayout.supportRelativePath(on: .macOS) == "Library/Application Support/Zeus")
        #expect(!path.contains("AppData"))
        #expect(!path.contains("\\"))
        #expect(ZeusPathLayout.share(of: "Library") == "unlisted")
    }

    @Test func windowsSupportIsTheRoamingZeusFolder() {
        let path = ZeusPathLayout.supportDisplayPath(home: macHome, appData: windowsAppData, override: nil, host: .windows)
        #expect(path == #"C:\Users\ada\AppData\Roaming\Zeus"#)
        #expect(ZeusPathLayout.supportRelativePath(on: .windows) == "Zeus")
        #expect(!path.contains("Library"))
        #expect(!path.contains("Application Support"))
        #expect(!path.contains("/"))
        let doubled = ZeusPathLayout.supportDisplayPath(home: macHome, appData: #"C:\Users\ada\AppData\Roaming\"#, override: nil, host: .windows)
        #expect(doubled == #"C:\Users\ada\AppData\Roaming\Zeus"#)
        let macDoubled = ZeusPathLayout.supportDisplayPath(home: "/Users/ada/", appData: windowsAppData, override: nil, host: .macOS)
        #expect(macDoubled == "/Users/ada/Library/Application Support/Zeus")
    }

    @Test func anOverrideReplacesEitherHost() {
        let windows = ZeusPathLayout.supportDisplayPath(home: macHome, appData: windowsAppData, override: #"D:\zeus-test"#, host: .windows)
        let mac = ZeusPathLayout.supportDisplayPath(home: macHome, appData: windowsAppData, override: "/tmp/zeus-test", host: .macOS)
        #expect(windows == #"D:\zeus-test"#)
        #expect(mac == "/tmp/zeus-test")
        let empty = ZeusPathLayout.supportDisplayPath(home: macHome, appData: windowsAppData, override: "", host: .windows)
        #expect(empty == #"C:\Users\ada\AppData\Roaming\Zeus"#)
        #expect(ZeusPathLayout.supportDisplayPath(home: "", appData: "", override: nil, host: .windows) == "Zeus")
        #expect(ZeusPathLayout.supportDisplayPath(home: "", appData: "", override: nil, host: .macOS) == "Library/Application Support/Zeus")
    }

    @Test func sharedInteriorNamesMatchOnBothHosts() {
        #expect(ZeusPathLayout.sharedInteriorNames == [
            "bin", "ChromeExtension", "runs", "zeus.sock", "chrome.sock",
            "insomnia-journal.json", "hands-commands.log", "learned-shortcuts.json",
        ])
        let macSupport = ZeusPathLayout.supportDisplayPath(home: macHome, appData: "", override: nil, host: .macOS)
        let winSupport = ZeusPathLayout.supportDisplayPath(home: "", appData: windowsAppData, override: nil, host: .windows)
        #expect(ZeusPathLayout.interiorDisplayPath(support: macSupport, name: "bin", host: .macOS) == "/Users/ada/Library/Application Support/Zeus/bin")
        #expect(ZeusPathLayout.interiorDisplayPath(support: winSupport, name: "bin", host: .windows) == #"C:\Users\ada\AppData\Roaming\Zeus\bin"#)
        #expect(ZeusPathLayout.interiorDisplayPath(support: winSupport, name: "runs", host: .windows).hasSuffix(#"\runs"#))
        for name in ZeusPathLayout.sharedInteriorNames {
            #expect(ZeusPathLayout.share(of: name) == "shared-interior")
            #expect(!ZeusPathLayout.macOSOnlyMarkers.contains(name))
        }
    }

    @Test func theReadoutDoesNotSpeakEitherPath() {
        let mac = ZeusPathLayout.supportDisplayPath(home: macHome, appData: "", override: nil, host: .macOS)
        let win = ZeusPathLayout.supportDisplayPath(home: "", appData: windowsAppData, override: nil, host: .windows)
        let spokenWindows = ZeusPathReadout.title(override: win, note: "")
        let spokenMac = ZeusPathReadout.title(override: mac, note: "")
        #expect(spokenWindows == "Moved")
        #expect(spokenMac == "Moved")
        #expect(!spokenWindows.contains("AppData"))
        #expect(!spokenWindows.contains("Roaming"))
        #expect(!spokenWindows.contains("Zeus"))
        #expect(!spokenMac.contains("Library"))
        #expect(!spokenMac.contains("Application"))
        #expect(ZeusPathReadout.title(override: nil, note: "") == "Home")
        #expect(ZeusPathReadout.title(override: "", note: "") == "Home")
        #expect(ZeusPaths.supportReadout(override: win) == "Moved")
        #expect(!ZeusPaths.supportReadout(override: mac).contains("/Users"))
    }

    @Test func macOSAppTargetMarkersStayOutOfTheSharedLayout() {
        #expect(ZeusPathLayout.share(of: ZeusPathLayout.sharedSource) == "shared-source")
        #expect(ZeusPathLayout.sharedSource == "Sources/ZeusCore/ZeusPaths.swift")
        for marker in ZeusPathLayout.macOSOnlyMarkers {
            #expect(ZeusPathLayout.share(of: marker) == "macOS-only")
            #expect(marker != "Sources/ZeusCore")
            #expect(!marker.hasPrefix("Sources/ZeusCore"))
        }
        #expect(ZeusPathLayout.macOSOnlyMarkers.contains("Sources/Zeus"))
        #expect(ZeusPathLayout.macOSOnlyMarkers.contains("FluidAudio"))
        #expect(ZeusPathLayout.macOSOnlyMarkers.contains("unix-socket-transport"))
        #expect(ZeusPathLayout.macOSOnlyMarkers.contains("chrome-native-host-file"))
        #expect(ZeusPathLayout.windowsChromeNativeHostRegistry == #"HKCU\Software\Google\Chrome\NativeMessagingHosts\com.zeus.bridge"#)
        #expect(!ZeusPathLayout.windowsChromeNativeHostRegistry.contains("Library"))
    }

    @Test func locatedSupportDirectoryKeepsTheMacSuffixAndTheWindowsFolder() {
        let home = URL(fileURLWithPath: "/Users/ada", isDirectory: true)
        let appData = URL(fileURLWithPath: "/roaming", isDirectory: true)
        let mac = ZeusPaths.locatedSupportDirectory(home: home, appData: appData, override: nil, host: .macOS)
        let macSlash = slash(mac.path)
        #expect(macSlash.hasSuffix("Users/ada/Library/Application Support/Zeus"))
        #expect(macSlash.contains("Library/Application Support/Zeus"))
        #expect(!macSlash.contains("AppData"))
        let windows = ZeusPaths.locatedSupportDirectory(home: home, appData: appData, override: nil, host: .windows)
        let windowsSlash = slash(windows.path)
        #expect(windows.lastPathComponent == "Zeus")
        #expect(windowsSlash.hasSuffix("/Zeus"))
        #expect(!windowsSlash.contains("Library"))
        #expect(!windowsSlash.contains("Application Support"))
        let moved = ZeusPaths.locatedSupportDirectory(home: home, appData: appData, override: "/tmp/zeus-test", host: .windows)
        #expect(slash(moved.path).hasSuffix("tmp/zeus-test"))
        let empty = ZeusPaths.locatedSupportDirectory(home: home, appData: appData, override: "", host: .macOS)
        #expect(slash(empty.path).hasSuffix("Users/ada/Library/Application Support/Zeus"))
    }

    @Test func thisCompilationUsesTheMacLayoutUnlessItIsWindows() {
        #if os(Windows)
        #expect(ZeusPaths.compiledHost == .windows)
        #else
        #expect(ZeusPaths.compiledHost == .macOS)
        #endif
        #expect(ZeusPaths.binDirectory.lastPathComponent == ZeusPathLayout.binDirectoryName)
        #expect(ZeusPaths.extensionDirectory.lastPathComponent == ZeusPathLayout.chromeExtensionDirectoryName)
        #expect(ZeusPaths.insomniaJournal.lastPathComponent == ZeusPathLayout.insomniaJournalFileName)
        #expect(ZeusPaths.handsLog.lastPathComponent == ZeusPathLayout.handsLogFileName)
        #expect(ZeusPaths.learnedShortcuts.lastPathComponent == ZeusPathLayout.learnedShortcutsFileName)
        #expect(ZeusPaths.socket.lastPathComponent == ZeusPathLayout.socketFileName)
        #expect(ZeusPaths.chromeSocket.lastPathComponent == ZeusPathLayout.chromeSocketFileName)
    }
}
