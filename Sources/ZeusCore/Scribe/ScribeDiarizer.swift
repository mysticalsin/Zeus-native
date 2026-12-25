import Accelerate
import Foundation

// On-device speaker labelling for live Scribe. A voiceprint is a small hand-built feature vector (spectral shape of
// the voiced frames plus median pitch), not a trained model: it separates clearly different voices (a low and a
// high one, a dark and a bright one) and is weaker on similar ones. Nothing here leaves the process, and no audio
// is kept: a voiceprint cannot be turned back into speech.

// MARK: - Voiceprint

/// What one chunk of speech sounds like: 20 mel-band shape values and an 11-value pitch block, weighted and
/// L2-normalised together. Compare two with `distance(to:)`.
public struct ScribeVoiceprint: Equatable, Sendable {
    public let vector: [Float]

    static let bandCount = 20
    static let pitchCount = 11
    /// How much each block counts toward the distance; they sum to 1.
    static let spectralWeight: Float = 0.5
    static let pitchWeight: Float = 0.5
    /// Less voiced audio than this is not enough to describe a voice.
    static let minimumVoicedSeconds = 0.8

    private static let fftSize = 512
    private static let spectralFrameCap = 400
    private static let pitchFrameCount = 8
    private static let pitchLowHz = 70.0
    private static let pitchHighHz = 400.0
    /// Spacing and width (octaves) of the pitch block's overlapping bumps.
    private static let pitchSpacing = 0.25
    private static let pitchWidth = 0.25
    /// A flat tilt (natural-log power, band 0 minus the last band) removed so that what is left is how a voice
    /// differs from a typical one, not the shape every voice shares.
    private static let typicalTilt: Float = 8

    init(vector: [Float]) {
        self.vector = vector
    }

    /// Builds a voiceprint from block values. Each block is scaled to unit length first, so the means of many
    /// voiceprints can be recombined. `pitch == nil` leaves the pitch block empty.
    init(spectral: [Float], pitch: [Float]?) {
        var combined = Self.unit(spectral).map { $0 * Self.spectralWeight.squareRoot() }
        if let pitch {
            combined += Self.unit(pitch).map { $0 * Self.pitchWeight.squareRoot() }
        } else {
            combined += [Float](repeating: 0, count: Self.pitchCount)
        }
        self.vector = Self.unit(combined)
    }

    var spectralBlock: [Float] { Array(vector.prefix(Self.bandCount)) }

    /// Nil when the chunk had no usable pitch.
    var pitchBlock: [Float]? {
        guard vector.count == Self.bandCount + Self.pitchCount else { return nil }
        let block = Array(vector[Self.bandCount...])
        return Self.norm(block) > 1e-6 ? block : nil
    }

    /// 0 for the same voice up to 1 and beyond for opposite ones. Spectral shape and pitch each contribute their
    /// cosine distance; when either side has no pitch, shape alone decides.
    public func distance(to other: ScribeVoiceprint) -> Float {
        let total = Self.bandCount + Self.pitchCount
        guard vector.count == total, other.vector.count == total,
              vector.allSatisfy(\.isFinite), other.vector.allSatisfy(\.isFinite)
        else { return 1 }
        let spectral = Self.cosine(vector, other.vector, 0..<Self.bandCount) ?? 0
        var similarity = spectral
        if let pitch = Self.cosine(vector, other.vector, Self.bandCount..<total) {
            similarity = Self.spectralWeight * spectral + Self.pitchWeight * pitch
        }
        guard similarity.isFinite else { return 1 }
        return max(0, 1 - similarity)
    }

