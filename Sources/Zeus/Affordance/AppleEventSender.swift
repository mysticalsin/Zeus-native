import ApplicationServices
import Foundation
import ZeusCore

enum AutomationPermissionStatus: Equatable, Sendable {
    case granted
    case denied
    case notDetermined
    case targetNotRunning
}

/// Asks whether Zeus may automate an app. There is no "ask the user" parameter on purpose: a consent prompt in
/// the middle of a turn is not something any caller can request.
protocol AutomationPermissionChecking: Sendable {
    func status(forBundleID bundleID: String) -> AutomationPermissionStatus
}

struct SystemAutomationPermission: AutomationPermissionChecking {
    func status(forBundleID bundleID: String) -> AutomationPermissionStatus {
        guard let address = NSAppleEventDescriptor(bundleIdentifier: bundleID).aeDesc else { return .targetNotRunning }
        // `askUserIfNeeded` is false, always: with it false the call only reports, and never shows a prompt.
        let status = AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, false)
        return Self.status(forOSStatus: status)
    }

    static func status(forOSStatus status: OSStatus) -> AutomationPermissionStatus {
        switch status {
        case 0: .granted
        case OSStatus(errAEEventWouldRequireUserConsent): .notDetermined
        case OSStatus(procNotFound): .targetNotRunning
        // errAEEventNotPermitted and anything unexpected: never treated as granted.
        default: .denied
        }
    }
}

enum AppleEventTransportError: Error, Equatable {
    case failed(code: Int)
}

/// Delivers a validated request to the app. The system transport builds the typed event and sends it; tests
/// substitute one that writes to the synthetic desktop's sink.
protocol AppleEventTransport: Sendable {
    func send(_ request: AppleEventRequest, timeout: TimeInterval) async throws
}

struct SystemAppleEventTransport: AppleEventTransport {
    func send(_ request: AppleEventRequest, timeout: TimeInterval) async throws {
        try await Task.detached(priority: .userInitiated) {
            let event = try AppleEventTemplates.descriptor(for: request)
            do {
                // `neverInteract` keeps the target from showing UI for the event; the reply is awaited so an
                // error from the app is reported.
                _ = try event.sendEvent(options: [.neverInteract, .waitForReply], timeout: timeout)
            } catch let error as NSError {
                throw AppleEventTransportError.failed(code: error.code)
            }
        }.value
    }
}

enum AppleEventSendOutcome: Equatable, Sendable {
    case sent
    /// Reported, never prompted: the user grants it in System Settings, outside the turn.
    case needsAutomationPermission(bundleID: String)
    case targetNotRunning(bundleID: String)
    case rejected(String)
    case failed(code: Int)
}

protocol AppleEventSending: Sendable {
    func send(_ request: AppleEventRequest) async -> AppleEventSendOutcome
}

/// Sends one typed Apple Event after checking the template, then the Automation permission. It never asks for
/// permission and never launches the target.
struct AppleEventSender: AppleEventSending {
    let permission: any AutomationPermissionChecking
    let transport: any AppleEventTransport
    var timeout: TimeInterval = 5

    init(permission: any AutomationPermissionChecking = SystemAutomationPermission(), transport: any AppleEventTransport = SystemAppleEventTransport(), timeout: TimeInterval = 5) {
        self.permission = permission
        self.transport = transport
        self.timeout = timeout
    }

    func send(_ request: AppleEventRequest) async -> AppleEventSendOutcome {
        do { _ = try AppleEventTemplates.validate(request) } catch {
            return .rejected(String(describing: error))
        }
        switch permission.status(forBundleID: request.bundleID) {
        case .granted: break
        case .denied, .notDetermined: return .needsAutomationPermission(bundleID: request.bundleID)
        case .targetNotRunning: return .targetNotRunning(bundleID: request.bundleID)
        }
        do {
            try await transport.send(request, timeout: timeout)
            return .sent
        } catch let AppleEventTransportError.failed(code) {
            return .failed(code: code)
        } catch {
            return .failed(code: -1)
        }
    }
}
