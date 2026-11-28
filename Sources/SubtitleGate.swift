import Foundation

struct SubtitleGate {
    private var candidate = ""
    private var stableFrames = 0
    private var emptyFrames = 0
    private var lastSpoken = ""

    mutating func accept(_ text: String) -> String? {
        let normalized = text.lowercased().filter { $0.isLetter || $0.isNumber }

        guard !normalized.isEmpty else {
            candidate = ""
            stableFrames = 0
            emptyFrames += 1
            if emptyFrames >= 5 { lastSpoken = "" }
            return nil
        }

        emptyFrames = 0
        if candidate == normalized {
            stableFrames += 1
        } else {
            candidate = normalized
            stableFrames = 1
        }

        guard stableFrames >= 2, normalized != lastSpoken else { return nil }
        lastSpoken = normalized
        return text
    }
}