    /// Nil when under ~0.8 s of voiced audio (digital silence, a quiet room, a very short chunk).
    public static func make(samples: [Float], sampleRate: Int = ScribePCM.sampleRate) -> ScribeVoiceprint? {
        guard sampleRate >= 8_000, sampleRate <= 20_000 else { return nil }
        let frameLength = sampleRate * 25 / 1000
        let hop = sampleRate * 10 / 1000
        guard samples.count >= frameLength + hop else { return nil }
        let cleanSamples: [Float]
        if samples.allSatisfy({ $0.isFinite && abs($0) <= 1e6 }) {
            cleanSamples = samples
        } else {
            cleanSamples = samples.map { ($0.isFinite && abs($0) <= 1e6) ? $0 : 0 }
        }
        let frameCount = (cleanSamples.count - frameLength) / hop + 1

        // Voiced frames: clearly above the floor and not far below the chunk's loudest frame.
        var frameLevels = [Float](repeating: 0, count: frameCount)
        cleanSamples.withUnsafeBufferPointer { pointer in
            guard let base = pointer.baseAddress else { return }
            for frame in 0..<frameCount {
                var level: Float = 0
                vDSP_rmsqv(base + frame * hop, 1, &level, vDSP_Length(frameLength))
                frameLevels[frame] = level.isFinite ? level : 0
            }
        }
        let peak = frameLevels.max() ?? 0
        guard peak.isFinite, peak >= 0.003 else { return nil }
        let gate = max(0.003, 0.15 * peak)
        let voiced = frameLevels.indices.filter { frameLevels[$0] >= gate }
        guard Double(voiced.count * hop) / Double(sampleRate) >= minimumVoicedSeconds else { return nil }

        guard let spectral = spectralShape(samples: cleanSamples, voiced: voiced, frameLength: frameLength, hop: hop, sampleRate: sampleRate),
              spectral.allSatisfy(\.isFinite)
        else { return nil }
        let rawPitch = pitchFeatures(samples: cleanSamples, voiced: voiced, frameLength: frameLength, hop: hop, sampleRate: sampleRate)
        let pitch = rawPitch.flatMap { $0.allSatisfy(\.isFinite) ? $0 : nil }
        let print = ScribeVoiceprint(spectral: spectral, pitch: pitch)
        guard print.vector.allSatisfy(\.isFinite), Self.norm(print.vector) > 1e-6 else { return nil }
        return print
    }

    // MARK: Spectral shape

    /// Mean natural-log mel energy of the voiced frames per band, centred across bands (so loudness drops out)
    /// with the typical tilt removed.
    private static func spectralShape(
        samples: [Float], voiced: [Int], frameLength: Int, hop: Int, sampleRate: Int
    ) -> [Float]? {
        let log2n = vDSP_Length(9)
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return nil }
        defer { vDSP_destroy_fftsetup(setup) }
        let half = fftSize / 2
        let bank = MelBank(
            bands: bandCount, sampleRate: sampleRate, fftSize: fftSize,
            lowHz: 120, highHz: min(7_000, Double(sampleRate) * 0.44)
        )
        let span = Double(max(1, frameLength - 1))
        var window = [Float](repeating: 0, count: frameLength)
        for index in 0..<frameLength {
            let phase: Double = 2 * Double.pi * Double(index) / span
            window[index] = Float(0.5 - 0.5 * cos(phase))
        }
        let step = max(1, voiced.count / spectralFrameCap)
        let chosen = voiced.enumerated().filter { $0.offset % step == 0 }.map(\.element)
        guard !chosen.isEmpty else { return nil }

        var windowed = [Float](repeating: 0, count: fftSize)
        var real = [Float](repeating: 0, count: half)
        var imag = [Float](repeating: 0, count: half)
        var power = [Float](repeating: 0, count: half)
        var sums = [Double](repeating: 0, count: bandCount)
        for frame in chosen {
            let start = frame * hop
            for index in 0..<frameLength { windowed[index] = samples[start + index] * window[index] }
            real.withUnsafeMutableBufferPointer { realBuffer in
                imag.withUnsafeMutableBufferPointer { imagBuffer in
                    var split = DSPSplitComplex(realp: realBuffer.baseAddress!, imagp: imagBuffer.baseAddress!)
                    windowed.withUnsafeBufferPointer { input in
                        input.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
                            vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
                    power.withUnsafeMutableBufferPointer { output in
                        vDSP_zvmags(&split, 1, output.baseAddress!, 1, vDSP_Length(half))
                    }
                }
            }
            // Bin 0 holds DC and Nyquist packed together; neither says anything about a voice.
            power[0] = 0
            for band in 0..<bandCount {
                var energy: Float = 0
                let first = bank.starts[band]
                for (offset, weight) in bank.weights[band].enumerated() { energy += weight * power[first + offset] }
                sums[band] += Double(log(max(energy, 1e-10)))
            }
        }

        let means = sums.map { Float($0 / Double(chosen.count)) }
        let average = means.reduce(0, +) / Float(bandCount)
        return means.indices.map { band -> Float in
            let tilt = typicalTilt * (0.5 - Float(band) / Float(bandCount - 1))
            return means[band] - average - tilt
        }
    }

    // MARK: Pitch

