import Foundation
import Observation
import ZeusCore

@MainActor
@Observable
final class NotchModel {
    /// idle, working, needsYou, done, plus failed (red) and stalled (amber).
    typealias Status = AgentRunState

    enum Presentation: Equatable {
        case closed, peek, panel
    }

    struct Session: Identifiable, Equatable {
        let id: String
        var agent: String
        var project: String
        var task: String
        var status: Status
        var startedAt: Date
        /// The last hook event for this session; stall detection measures from here.
        var lastEventAt = Date()
        /// Why it failed or stalled, for the card.
        var reason: String?
        /// Zeus launched this run, or a hook reported it. Hooked unless a starter says otherwise.
        var origin: SupervisedOrigin = .hooked
    }

    /// The red card in the peek after an agent's turn ends in an error.
    struct Failure: Equatable {
        var sessionID: String
        var agent: String
        var project: String
        var reason: String
    }

    /// The slim line under the closed notch for a notification from another app.
    struct NotificationLine: Equatable, Identifiable {
        var id: Int64
        var app: String
        var title: String
        var detail: String
    }

    struct Approval: Identifiable {
        let id: String
        var agent: String
        var project: String
        var tool: String
        var command: String
        var risk: HookEvent.Risk
        /// When the card gives up, and what happens then; shown as a countdown on the card.
        var deadline: Date?
        var timeoutNote = ""
        /// Plan, question or diff shown inside the card (Claude Code).
        var detail: ApprovalDetail?
        /// The agent session, for "Allow this whole chat". Nil hides that button.
        var sessionID: String?
        /// Trusts the session, then approves (set only when the request is safe enough to offer it).
        var trustChat: (@MainActor () -> Void)?
        var resolve: @MainActor (HookDecision.Verdict) -> Void

        /// True for a Send/Trash/Buy/Change preview, shown as a multi-line block above the buttons.
        static func isChangePreview(_ command: String) -> Bool {
            guard let first = command.split(separator: "\n", maxSplits: 1).first else { return false }
            return ["Send", "Trash", "Buy", "Change"].contains(String(first))
        }

        /// Everything the card grows by beyond the plain one-line layout.
        /// Privacy-hidden plan and question cards stay compact: Deny, then Accept on its own row.
        @MainActor var extraHeight: CGFloat {
            acceptLayout().peekExtension
        }

        /// Where the filled Accept, Approve, or Approve Plan control sits, measured from the bottom of the bar.
        @MainActor func acceptCenterFromBarBottom(contentWidth: CGFloat) -> CGFloat {
            acceptLayout(contentWidth: contentWidth).acceptCenterFromBarBottom
        }

        @MainActor private func acceptLayout(contentWidth: CGFloat = ClaudeAcceptCardLayout.standardContentWidth) -> ClaudeAcceptCardLayout {
            let hidden = MeetingState.hideDetails
            let own = detail?.hasOwnActions == true
            if ApprovalHiddenDetailCard.showsAcceptWithDeny(detailsHidden: hidden, hasOwnActions: own) {
                return ClaudeAcceptCardLayout.action(
                    message: ApprovalHiddenDetailCard.body(inMeeting: MeetingState.active),
                    acceptTitle: ApprovalHiddenDetailCard.acceptTitle,
                    denyTitle: ApprovalHiddenDetailCard.denyTitle,
                    contentWidth: contentWidth)
            }
            if own, case .plan = detail?.kind {
                return ClaudeAcceptCardLayout.planReview(contentWidth: contentWidth)
            }
            if own {
                return ClaudeAcceptCardLayout.reservedDetail(height: detail?.height ?? 0)
            }
            let message = hidden
                ? (MeetingState.active ? "Details hidden (Meeting mode)" : "Details hidden (Settings > Privacy)")
                : command
            let detailAbove = hidden ? 0 : (detail?.height ?? 0)
            return ClaudeAcceptCardLayout.action(
                message: message, acceptTitle: "Approve", denyTitle: "Deny",
                contentWidth: contentWidth, detailAbove: detailAbove)
        }
    }

    /// Told after anything that decides which peek card is drawn changes; the window re-reads what it should take.
    @ObservationIgnored var onCardChange: () -> Void = {}

