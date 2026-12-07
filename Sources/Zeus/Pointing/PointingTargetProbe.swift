import ApplicationServices
import CoreGraphics
import Foundation
import ZeusCore

/// What the Accessibility hit test returned. Plain values only: no `AXUIElement` ever leaves
/// this file, so nothing here crosses an actor boundary unsafely.
struct PointingRawTarget: Sendable, Equatable {
    var role: String
    var subrole: String?
    var label: String?
    /// `AXIdentifier`, used only by the self-test. It is never sent to a model.
    var identifier: String? = nil
    /// Quartz global points (top-left origin), the Accessibility coordinate space.
    var axFrame: CGRect
    var isSecure: Bool
}

/// AX element under a point: `AXUIElementCopyElementAtPosition` on the system-wide element with a
/// 0.1 s messaging timeout. Reads role, subrole, a short title/description and the frame. It never
/// reads a value, so a password field's contents cannot be collected; a secure field also drops
/// its label.
///
/// Needs Accessibility trust, which the owner grants; this never asks for it.
enum PointingTargetProbe {
    static let messagingTimeout: Float = 0.1
    /// Overall budget for one probe, including the attribute reads.
    static let budget: TimeInterval = 0.05

    /// Runs on the main actor immediately before the system hit test. The controller hides its
    /// full-screen drawing here so the element under the pointer is the control, not that panel.
    @MainActor static var prepareHitTest: (@MainActor () -> Void)?
    @MainActor static var finishHitTest: (@MainActor () -> Void)?

    /// Main actor only: AX calls from this process stay on the main thread (repo rule). Each call is
    /// bounded by the 0.1 s messaging timeout and the attribute reads by `budget`.
    /// `quartzPoint` is already in Quartz global space.
    ///
    /// A full-screen drawing panel of this app is an `AXGroup` the system hit test returns even
    /// after `ignoresMouseEvents` and `orderOut` in the same turn. When that happens, look through
    /// this app's own smaller windows (the fixture, or the control the owner pointed at in Zeus)
    /// and, if the panel was only covering another app, let the window server drop it and ask again.
    @MainActor static func hitTest(atQuartzPoint point: CGPoint) -> PointingRawTarget? {
        guard AXIsProcessTrusted(), point.x.isFinite, point.y.isFinite else { return nil }
        if insideHitTest {
            prepareHitTest?()
            defer { finishHitTest?() }
            return copy(at: point)
        }
        insideHitTest = true
        defer { insideHitTest = false }
        prepareHitTest?()
        defer { finishHitTest?() }
        guard var found = copy(at: point) else { return controlInOurWindow(at: point) }
        if coversTheScreen(found) {
            if let local = controlInOurWindow(at: point) { return local }
            RunLoop.current.run(mode: .common, before: Date(timeIntervalSinceNow: 0.05))
            prepareHitTest?()
            defer { finishHitTest?() }
            if let again = copy(at: point) { found = again }
            if coversTheScreen(found), let local = controlInOurWindow(at: point) { return local }
        }
        return found
    }

    @MainActor private static var insideHitTest = false

    /// Our own full-screen panel: no identifier, and large enough that it cannot be the fixture window.
    @MainActor private static func coversTheScreen(_ raw: PointingRawTarget?) -> Bool {
        guard let raw, raw.identifier == nil else { return false }
        guard raw.role == "AXGroup" || raw.role == "AXWindow" || raw.role == "AXScrollArea" || raw.role == "AXGenericElement" else { return false }
        return raw.axFrame.width > 600 || raw.axFrame.height > 600
    }

