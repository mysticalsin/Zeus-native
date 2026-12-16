import Foundation
import Testing

/// Source lint for Zeus Live: no shadows, and every button has the pointer cursor and a hover state.
@Suite("Live lint")
struct LiveLintTests {
    private static var packageRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private static func swiftFiles(in relativeDirectory: String) throws -> [URL] {
        let directory = packageRoot.appendingPathComponent(relativeDirectory)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        return names.filter { $0.hasSuffix(".swift") }.sorted().map { directory.appendingPathComponent($0) }
    }

    private static func source(_ relativePath: String) throws -> String {
        try String(contentsOf: packageRoot.appendingPathComponent(relativePath), encoding: .utf8)
    }

    /// Every file under `Z/Live` plus the overlay views the Live cursor lives in.
    private static func shadowFreeFiles() throws -> [(name: String, text: String)] {
        var files = try swiftFiles(in: "Sources/Zeus/Live")
        for name in ["BuddyOverlayView", "BuddyModel", "BuddyController"] {
            files.append(packageRoot.appendingPathComponent("Sources/Zeus/Overlay/\(name).swift"))
        }
        return try files.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    @Test func noShadowOrBlurGlowInLiveOrTheTouchedOverlayViews() throws {
        let banned = [".shadow(", "hasShadow = true", "NSShadow", ".blur(", "shadowRadius", "shadowOpacity"]
        for file in try Self.shadowFreeFiles() {
            for pattern in banned {
                #expect(!file.text.contains(pattern), "\(file.name) uses \(pattern)")
            }
        }
    }

    @Test func theNotchStripMountCarriesNoShadowEither() throws {
        let view = try Self.source("Sources/Zeus/Notch/NotchView.swift")
        let start = try #require(view.range(of: "if let live = model.live, live.isVisible"))
        let end = try #require(view.range(of: "} else if NotchHoverNotify.mountAlert", range: start.upperBound..<view.endIndex))
        #expect(!view[start.lowerBound..<end.upperBound].contains(".shadow("))
    }

    @Test func onlyTheLiveButtonBuildsAButton() throws {
        for file in try Self.swiftFiles(in: "Sources/Zeus/Live") where file.lastPathComponent != "LiveButton.swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text.range(of: #"(?<![A-Za-z])Button\("#, options: .regularExpression) == nil, "\(file.lastPathComponent) builds a raw Button")
            #expect(!text.contains("NSButton"), "\(file.lastPathComponent) builds a raw NSButton")
        }
    }

    @Test func theLiveButtonHasThePointerCursorAndAHoverState() throws {
        let text = try Self.source("Sources/Zeus/Live/LiveButton.swift")
        #expect(text.contains("NSCursor.pointingHand.push()"))
        #expect(text.contains("NSCursor.pop()"))
        #expect(text.contains(".onHover"))
        #expect(text.contains("isHovering"))
        #expect(text.contains("strokeBorder(LiveRimStyle.outerLight.opacity(isHovering ? 1 : 0.55)"), "rim goes to full opacity on hover")
        #expect(text.contains("duration: 0.12"), "120 ms press")
    }

    @Test func everyLiveButtonCarriesAHelpLabel() throws {
        for file in try Self.swiftFiles(in: "Sources/Zeus/Live") where file.lastPathComponent != "LiveButton.swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            let uses = text.components(separatedBy: "LiveButton(").count - 1
            let labelled = text.components(separatedBy: "LiveButton(help:").count - 1
            #expect(uses == labelled, "\(file.lastPathComponent): a LiveButton without help text")
        }
    }

    @Test func noEmDashesInLiveSourcesOrCopy() throws {
        var files = try Self.swiftFiles(in: "Sources/Zeus/Live") + Self.swiftFiles(in: "Sources/ZeusCore/Live")
        files += try Self.swiftFiles(in: "Tests/ZeusCoreTests").filter { $0.lastPathComponent.hasPrefix("Live") || $0.lastPathComponent.hasPrefix("AnswerCard") }
        files += try Self.swiftFiles(in: "Tests/ZeusAppTests").filter { $0.lastPathComponent.hasPrefix("Live") }
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains("\u{2014}"), "\(file.lastPathComponent) has an em dash")
        }
    }
}