    /// Median pitch of a few voiced frames as a block of overlapping bumps over log2(Hz): two pitches an octave
    /// apart barely overlap, one a few percent apart almost fully do. Nil when too few frames are pitched.
    private static func pitchFeatures(samples: [Float], voiced: [Int], frameLength: Int, hop: Int, sampleRate: Int) -> [Float]? {
        let windowLength = sampleRate * 64 / 1000
        guard samples.count >= windowLength, !voiced.isEmpty else { return nil }
        let picks = min(pitchFrameCount, voiced.count)
        var found: [Float] = []
        for pick in 0..<picks {
            let frame = voiced[picks == 1 ? 0 : pick * (voiced.count - 1) / (picks - 1)]
            let center = frame * hop + frameLength / 2
            let begin = min(max(0, center - windowLength / 2), samples.count - windowLength)
            if let hz = estimatePitch(Array(samples[begin..<(begin + windowLength)]), sampleRate: sampleRate) {
                found.append(hz)
            }
        }
        guard found.count >= 2 else { return nil }
        found.sort()
        let median = Double(found[found.count / 2])
        let position = log2(median)
        let origin = log2(pitchLowHz)
        return (0..<pitchCount).map { index -> Float in
            let distance = position - (origin + Double(index) * pitchSpacing)
            return Float(exp(-distance * distance / (2 * pitchWidth * pitchWidth)))
        }
    }

    /// Normalised autocorrelation over the lags of 70...400 Hz. Takes the shortest lag that is nearly as strong
    /// as the strongest (so a voice is not read an octave low), refined by a parabola through its neighbours.
    private static func estimatePitch(_ window: [Float], sampleRate: Int) -> Float? {
        let count = window.count
        let minLag = sampleRate / Int(pitchHighHz)
        let maxLag = min(sampleRate / Int(pitchLowHz), count / 2)
        guard minLag >= 2, maxLag > minLag + 2 else { return nil }
        let mean = window.reduce(0, +) / Float(count)
        let x = window.map { $0 - mean }
        var energy = [Float](repeating: 0, count: count + 1)
        for index in 0..<count { energy[index + 1] = energy[index] + x[index] * x[index] }
        guard energy[count].isFinite, energy[count] > 1e-9 else { return nil }

        var correlation = [Float](repeating: 0, count: maxLag + 2)
        x.withUnsafeBufferPointer { pointer in
            guard let base = pointer.baseAddress else { return }
            for lag in (minLag - 1)...(maxLag + 1) {
                var dot: Float = 0
                vDSP_dotpr(base, 1, base + lag, 1, &dot, vDSP_Length(count - lag))
                let head = max(0, energy[count - lag])
                let tail = max(0, energy[count] - energy[lag])
                let value = dot / ((head * tail).squareRoot() + 1e-12)
                correlation[lag] = value.isFinite ? value : 0
            }
        }
        var best: Float = 0
        for lag in minLag...maxLag { best = max(best, correlation[lag]) }
        guard best.isFinite, best >= 0.35 else { return nil }
        for lag in minLag...maxLag
        where correlation[lag] >= 0.9 * best && correlation[lag] >= correlation[lag - 1] && correlation[lag] >= correlation[lag + 1] {
            let before = correlation[lag - 1]
            let here = correlation[lag]
            let after = correlation[lag + 1]
            let denominator = before - 2 * here + after
            let shift = denominator == 0 ? 0 : min(0.5, max(-0.5, 0.5 * (before - after) / denominator))
            let hz = Float(sampleRate) / (Float(lag) + shift)
            return hz.isFinite && hz > 0 ? hz : nil
        }
        return nil
    }

    // MARK: Vector math

    private static func norm(_ values: [Float]) -> Float {
        var sum = 0.0
        for value in values {
            guard value.isFinite else { return 0 }
            let scaled = Double(value)
            sum += scaled * scaled
        }
        let root = sum.squareRoot()
        return root.isFinite ? Float(min(root, Double(Float.greatestFiniteMagnitude))) : 0
    }

    private static func unit(_ values: [Float]) -> [Float] {
        var sum = 0.0
        for value in values {
            guard value.isFinite else { return [Float](repeating: 0, count: values.count) }
            let scaled = Double(value)
            sum += scaled * scaled
        }
        let length = sum.squareRoot()
        guard length.isFinite, length > 1e-9 else { return [Float](repeating: 0, count: values.count) }
        return values.map { Float(Double($0) / length) }
    }