    @MainActor private static func copy(at point: CGPoint) -> PointingRawTarget? {
        let started = ProcessInfo.processInfo.systemUptime
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, messagingTimeout)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &found) == .success,
              let element = found else { return nil }
        return describe(element, started: started)
    }

    /// The deepest control in one of this app's non-fullscreen windows that contains `point`.
    @MainActor private static func controlInOurWindow(at point: CGPoint) -> PointingRawTarget? {
        let app = AXUIElementCreateApplication(getpid())
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let value else { return nil }
        let started = ProcessInfo.processInfo.systemUptime
        var fallback: PointingRawTarget?
        for window in elements(in: value) {
            AXUIElementSetMessagingTimeout(window, messagingTimeout)
            guard let frame = frame(of: window), frame.contains(point),
                  frame.width <= 600, frame.height <= 600 else { continue }
            guard let described = describe(deepestControl(window, at: point, depth: 0), started: started) else { continue }
            if described.role == "AXButton" || described.identifier != nil { return described }
            fallback = fallback ?? described
        }
        return fallback
    }

    @MainActor private static func deepestControl(_ element: AXUIElement, at point: CGPoint, depth: Int) -> AXUIElement {
        guard depth < 8 else { return element }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let value else { return element }
        var fallback = element
        for child in elements(in: value) {
            AXUIElementSetMessagingTimeout(child, messagingTimeout)
            guard let frame = frame(of: child), frame.contains(point) else { continue }
            let deeper = deepestControl(child, at: point, depth: depth + 1)
            let role = string(deeper, kAXRoleAttribute) ?? ""
            if role == "AXButton" || string(deeper, "AXIdentifier") != nil { return deeper }
            fallback = deeper
        }
        return fallback
    }

    private static func elements(in value: CFTypeRef) -> [AXUIElement] {
        value as? [AXUIElement] ?? []
    }

    @MainActor private static func describe(_ element: AXUIElement, started: TimeInterval) -> PointingRawTarget? {
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        let role = string(element, kAXRoleAttribute) ?? "AXUnknown"
        let subrole = string(element, kAXSubroleAttribute)
        let secure = subrole == "AXSecureTextField" || role == "AXSecureTextField"
        var label: String?
        if !secure, ProcessInfo.processInfo.systemUptime - started < budget {
            label = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute]
                .lazy.compactMap { string(element, $0) }.first { !$0.isEmpty }
        }
        guard let frame = frame(of: element), frame.width > 0, frame.height > 0 else { return nil }
        let identifier = secure ? nil : string(element, "AXIdentifier")
        return PointingRawTarget(role: role, subrole: subrole, label: label, identifier: identifier,
                                 axFrame: frame, isSecure: secure)
    }

    /// The focused text input's frame in Quartz global points, so the explanation card can stay clear
    /// of where the owner is typing. Reads only the role and the frame on the main actor, never a value,
    /// so a secure field's contents are not collected. Nil when Accessibility is not trusted or nothing editable has focus.
    @MainActor static func focusedInputFrame() -> CGRect? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, messagingTimeout)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        guard let role = string(element, kAXRoleAttribute),
              ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role),
              let frame = frame(of: element), frame.width > 0, frame.height > 0 else { return nil }
        return frame
    }

    /// True when the currently focused control is a password/secret input (by AX role/subrole or metadata label).
    /// Main actor only; never reads `kAXValueAttribute`.
    @MainActor static func isFocusedElementSecure() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, messagingTimeout)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        let role = string(element, kAXRoleAttribute)
        let subrole = string(element, kAXSubroleAttribute)
        if role == "AXSecureTextField" || subrole == "AXSecureTextField" { return true }
        let metadataAttributes = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute, "AXPlaceholderValue"]
        for attribute in metadataAttributes {
            if let text = string(element, attribute), !text.isEmpty,
               DriveStep.looksSecret(DriveTarget(label: text)) {
                return true
            }
        }
        return false
    }

    private nonisolated static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let text = value as? String else { return nil }
        return text
    }

    nonisolated static func frame(of element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?, sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, let sizeValue,
              CFGetTypeID(positionValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        let rect = CGRect(origin: origin, size: size)
        return [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite) ? rect : nil
    }
}
