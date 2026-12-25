import Foundation

/// Pure timing helpers for lessons: how long a muted line counts as spoken, and when, within a
/// beat's narration, each label should appear so it shows as the voice says the part.
public enum VisualizeLessonTiming {
    public static let wordsPerSecond: Double = 2.6
    public static let minimumMutedSeconds: TimeInterval = 2.5

    private static let fillerWords: Set<String> = ["the", "a", "an", "of", "and", "or", "to", "in", "on", "at", "is", "it"]

    public static func wordCount(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    /// With the Mac's output muted a line stays up for the time it would take to say it,
    /// with a floor so a very short line is still readable.
    public static func mutedSpeechDuration(forText text: String) -> TimeInterval {
        max(minimumMutedSeconds, Double(wordCount(in: text)) / wordsPerSecond)
    }

    /// One offset in seconds per label, in label order. Finds the first place the narration names
    /// the part, trying in order: the whole label, the part id words (`high_pressure_compressor`),
    /// then the label's last word, then the id's last word (plural-insensitive). The word position
    /// becomes seconds as position / total words x duration when the real audio duration is known,
    /// else 2.6 words per second. A label that is never mentioned is revealed at the start (0).
    public static func labelRevealOffsets(
        narration: String,
        labels: [VisualizeCalloutSpec],
        speechDuration: TimeInterval?
    ) -> [TimeInterval] {
        let narrationWords = normalizedWords(in: narration)
        guard !narrationWords.isEmpty else { return labels.map { _ in 0 } }

        return labels.map { label in
            guard let mentionIndex = firstMentionWordIndex(of: label, in: narrationWords) else { return 0 }
            if let speechDuration, speechDuration.isFinite, speechDuration > 0 {
                return Double(mentionIndex) / Double(narrationWords.count) * speechDuration
            }
            return Double(mentionIndex) / wordsPerSecond
        }
    }

    private static func firstMentionWordIndex(of label: VisualizeCalloutSpec, in narrationWords: [String]) -> Int? {
        // The target ("part" or "part.anchor") is split into words like an id, so an anchor name can match too.
        let labelWords = normalizedWords(in: label.label)
        let idWords = normalizedWords(in: label.target)
        let significantLabelWords = labelWords.filter { !fillerWords.contains($0) }
        let significantIDWords = idWords.filter { !fillerWords.contains($0) }

        if !significantLabelWords.isEmpty, let index = indexOfPhrase(labelWords, in: narrationWords) { return index }
        if !significantIDWords.isEmpty, let index = indexOfPhrase(idWords, in: narrationWords) { return index }
        for lastWord in [significantLabelWords.last, significantIDWords.last] {
            if let lastWord, let index = narrationWords.firstIndex(of: lastWord) { return index }
        }
        return nil
    }

    private static func indexOfPhrase(_ phraseWords: [String], in narrationWords: [String]) -> Int? {
        guard !phraseWords.isEmpty, phraseWords.count <= narrationWords.count else { return nil }
        for startIndex in 0...(narrationWords.count - phraseWords.count)
        where Array(narrationWords[startIndex..<(startIndex + phraseWords.count)]) == phraseWords {
            return startIndex
        }
        return nil
    }

    /// Lowercase words split on anything that is not a letter or digit (apostrophes dropped; an id's
    /// underscores and camelCase humps split), with plural suffixes normalized so "blades"/"brushes"/"batteries"
    /// match their singular forms.
    static func normalizedWords(in text: String) -> [String] {
        var words: [String] = []
        var currentWord = ""
        var previousWasLowercase = false
        for character in text {
            if character.isLetter || character.isNumber {
                if character.isUppercase, previousWasLowercase, !currentWord.isEmpty {
                    words.append(currentWord)
                    currentWord = ""
                }
                currentWord.append(Character(character.lowercased()))
                previousWasLowercase = character.isLowercase
            } else if character == "'" || character == "\u{2019}" {
                continue
            } else {
                previousWasLowercase = false
                if !currentWord.isEmpty {
                    words.append(currentWord)
                    currentWord = ""
                }
            }
        }
        if !currentWord.isEmpty { words.append(currentWord) }
        return words.map { word in
            if word.count > 4, word.hasSuffix("ies") {
                return String(word.dropLast(3)) + "y"
            }
            if word.count > 4,
               word.hasSuffix("shes") || word.hasSuffix("ches") || word.hasSuffix("xes") || word.hasSuffix("zes") {
                return String(word.dropLast(2))
            }
            return word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
        }
    }
}