    /// Nil when either block is empty (zero length), which is how a missing pitch shows.
    private static func cosine(_ a: [Float], _ b: [Float], _ range: Range<Int>) -> Float? {
        var dot = 0.0
        var lengthA = 0.0
        var lengthB = 0.0
        for index in range {
            let av = Double(a[index])
            let bv = Double(b[index])
            guard av.isFinite, bv.isFinite else { return nil }
            dot += av * bv
            lengthA += av * av
            lengthB += bv * bv
        }
        let denom = lengthA.squareRoot() * lengthB.squareRoot()
        guard lengthA > 1e-12, lengthB > 1e-12, denom.isFinite, denom > 0 else { return nil }
        let value = dot / denom
        guard value.isFinite else { return nil }
        return Float(min(1.0, max(-1.0, value)))
    }
}

/// Triangular mel filters over the positive FFT bins (bin 0 and the Nyquist bin excluded).
private struct MelBank {
    let starts: [Int]
    let weights: [[Float]]

    init(bands: Int, sampleRate: Int, fftSize: Int, lowHz: Double, highHz: Double) {
        func toMel(_ hz: Double) -> Double { 2595 * log10(1 + hz / 700) }
        func toHz(_ mel: Double) -> Double { 700 * (pow(10, mel / 2595) - 1) }
        let lowMel = toMel(lowHz)
        let highMel = toMel(highHz)
        let edges = (0...(bands + 1)).map { toHz(lowMel + (highMel - lowMel) * Double($0) / Double(bands + 1)) }
        let binHz = Double(sampleRate) / Double(fftSize)
        let maxBin = fftSize / 2 - 1
        var starts: [Int] = []
        var weights: [[Float]] = []
        for band in 0..<bands {
            let left = edges[band]
            let center = edges[band + 1]
            let right = edges[band + 2]
            let first = max(1, Int((left / binHz).rounded(.up)))
            let last = min(maxBin, Int((right / binHz).rounded(.down)))
            var row: [Float] = []
            if first <= last {
                for bin in first...last {
                    let hz = Double(bin) * binHz
                    let value = hz <= center ? (hz - left) / (center - left) : (right - hz) / (right - center)
                    row.append(Float(max(0, value)))
                }
            }
            if row.allSatisfy({ $0 == 0 }) {
                // A filter narrower than one bin takes the nearest bin whole.
                starts.append(min(maxBin, max(1, Int((center / binHz).rounded()))))
                weights.append([1])
            } else {
                starts.append(first)
                weights.append(row)
            }
        }
        self.starts = starts
        self.weights = weights
    }
}

// MARK: - Diarizer

/// Online speaker clustering for one meeting. Each chunk's embedding joins the nearest cluster of its own source
/// when it is within that kind's threshold, otherwise it starts a new one; a cluster's centroid is the running
/// mean of its members. The first microphone cluster is the person at the keyboard (`.you`). Every other cluster,
/// a second voice on the microphone or any voice in the system audio, is `.participant("Speaker N")`, numbered in
/// order of first appearance across both sources. A microphone voice and a system voice are never merged: they
/// come through different channels, and the microphone is only ever admitted for the user and the room.
///
/// The embedding is the hand-built voiceprint by default (`assign(source:samples:)`) or any
/// `ScribeVoiceEmbedding` a caller computed, such as a trained WeSpeaker vector (`assign(source:embedding:)`).
/// Clusters of different kinds never compare. Voices the owner chose to remember are `seed`ed by name before
/// the meeting; a seed counts as a speaker only once a chunk matches it.
public struct ScribeDiarizer: Sendable {
    /// Voiceprint distance up to which a chunk is the same voice (0 identical, about 0.5 for a low and a high
    /// voice). See the tests for the synthetic cases it separates; real voices are unverified.
    public static let defaultThreshold: Float = 0.22

    /// Hand-built voiceprint threshold (the historical `threshold`).
    public let threshold: Float
    /// Trained-embedding threshold; see `ScribeVoiceEmbedding.defaultThreshold(for:)`.
    public let wespeakerThreshold: Float
    public let maxSpeakers: Int
    /// Clusters so far, across both sources. Seeds that nobody matched yet are not counted.
    public private(set) var speakerCount = 0

