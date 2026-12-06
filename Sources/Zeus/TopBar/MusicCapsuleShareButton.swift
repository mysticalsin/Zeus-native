import AppKit
import SwiftUI
import ZeusCore

/// The share control on the music capsule. A press opens the system share sheet
/// with the track line and, when there is one, its public link. Nothing is sent
/// until the owner picks a destination in that sheet.
struct MusicCapsuleShareButton: View {
    let playing: NowPlaying?
    var size: CGFloat = 12

    var body: some View {
        if let playing, let card = MusicCapsuleShare.card(facts(playing)) {
            GlyphButton(symbol: card.symbol, size: size, tint: Theme.cloudSecondary,
                        label: card.label, value: card.spoken, identifier: "music.share") {
                MusicCapsuleShareSheet.present(card)
            }
        }
    }

    private func facts(_ playing: NowPlaying) -> MusicCapsuleShare.Facts {
        MusicCapsuleShare.Facts(
            title: playing.title,
            artist: playing.artist,
            sourceName: playing.source.kindName,
            trackURI: playing.trackID
        )
    }
}

enum MusicCapsuleShareSheet {
    @MainActor static func present(_ card: MusicCapsuleShare.Card) {
        var items: [Any] = []
        for item in MusicCapsuleShare.items(card) {
            if item == card.link, let url = URL(string: item) {
                items.append(url)
            } else {
                items.append(item)
            }
        }
        guard !items.isEmpty else { return }
        FloatingShelfController.shared.shareItems(items)
    }
}