    var presentation: Presentation = .closed
    /// A hover dwell has started. The alert capsule unmounts for this, before the island's size changes.
    var hoverExpandArmed = false
    /// The shape's height follows this, set in its own faster transaction (Glance's height leads its
    /// width on open). Nil follows `presentation` (snapshots, tests).
    var heightPresentation: Presentation?
    var shownHeight: Presentation { heightPresentation ?? presentation }
    /// When the panel last opened (starts the glass bloom).
    var openedAt: Date?
    var sessions: [Session] = [] { didSet { onCardChange() } }
    var approval: Approval? { didSet { onCardChange() } }
    /// Covered window frames while Zeus works behind. Nil when nothing is streaming.
    var workBehind: WorkBehindPreview? { didSet { onCardChange() } }
    /// Before/after for a selection edit. Return accepts it.
    var selectionEdit: SelectionEdit? { didSet { onCardChange() } }
    /// "Done" card in the peek after an agent finishes.
    var completion: AgentCompletion? { didSet { onCardChange() } }
    /// Red card for a failed turn; shown in the peek until dismissed.
    var failure: Failure? { didSet { onCardChange() } }
    /// "Welcome back" recap after Tony was away; the lowest-priority peek card.
    var recap: WelcomeRecap? { didSet { onCardChange() } }
    /// The keyboard agent picker (shortcut, arrows, Return, Esc); nil when closed.
    var picker: AgentPicker?
    /// Incoming alerts from other apps: the glass capsule under the notch (see `AlertStack`).
    var alerts = AlertStack()
    /// The front alert, as the line the open action understands.
    var notificationLine: NotificationLine? {
        alerts.visible.first.map { NotificationLine(id: Int64($0.id) ?? 0, app: $0.appID, title: $0.title, detail: $0.body) }
    }
    /// The session the peek talks about when there is no approval.
    var peekSessionID: String? { didSet { onCardChange() } }
    /// Sessions ZEUS runs itself (the browser agent) get a Stop button on their card.
    @ObservationIgnored var stopHandlers: [String: @MainActor () -> Void] = [:]

    /// Drives the halo colour and the peek's status word.
    var status: Status {
        if approval != nil { return .needsYou }
        if failure != nil || sessions.contains(where: { $0.status == .failed }) { return .failed }
        if sessions.contains(where: { $0.status == .needsYou }) { return .needsYou }
        if sessions.contains(where: { $0.status == .stalled }) { return .stalled }
        if let session = peekSession { return session.status }
        return sessions.contains(where: { $0.status == .working }) ? .working : .idle
    }

    /// Marks working sessions silent for `threshold` seconds as stalled. Returns the ones that just stalled.
    @discardableResult
    func checkStalls(now: Date, threshold: TimeInterval) -> [Session] {
        var stalled: [Session] = []
        for index in sessions.indices {
            let session = sessions[index]
            let next = AgentStall.afterCheck(session.status, lastEvent: session.lastEventAt, now: now, threshold: threshold)
            guard next != session.status else { continue }
            sessions[index].status = next
            sessions[index].reason = AgentStall.reason(silentFor: now.timeIntervalSince(session.lastEventAt))
            stalled.append(sessions[index])
        }
        return stalled
    }

    /// The session the picker has highlighted.
    var pickedSession: Session? {
        guard let picker, sessions.indices.contains(picker.index) else { return nil }
        return sessions[picker.index]
    }

    var peekSession: Session? {
        guard let id = peekSessionID else { return sessions.first }
        return sessions.first { $0.id == id }
    }

    /// True when a stop-all has a run to halt. The approval card is not one of those runs.
    var canStopAll: Bool {
        let runs = sessions.map { SupervisedRun(id: $0.id, origin: $0.origin, status: $0.status) }
        return !NotchStopAll.plan(runs, handlers: []).halted.isEmpty
    }
}

extension NotchHoverNotify.Surface {
    init(_ presentation: NotchModel.Presentation) {
        switch presentation {
        case .closed: self = .closed
        case .peek: self = .peek
        case .panel: self = .panel
        }
    }
}