    private struct Cluster: Sendable {
        /// Nil for a seeded saved voice, which may be heard on either source.
        let source: ScribeAudioSource?
        let speaker: ScribeSpeaker
        let kind: ScribeEmbeddingKind
        let isSeed: Bool
        var isActive: Bool
        var count = 1
        // Hand-built centroid (blocks averaged separately).
        var spectral: [Float] = []
        var pitch: [Float] = []
        var pitchCount = 0
        // Trained centroid.
        var mean: [Float] = []

        init(source: ScribeAudioSource?, speaker: ScribeSpeaker, embedding: ScribeVoiceEmbedding, isSeed: Bool = false) {
            self.source = source
            self.speaker = speaker
            self.kind = embedding.kind
            self.isSeed = isSeed
            self.isActive = !isSeed
            switch embedding.kind {
            case .handBuilt:
                let print = ScribeVoiceprint(vector: embedding.vector)
                spectral = print.spectralBlock
                if let block = print.pitchBlock {
                    pitch = block
                    pitchCount = 1
                } else {
                    pitch = [Float](repeating: 0, count: ScribeVoiceprint.pitchCount)
                }
            case .wespeaker:
                mean = embedding.vector
            }
        }

        func serves(_ source: ScribeAudioSource) -> Bool { self.source == nil || self.source == source }

        var centroid: ScribeVoiceEmbedding {
            switch kind {
            case .handBuilt:
                ScribeVoiceEmbedding(kind: .handBuilt, vector: ScribeVoiceprint(spectral: spectral, pitch: pitchCount > 0 ? pitch : nil).vector)
            case .wespeaker:
                ScribeVoiceEmbedding(kind: .wespeaker, vector: mean)
            }
        }

        /// Running mean; the pitch block only averages the members that had a pitch. A seed's own embedding
        /// counts as one member, so a saved voice drifts slowly.
        mutating func absorb(_ embedding: ScribeVoiceEmbedding) {
            switch kind {
            case .handBuilt:
                let print = ScribeVoiceprint(vector: embedding.vector)
                let spectralBlock = print.spectralBlock
                guard spectralBlock.count == spectral.count else { return }
                count += 1
                for index in spectral.indices {
                    let current = Double(spectral[index])
                    let incoming = Double(spectralBlock[index])
                    spectral[index] = Float(current + (incoming - current) / Double(count))
                }
                if let block = print.pitchBlock, block.count == pitch.count {
                    pitchCount += 1
                    for index in pitch.indices {
                        let current = Double(pitch[index])
                        let incoming = Double(block[index])
                        pitch[index] = Float(current + (incoming - current) / Double(pitchCount))
                    }
                }
            case .wespeaker:
                guard embedding.vector.count == mean.count else { return }
                count += 1
                for index in mean.indices {
                    let current = Double(mean[index])
                    let incoming = Double(embedding.vector[index])
                    mean[index] = Float(current + (incoming - current) / Double(count))
                }
            }
        }
    }

    private var clusters: [Cluster] = []
    private var nextParticipant = 1
    private var lastMicrophone: ScribeSpeaker = .you
    private var lastSystem: ScribeSpeaker = .participant("Speaker 1")

    public init(
        threshold: Float = ScribeDiarizer.defaultThreshold,
        maxSpeakers: Int = 8,
        wespeakerThreshold: Float = ScribeVoiceEmbedding.defaultThreshold(for: .wespeaker)
    ) {
        self.threshold = (threshold.isFinite && threshold > 0) ? threshold : ScribeDiarizer.defaultThreshold
        self.wespeakerThreshold = (wespeakerThreshold.isFinite && wespeakerThreshold > 0)
            ? wespeakerThreshold
            : ScribeVoiceEmbedding.defaultThreshold(for: .wespeaker)
        self.maxSpeakers = max(1, maxSpeakers)
    }

    private func limit(for kind: ScribeEmbeddingKind) -> Float {
        kind == .handBuilt ? threshold : wespeakerThreshold
    }

    private static func isUsable(_ embedding: ScribeVoiceEmbedding) -> Bool {
        guard !embedding.vector.isEmpty, embedding.vector.allSatisfy(\.isFinite) else { return false }
        switch embedding.kind {
        case .handBuilt:
            return true
        case .wespeaker:
            return embedding.vector.count == ScribeVoiceEmbedding.wespeakerDimension
                && embedding.vector.contains(where: { $0 != 0 })
        }
    }

