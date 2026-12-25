import Foundation
import ZeusCore

enum AffordanceRefusal: Equatable, Sendable {
    case menuItemDisabled(path: [String])
    case needsAutomationPermission(bundleID: String)
    case secureInput
    case invalid(String)
    case approvalRejected(AffordanceApprovalError)
    case menuItemChanged(path: [String])
}

struct SkippedTier: Equatable, Sendable {
    let tier: AffordanceTier
    let reason: String
}

struct AffordanceDispatchResult: Equatable, Sendable {
    enum Outcome: Equatable, Sendable {
        case done
        /// A tier said no, and no lower tier may act on it (for example a disabled menu item).
        case refused(AffordanceRefusal)
        /// The plan carries a step that needs the review card, and no approval was given. Nothing ran.
        case needsReview
        /// Only a HID step is left. The executor grounds it on a frame; the actuator never takes one.
        case needsFrame
        /// No tier could act.
        case unavailable
        /// A tier sent the effect and cannot say whether it happened (a timeout or an error after sending).
        case indeterminate(String)
    }

    let outcome: Outcome
    /// The tier that completed, refused or stopped the plan.
    let tier: AffordanceTier?
    /// Tiers that were tried or considered and passed, with why.
    let skipped: [SkippedTier]
}

/// What the Desktop Copilot executor calls once the plan is resolved (and reviewed, when the plan needs it).
/// The executor wiring lands after the input lane merges; until then only tests call it.
///
/// `approval` is the token the review card's Allow path issued for exactly this plan and target process
/// (minted by the review gate). There is no flag that stands in for it: a plan that needs review and has no valid
/// token runs nothing.
@MainActor
protocol AffordanceActuator: AnyObject {
    func dispatch(plan: AffordancePlan, approval: AffordanceApprovalToken?) async -> AffordanceDispatchResult
}

extension AffordanceActuator {
    func dispatch(plan: AffordancePlan) async -> AffordanceDispatchResult {
        await dispatch(plan: plan, approval: nil)
    }
}

// MARK: Backends

/// What a menu item says about itself right now, read from the live element.
struct MenuLiveState: Equatable, Sendable {
    var title: String
    var enabled: Bool
    /// A hidden alternate item that replaces the primary one while a modifier is held ("Delete Immediately").
    var isAlternate: Bool
    /// The key equivalent printed in the menu now, as a canonical chord.
    var shortcut: String?
}

/// Reads and presses menu items. `itemID` is nil inside a lazy submenu, where the backend finds the item by path.
/// Both calls are async because Accessibility calls block and must never run on the main actor.
@MainActor
protocol AffordanceMenuBackend: AnyObject {
    /// The item's title, enabled state, alternate flag and key equivalent, read now. `nil` when it cannot be read.
    func liveState(pid: Int32, itemID: String?, path: [String]) async -> MenuLiveState?
    func press(pid: Int32, itemID: String?, path: [String]) async -> Bool
}

/// Posts a key chord to the frontmost app (tier 7: a shortcut read from the menu).
@MainActor
protocol AffordanceKeyPoster: AnyObject {
    /// The process that has keyboard focus now.
    var frontmostPID: Int32? { get }
    func postChord(_ chord: String) throws
}

/// Posts a key chord or text to one process (tier 8).
@MainActor
protocol AffordancePidPoster: AnyObject {
    func postToPid(pid: Int32, chord: String?, text: String?) throws
}

@MainActor
protocol AffordanceAXBackend: AnyObject {
    func perform(elementID: String, action: String, value: String?) async -> Bool
}

@MainActor
protocol AffordanceURLOpener: AnyObject {
    func open(_ url: URL) async -> Bool
}

@MainActor
protocol AffordanceFileOperating: AnyObject {
    func perform(_ operation: AffordanceFileOperation) async throws -> AffordanceFileReceipt
}

@MainActor
protocol AffordanceShortcutRunning: AnyObject {
    func run(name: String) async -> ShortcutRunOutcome
}

/// Everything a tier can reach. A missing backend makes its tier unavailable, never an error.
@MainActor
struct AffordanceBackends {
    var menu: AffordanceMenuBackend?
    var keys: AffordanceKeyPoster?
    var pid: AffordancePidPoster?
    var ax: AffordanceAXBackend?
    var urls: AffordanceURLOpener?
    var files: AffordanceFileOperating?
    var shortcuts: AffordanceShortcutRunning?
    var appleEvents: (any AppleEventSending)?
    /// Whether a secure text field has focus or secure event input is on. Key and text tiers refuse then.
    var isSecureInputActive: () -> Bool = { false }

