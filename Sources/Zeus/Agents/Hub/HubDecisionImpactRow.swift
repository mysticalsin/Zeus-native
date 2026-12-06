import SwiftUI
import ZeusCore

/// The Needs you card on the hub.
/// The ask is above the actions. Impact, when there is any, stays above Allow once.
/// Monochrome hairline and the bundled face. No gradient. The allow control keeps its name.
struct HubDecisionImpactRow: View {
    var impact: HubApprovalImpact
    var detailsHidden: Bool
    var command: String
    var onAllowOnce: () -> Void
    var onDeny: () -> Void

    private var cardTitle: String { NeedsYouPermissionCard.needsYouTitle }

    private var shownCommand: String { HubApprovalCommandBox.trimmedCommand(command) }

    private var impactLines: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Before allow")
                .font(Glass.eyebrow)
                .foregroundStyle(Glass.tertiary)
            ForEach(impact.lines(detailsHidden: detailsHidden), id: \.title) { line in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(line.title)
                        .font(Glass.caption)
                        .foregroundStyle(Glass.secondary)
                    if !line.detail.isEmpty {
                        Text(line.detail)
                            .font(Glass.font(12, .medium))
                            .foregroundStyle(Glass.text)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(impact.accessibilitySummary(detailsHidden: detailsHidden))
        .accessibilityIdentifier("hub.decision.impact")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(cardTitle)
                .font(Glass.font(13, .semibold))
                .foregroundStyle(Glass.text)
                .accessibilityAddTraits(.isHeader)
            if detailsHidden {
                Text("Details hidden")
                    .font(Glass.caption)
                    .foregroundStyle(Glass.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if !shownCommand.isEmpty {
                Text(shownCommand)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Glass.text)
                    .lineLimit(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !impact.isEmpty, !detailsHidden {
                impactLines
            }
            HStack(spacing: 8) {
                Spacer(minLength: 8)
                HubDecisionButton(
                    title: HubApprovalImpact.denyTitle,
                    hint: "Stops this once.",
                    filled: false,
                    identifier: "hub.decision.deny",
                    action: onDeny
                )
                HubDecisionButton(
                    title: HubApprovalImpact.allowOnceTitle,
                    hint: "Lets this run once.",
                    filled: true,
                    identifier: "hub.decision.allow-once",
                    action: onAllowOnce
                )
            }
        }
        .padding(10)
        .background(Glass.fill, in: RoundedRectangle(cornerRadius: Glass.rowRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Glass.rowRadius, style: .continuous)
                .strokeBorder(Glass.hairline, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hub.decision.row")
    }
}

/// A verdict control that keeps its label and a 28 pt hit target.
private struct HubDecisionButton: View {
    var title: String
    var hint: String
    var filled: Bool
    var identifier: String
    var action: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Glass.font(12, .medium))
                .foregroundStyle(filled ? Glass.canvas : Glass.text)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minWidth: NeedsYouPermissionCard.actionMinWidth, minHeight: NeedsYouPermissionCard.actionHeight)
                .background(Capsule().fill(filled ? Glass.text : Glass.fillRaised))
                .overlay(Capsule().strokeBorder(Glass.hairline, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .fixedSize(horizontal: true, vertical: true)
        .focused($focused)
        .overlay {
            Capsule()
                .strokeBorder(Glass.text.opacity(focused ? 0.85 : 0), lineWidth: focused ? 1.5 : 0)
                .padding(2)
                .allowsHitTesting(false)
        }
        .accessibilityLabel(title)
        .accessibilityHint(hint)
        .accessibilityIdentifier(identifier)
    }
}
