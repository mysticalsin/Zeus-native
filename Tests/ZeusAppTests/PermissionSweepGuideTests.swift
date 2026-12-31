import AppKit
import Testing
@testable import Zeus

/// The guide floats over System Settings and the Allow dialog. A step change must not take the keyboard
/// from whichever of those is frontmost. Return and Escape fire only after the guide itself is focused.
@MainActor
@Suite("Permission sweep guide keyboard", .serialized)
struct PermissionSweepGuideTests {
    /// Runs first, and nothing else is made key here. An unbundled test process stays a regular app, and AppKit may activate it when
    /// any of its windows becomes key, so a stand-in window would hide who did it.
    @Test func showingTheGuideDoesNotActivateZeus() {
        let application = NSApplication.shared
        let wasActive = application.isActive
        let guide = PermissionSweepGuide(runner: PermissionSweepRunner(
            services: OnboardingServices(permissions: PermissionsModel())))
        defer { guide.close() }
        guide.show()
        #expect(application.isActive == wasActive, "the first step")
        guide.show()
        #expect(application.isActive == wasActive, "a step change")
    }

    @Test func aStepChangeWhileAnotherAppIsFrontmostDoesNotMakeThePanelKey() throws {
        let front = KeyStandInWindow(contentRect: NSRect(x: 40, y: 40, width: 80, height: 40),
                                     styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered,
                                     defer: false)
        front.orderFrontRegardless()
        front.makeKey()
        let frontWasKey = front.isKeyWindow
        let runner = PermissionSweepRunner(services: OnboardingServices(permissions: PermissionsModel()))
        let guide = PermissionSweepGuide(runner: runner)
        defer {
            guide.close()
            front.orderOut(nil)
        }
        // Each step calls show(). The second call is the step change while the other window is frontmost.
        guide.show()
        guide.show()
        let panel = try #require(Mirror(reflecting: guide).descendant("panel") as? NSPanel)
        #expect(!panel.becomesKeyOnlyIfNeeded)
        #expect(panel.canBecomeKey)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.isKeyWindow)
        if frontWasKey { #expect(front.isKeyWindow) }
    }

    @Test func aClickInTheGuideArmsTheKeyboardWithoutShowTakingKey() throws {
        let application = NSApplication.shared
        // swift test is unbundled, so it has no LSUIElement and stays .regular. A synthetic
        // leftMouseDown never reaches the window server, and AppKit then activates a regular
        // process when the panel becomes key. The shipped app uses ZeusActivation.configure.
        let originalPolicy = application.activationPolicy()
        ZeusActivation.configure(application)
        let afterSetup = application.isActive
        defer {
            if application.activationPolicy() != originalPolicy {
                _ = application.setActivationPolicy(originalPolicy)
            }
        }
        let runner = PermissionSweepRunner(services: OnboardingServices(permissions: PermissionsModel()))
        let guide = PermissionSweepGuide(runner: runner)
        defer { guide.close() }
        guide.show()
        guide.show()
        let panel = try #require(Mirror(reflecting: guide).descendant("panel") as? NSPanel)
        let content = try #require(panel.contentView)
        #expect(!panel.isKeyWindow)
        #expect(panel.canBecomeKey)
        #expect(!panel.becomesKeyOnlyIfNeeded)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(application.isActive == afterSetup, "showing the guide must not activate Zeus")
        let point = NSPoint(x: content.bounds.midX, y: content.bounds.midY)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point,
                                                    modifierFlags: [],
                                                    timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: panel.windowNumber,
                                                    context: nil,
                                                    eventNumber: 1,
                                                    clickCount: 1,
                                                    pressure: 1))
        panel.sendEvent(down)
        #expect(panel.isKeyWindow)
        #expect(application.isActive == afterSetup, "a click in the guide must not activate Zeus")
    }
}

/// A borderless window that can be key, standing in for System Settings or the Allow dialog. It never activates the
/// app itself, so an activation seen in a test comes from the guide.
private final class KeyStandInWindow: NSPanel {
    override var canBecomeKey: Bool { true }
}
