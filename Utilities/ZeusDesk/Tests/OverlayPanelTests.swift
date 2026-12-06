// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// AppKit describes a non-activating panel as a system dialog, which tiling
/// window managers track and list on whichever space is current. The shared
/// panel class is compiled here and created deferred, so no window is shown;
/// each floating surface's own file is read for the class it builds.
enum OverlayPanelTests {
    static func run(_ suite: TestSuite) {
        // The Clipboard History window keeps a title bar strip to drag it by.
        for style: NSWindow.StyleMask in [[.borderless, .nonactivatingPanel],
                                          [.titled, .closable, .fullSizeContentView, .nonactivatingPanel]] {
            let overlay = OverlayPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40),
                                       styleMask: style, backing: .buffered, defer: true)
            suite.expect(overlay.accessibilitySubrole() == .unknown,
                         "a floating overlay describes itself as an undescribed window, so window managers skip it")
            suite.expect(overlay.accessibilityRole() == .window && overlay.isAccessibilityElement(),
                         "a floating overlay stays an accessible window for assistive technology")
        }

        // HUDs, previews, pickers and the menu's positioning helper: none is a
        // document window, and each floats over other apps' windows.
        let surfaces = [
            "Sources/Desk/App/AppDelegate.swift",
            "Sources/Desk/UI/PermissionGuideOverlay.swift",
            "Sources/Desk/UI/QuitProtection/QuitProtectionHUD.swift",
            "Sources/Desk/Services/QuickTools/QuickToolHUD.swift",
            "Sources/Desk/Services/QuickTools/CaptureRegionGuide.swift",
            "Sources/Desk/Services/QuickTools/QuickLauncherService.swift",
            "Sources/Desk/Services/QuickTools/CameraPreviewService.swift",
            "Sources/Desk/Services/QuickTools/RecentCaptureService.swift",
            "Sources/Desk/Services/QuickTools/ScreenshotSelectionController.swift",
            "Sources/Desk/Services/QuickTools/ScreenshotQuickPreviewController.swift",
            "Sources/Desk/Services/QuickTools/ScreenshotPinController.swift",
            "Sources/Desk/Services/QuickTools/QRResultController.swift",
            "Sources/Desk/Services/QuickTools/ScratchpadService.swift",
            "Sources/Desk/Services/Snippets/SnippetLibraryService.swift",
            "Sources/Desk/Services/Clipboard/ClipboardHistoryService.swift",
            "Sources/Desk/Services/CommandBar/CommandBarService.swift",
            "Sources/Desk/Services/Switcher/AppSwitcher.swift",
            "Sources/Desk/Services/RadialMenu/RadialMenuService.swift",
            "Sources/Desk/Services/RadialMenu/RadialNowPlayingService.swift",
            "Sources/Desk/Services/DockPreview/DockPreviewService.swift",
            "Sources/Desk/Services/WindowLayout/WindowLayoutService.swift",
            "Sources/Desk/Services/DiskImageInstaller/DiskImageInstallerService.swift",
            "Sources/Desk/Services/Finder/FinderCutPaste.swift",
            "Sources/Desk/Services/Display/BrightnessOSD.swift",
            "Sources/Desk/Services/CleaningMode/CleaningModeManager.swift",
            "Sources/Desk/Services/Recorder/RecorderIndicator.swift",
        ]
        for path in surfaces {
            let source = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            suite.expect(source.range(of: #"\bOverlayPanel\(contentRect|:\s*OverlayPanel\b"#,
                                      options: .regularExpression) != nil
                         && !source.contains("NSPanel(contentRect")
                         && source.range(of: #"class \w+:\s*NSPanel\b"#, options: .regularExpression) == nil,
                         "\(path) builds its floating panels as overlays, which window managers do not list")
        }
    }
}
