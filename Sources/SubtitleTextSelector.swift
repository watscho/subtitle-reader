import CoreGraphics
import Foundation

enum SubtitleTextSelector {
    struct Observation {
        let text: String
        let bounds: CGRect
        let whiteFraction: Double?
    }

    private static let platePattern = try! NSRegularExpression(
        pattern: #"^(?:[ABCEHKMOPTXYАВЕКМНОРСТУХ]{1,3}[-\s]*[0-9]{3,4}(?:[-\s]*[ABCEHKMOPTXYАВЕКМНОРСТУХ]{1,3}(?:[-\s]*[0-9]{2,3})?)?|[0-9]{3,4}[-\s]*[ABCEHKMOPTXYАВЕКМНОРСТУХ]{1,3})$"#,
        options: .caseInsensitive
    )

    static func select(from observations: [Observation], frameSize: CGSize, language: AppLanguage = .russian,
                       rowSeparator: String = " ") -> String {
        let minHeight = max(8, min(12, frameSize.width * 0.006))
        let candidates = observations.filter { line in
            line.bounds.height * frameSize.height >= minHeight
                && line.text.contains(where: \.isLetter)
                && !isPlate(line.text)
                && (line.whiteFraction.map { (0.055...0.72).contains($0) } ?? true)
        }
        let languageMatches = candidates.filter {
            $0.text.range(of: language.scriptPattern, options: .regularExpression) != nil
        }
        let anchors = languageMatches.filter { line in
            abs(line.bounds.midX - 0.5) <= 0.28
                && (line.bounds.midY <= 0.58 || line.bounds.height >= 0.17)
        }
        guard let primary = anchors.min(by: { anchorScore($0) < anchorScore($1) }) else { return "" }

        let companion = languageMatches.filter { line in
            let height = max(line.bounds.height, primary.bounds.height)
            let distance = abs(line.bounds.midY - primary.bounds.midY)
            let alignment = max(0.055, height * frameSize.height * 1.5 / frameSize.width)
            return distance >= height * 0.45 && distance <= height * 2.0
                && abs(line.bounds.midX - primary.bounds.midX) <= alignment
                && min(line.bounds.height, primary.bounds.height) >= height * 0.62
        }.min(by: {
            abs($0.bounds.midY - primary.bounds.midY) < abs($1.bounds.midY - primary.bounds.midY)
        })

        let rows = [primary, companion].compactMap { $0 }.sorted { $0.bounds.midY > $1.bounds.midY }
        return rows.map { row in
            fragments(of: row, in: candidates, frameSize: frameSize)
                .map(\.text)
                .joined(separator: " ")
        }.joined(separator: rowSeparator)
    }

    private static func anchorScore(_ line: Observation) -> Double {
        abs(line.bounds.midX - 0.5) * 1.7 + line.bounds.midY * 0.3
    }

    private static func fragments(of row: Observation, in candidates: [Observation],
                                  frameSize: CGSize) -> [Observation] {
        let maxGap = row.bounds.height * frameSize.height * 1.25 / frameSize.width
        let neighbors = candidates.filter { line in
            let gap = max(row.bounds.minX - line.bounds.maxX, line.bounds.minX - row.bounds.maxX)
            return abs(row.bounds.midY - line.bounds.midY) <= row.bounds.height * 0.38
                && line.bounds.height >= row.bounds.height * 0.62
                && line.bounds.height <= row.bounds.height * 1.6
                && (line.bounds == row.bounds || (gap >= -maxGap * 0.1 && gap <= maxGap))
        }
        return neighbors.sorted { $0.bounds.minX < $1.bounds.minX }
    }

    private static func isPlate(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return platePattern.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) != nil
    }
}