    /// Adds a remembered voice. A chunk within threshold of it takes `name`; until then it is not a speaker.
    /// Seeds of another kind than the audio's embeddings simply never match.
    public mutating func seed(name: String, embedding: ScribeVoiceEmbedding) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, Self.isUsable(embedding) else { return }
        clusters.append(Cluster(source: nil, speaker: .participant(trimmed), embedding: embedding, isSeed: true))
    }

    /// Who spoke this chunk, by its hand-built voiceprint. See `assign(source:embedding:)`.
    public mutating func assign(source: ScribeAudioSource, samples: [Float]) -> ScribeSpeaker {
        assign(source: source, embedding: .handBuilt(samples: samples))
    }

    /// Who spoke this chunk. A chunk with no usable embedding (silent, too short, or too little voiced audio)
    /// continues that source's previous speaker: `.you` on the microphone, "Speaker 1" on system audio until
    /// someone has been heard. Once `maxSpeakers` clusters exist a chunk joins the nearest cluster of its source
    /// whatever the distance; a source's first cluster is always allowed so the microphone can still be `.you`.
    public mutating func assign(source: ScribeAudioSource, embedding: ScribeVoiceEmbedding?) -> ScribeSpeaker {
        guard let embedding, Self.isUsable(embedding) else { return previous(for: source) }

        var nearest: (index: Int, distance: Float)?
        var nearestActive: (index: Int, distance: Float)?
        for (index, cluster) in clusters.enumerated() where cluster.serves(source) && cluster.kind == embedding.kind {
            let distance = cluster.centroid.distance(to: embedding)
            if nearest == nil || distance < nearest!.distance { nearest = (index, distance) }
            if cluster.isActive, nearestActive == nil || distance < nearestActive!.distance { nearestActive = (index, distance) }
        }
        let within = nearest.flatMap { $0.distance <= limit(for: embedding.kind) ? $0 : nil }
        if let chosen = within ?? (speakerCount >= maxSpeakers ? nearestActive : nil) {
            clusters[chosen.index].absorb(embedding)
            if !clusters[chosen.index].isActive {
                clusters[chosen.index].isActive = true
                speakerCount = clusters.filter(\.isActive).count
            }
            return remember(clusters[chosen.index].speaker, for: source)
        }

        let speaker: ScribeSpeaker
        if source == .microphone, !clusters.contains(where: { $0.source == .microphone && $0.isActive }) {
            speaker = .you
        } else {
            speaker = .participant("Speaker \(nextParticipant)")
            nextParticipant += 1
        }
        clusters.append(Cluster(source: source, speaker: speaker, embedding: embedding))
        speakerCount = clusters.filter(\.isActive).count
        return remember(speaker, for: source)
    }

    /// Who this audio sounds like, without learning from it: the nearest existing cluster of the source when it
    /// is within threshold, otherwise nil (no usable embedding, no clusters yet, or a voice not heard before).
    /// Never creates a cluster, moves a centroid or changes the remembered speaker, so a rolling preview of a
    /// turn can be classified again and again without skewing the finals. A matching seed answers with its name.
    public func classify(source: ScribeAudioSource, samples: [Float]) -> ScribeSpeaker? {
        classify(source: source, embedding: .handBuilt(samples: samples))
    }

    public func classify(source: ScribeAudioSource, embedding: ScribeVoiceEmbedding?) -> ScribeSpeaker? {
        guard let embedding, Self.isUsable(embedding) else { return nil }
        var nearest: (speaker: ScribeSpeaker, distance: Float)?
        for cluster in clusters where cluster.serves(source) && cluster.kind == embedding.kind {
            let distance = cluster.centroid.distance(to: embedding)
            if nearest == nil || distance < nearest!.distance { nearest = (cluster.speaker, distance) }
        }
        guard let nearest, nearest.distance <= limit(for: embedding.kind) else { return nil }
        return nearest.speaker
    }

    /// Forget everyone (a new meeting). Seeds go too: seed again for the next meeting.
    public mutating func reset() {
        clusters.removeAll()
        speakerCount = 0
        nextParticipant = 1
        lastMicrophone = .you
        lastSystem = .participant("Speaker 1")
    }

    private func previous(for source: ScribeAudioSource) -> ScribeSpeaker {
        source == .microphone ? lastMicrophone : lastSystem
    }

    private mutating func remember(_ speaker: ScribeSpeaker, for source: ScribeAudioSource) -> ScribeSpeaker {
        if source == .microphone { lastMicrophone = speaker } else { lastSystem = speaker }
        return speaker
    }
}
