import AVFoundation
import ZeusCore

/// Which of the cut-off recordings actually open, asked of the loader the editor uses.
enum RecordlyCutOffCheck {
    static func run(_ store: RecordlyCheckpointStore) async -> [RecordlyUnfinishedCapture.Found] {
        var found = RecordlyUnfinishedCapture.found(inRoot: store.mediaRoot)
        for index in found.indices {
            let project = found[index].project
            found[index].videoPlays = await plays(project.rawMediaPath, .video, store)
            if let mic = project.micMediaPath {
                found[index].microphonePlays = await plays(mic, .audio, store)
            }
        }
        return found
    }

    private static func plays(_ path: String, _ type: AVMediaType, _ store: RecordlyCheckpointStore) async -> Bool {
        guard let media = try? store.openValidatedMedia(rawPath: path) else { return false }
        defer { media.close() }
        guard let loader = RecordlyMediaResourceLoader(media: media, purpose: .export) else { return false }
        defer { loader.invalidate() }
        let asset = loader.makeAsset()
        guard let track = try? await asset.loadTracks(withMediaType: type).first,
              let range = try? await track.load(.timeRange) else { return false }
        return range.duration.seconds > 0
    }
}
