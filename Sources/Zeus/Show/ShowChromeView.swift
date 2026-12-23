import SwiftUI
import ZeusCore

/// The sheet with its caption and controls.
struct ShowChromeView: View {
    let director: ShowDirector
    let save: () -> Void

    private var french: Bool { director.language == "fr" }

    private func word(_ english: String, _ other: String) -> String { french ? other : english }

    private var failed: Bool {
        if case .failed = director.phase { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            BoardStageView(director: director)
                .aspectRatio(CGFloat(BoardMetrics.sheet.width / BoardMetrics.sheet.height), contentMode: .fit)
            bar
                .frame(height: ShowPanelLayout.chromeHeight)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(director.title)
    }

    private var bar: some View {
        VStack(spacing: 6) {
            Text(director.caption)
                .font(Font.custom(GlassFonts.family, size: 16).weight(.medium))
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.9)
                .frame(maxWidth: 620, maxHeight: .infinity)
                .accessibilityLabel(director.caption)
            HStack(spacing: 8) {
                Text(director.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityHidden(true)
                Spacer(minLength: 8)
                if director.phase == .paused { Text(word("Paused", "En pause")).font(.caption) }
                if failed {
                    Button(word("Try again", "Réessayer")) { Task { await director.retry() } }
                } else {
                    if director.phase == .paused {
                        button("play.fill", word("Resume", "Reprendre")) { director.resume() }
                    } else if director.phase == .playing || director.phase == .waiting {
                        button("pause.fill", word("Pause", "Pause")) { director.pause() }
                    }
                    if director.beatCount > 0 {
                        button("arrow.counterclockwise", word("Replay", "Revoir")) { director.replay() }
                        button("square.and.arrow.down", word("Save picture", "Enregistrer l'image"), action: save)
                    }
                }
                button("xmark", word("Close", "Fermer")) { director.close() }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func button(_ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
    }
}