    init(
        menu: AffordanceMenuBackend? = nil, keys: AffordanceKeyPoster? = nil, pid: AffordancePidPoster? = nil,
        ax: AffordanceAXBackend? = nil, urls: AffordanceURLOpener? = nil, files: AffordanceFileOperating? = nil,
        shortcuts: AffordanceShortcutRunning? = nil, appleEvents: (any AppleEventSending)? = nil,
        isSecureInputActive: @escaping () -> Bool = { false }
    ) {
        self.menu = menu
        self.keys = keys
        self.pid = pid
        self.ax = ax
        self.urls = urls
        self.files = files
        self.shortcuts = shortcuts
        self.appleEvents = appleEvents
        self.isSecureInputActive = isSecureInputActive
    }
}

// MARK: Dispatch

/// Walks a plan from the best tier down and stops at the first tier that does it.
///
/// - A tier that cannot act (no backend, the call failed before anything was sent) is skipped and the next one
///   is tried.
/// - A tier that sent its effect and cannot say whether it happened (a Shortcut or Apple Event that timed out
///   or failed after sending) ends the plan as `indeterminate`: a lower tier would risk doing it twice.
/// - A refusal (a disabled menu item, secure input) ends the plan: a lower tier would do the same thing by
///   another route, such as the item's own shortcut, so it must not run.
/// - A plan that needs review runs nothing until it carries a valid approval token (its plan digest, its
///   target process, 120 seconds, once).
/// - Missing Automation permission is reported, never prompted for; a lower tier may still finish the job.
@MainActor
final class LadderAffordanceActuator: AffordanceActuator {
    private let backends: AffordanceBackends
    private let approvals: AffordanceApprovalAuthority

    init(backends: AffordanceBackends, approvals: AffordanceApprovalAuthority) {
        self.backends = backends
        self.approvals = approvals
    }

    private enum StepResult {
        case done
        case refused(AffordanceRefusal)
        case unavailable(String)
        case needsPermission(bundleID: String)
        /// The effect may have happened. No lower tier may try again.
        case indeterminate(String)
    }

    func dispatch(plan: AffordancePlan, approval: AffordanceApprovalToken?) async -> AffordanceDispatchResult {
        if plan.requiresReview {
            guard let approval else { return AffordanceDispatchResult(outcome: .needsReview, tier: nil, skipped: []) }
            do { try approvals.redeem(approval, for: plan) } catch let error as AffordanceApprovalError {
                return AffordanceDispatchResult(outcome: .refused(.approvalRejected(error)), tier: nil, skipped: [])
            } catch {
                return AffordanceDispatchResult(outcome: .refused(.approvalRejected(.badSignature)), tier: nil, skipped: [])
            }
        }
        var skipped: [SkippedTier] = []
        var permissionNeeded: String?

        for step in plan.steps {
            if step.needsFrame {
                // Everything above HID was tried or absent. HID needs a grounded point from a frame, so the
                // executor takes it from here: the actuator never captures one.
                return AffordanceDispatchResult(outcome: .needsFrame, tier: .hid, skipped: skipped)
            }
            switch await perform(step, target: plan.target) {
            case .indeterminate(let reason):
                return AffordanceDispatchResult(outcome: .indeterminate(reason), tier: step.tier, skipped: skipped)
            case .done:
                return AffordanceDispatchResult(outcome: .done, tier: step.tier, skipped: skipped)
            case .refused(let refusal):
                return AffordanceDispatchResult(outcome: .refused(refusal), tier: step.tier, skipped: skipped)
            case .needsPermission(let bundleID):
                permissionNeeded = bundleID
                skipped.append(SkippedTier(tier: step.tier, reason: "needs Automation permission"))
            case .unavailable(let reason):
                skipped.append(SkippedTier(tier: step.tier, reason: reason))
            }
        }
        if let permissionNeeded {
            return AffordanceDispatchResult(outcome: .refused(.needsAutomationPermission(bundleID: permissionNeeded)), tier: nil, skipped: skipped)
        }
        return AffordanceDispatchResult(outcome: .unavailable, tier: nil, skipped: skipped)
    }

    private static func sameTitle(_ live: String, _ indexed: String?) -> Bool {
        live.trimmingCharacters(in: .whitespacesAndNewlines) == (indexed ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func perform(_ step: AffordanceStep, target: AffordanceTarget) async -> StepResult {
        switch step.action {
        case .fileOperation(let operation):
            guard let files = backends.files else { return .unavailable("no file backend") }
            do {
                _ = try await files.perform(operation)
                return .done
            } catch {
                return .unavailable("file operation failed")
            }

        case .openURL(let string):
            guard let urls = backends.urls, let url = URL(string: string) else { return .unavailable("no URL backend") }
            return await urls.open(url) ? .done : .unavailable("the URL did not open")

        case .runShortcut(let name):
            guard let shortcuts = backends.shortcuts else { return .unavailable("no Shortcuts backend") }
            switch await shortcuts.run(name: name) {
            case .ran: return .done
            // Never started: safe to try the next tier.
            case .notFound, .invalidName: return .unavailable("Shortcut not found")
            // It ran and stopped part way or never answered: what it did is unknown, so nothing tries again.
            case .failed: return .indeterminate("the Shortcut failed after it started")
            case .timedOut: return .indeterminate("the Shortcut timed out and may still have run")
            }

        case .appleEvent(let request):
            guard let sender = backends.appleEvents else { return .unavailable("no Apple Event backend") }
            switch await sender.send(request) {
            case .sent: return .done
            case .needsAutomationPermission(let bundleID): return .needsPermission(bundleID: bundleID)
            case .targetNotRunning: return .unavailable("the app is not running")
            case .rejected(let reason): return .unavailable("rejected: \(reason)")
            // The event was sent. An error or a missing reply does not say the app did nothing.
            case .failed(let code): return .indeterminate("the Apple Event was sent and answered with error \(code)")
            }

        case .menuCommand(let path, let itemID, _, _):
            guard let menu = backends.menu, let pid = target.pid else { return .unavailable("no menu backend") }
            // Titles and enabled state were read at index time. The app may have changed them since, so read the
            // item again now. An item whose live state cannot be read is refused so no lower tier posts its
            // shortcut blind.
            guard let live = await menu.liveState(pid: pid, itemID: itemID, path: path) else {
                return .refused(.menuItemChanged(path: path))
            }
            // What the user approved is the item as it was indexed. If it now has another title, is a hidden
            // alternate (Option held), or would rate higher with the title and key equivalent it has now, it is
            // not that item any more: refuse, and let no lower tier press its key equivalent either.
            guard !live.isAlternate, Self.sameTitle(live.title, path.last) else { return .refused(.menuItemChanged(path: path)) }
            let liveRisk = AffordanceRiskPolicy.classifyMenuItem(
                title: live.title, path: Array(path.dropLast()) + [live.title], shortcut: live.shortcut
            )
            guard liveRisk.riskClass.severity <= step.risk.riskClass.severity else { return .refused(.menuItemChanged(path: path)) }
            guard live.enabled else { return .refused(.menuItemDisabled(path: path)) }
            return await menu.press(pid: pid, itemID: itemID, path: path) ? .done : .unavailable("the menu item did not press")

        case .axAction(let elementID, let action, let value):
            guard let ax = backends.ax else { return .unavailable("no Accessibility backend") }
            if backends.isSecureInputActive() { return .refused(.secureInput) }
            return await ax.perform(elementID: elementID, action: action, value: value) ? .done : .unavailable("the AX action failed")

        case .keyShortcut(let chord, _):
            guard let keys = backends.keys else { return .unavailable("no key backend") }
            if backends.isSecureInputActive() { return .refused(.secureInput) }
            // A key chord goes to whatever app has focus. Post it only when that is the app the plan is for.
            guard let pid = target.pid, keys.frontmostPID == pid else { return .unavailable("the target app is not the frontmost app") }
            do { try keys.postChord(chord); return .done } catch { return .unavailable("the chord could not be posted") }

        case .postToPid(let pid, let chord, let text):
            guard let poster = backends.pid else { return .unavailable("no pid backend") }
            if backends.isSecureInputActive() { return .refused(.secureInput) }
            guard let targetPID = target.pid, pid == targetPID else { return .refused(.invalid("target process mismatch")) }
            do { try poster.postToPid(pid: pid, chord: chord, text: text); return .done } catch { return .unavailable("the event could not be posted") }

        case .hid:
            return .unavailable("needs a frame")
        }
    }
}
