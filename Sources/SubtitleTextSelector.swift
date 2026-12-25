import CoreGraphics
import Foundation

enum SubtitleTextSelector {
    struct Observation {
        let text: String
        let bounds: CGRect
        let inkFraction: Double?
        let confidence: Float
        let hasObjectiveHighlight: Bool

        init(text: String, bounds: CGRect, inkFraction: Double?, confidence: Float = 1,
             hasObjectiveHighlight: Bool = false) {
            self.text = text
            self.bounds = bounds
            self.inkFraction = inkFraction
            self.confidence = confidence
            self.hasObjectiveHighlight = hasObjectiveHighlight
        }
    }

    private static let platePattern = try! NSRegularExpression(
        pattern: #"^(?:[ABCEHKMOPTXYАВЕКМНОРСТУХ]{1,3}[-\s]*[0-9]{3,4}(?:[-\s]*[ABCEHKMOPTXYАВЕКМНОРСТУХ]{1,3}(?:[-\s]*[0-9]{2,3})?)?|[0-9]{3,4}[-\s]*[ABCEHKMOPTXYАВЕКМНОРСТУХ]{1,3})$"#,
        options: .caseInsensitive
    )

    // In chase footage the cropped plate can be just "99V". Vision also inserts
    // spaces and stray marks between the groups on a full plate ("CW6 $ 75D").
    private static let gamePlatePattern = try! NSRegularExpression(
        pattern: #"^(?:[0-9]{2,4}[A-Z]|(?:[A-Z]{1,3}[0-9]|[0-9][A-Z]{1,3})[0-9 .%$-]{0,8}[0-9]{1,3}[A-Z])$"#
    )

    private static let weaponPromptPattern: NSRegularExpression = {
        let button = #"[\[(]?(?:[LR]\h*[12IJІ]|•)[\])]?"#
        let russian = #"ПИСТОЛЕТ(?:-ПУЛЕМ[ЕЁ]Т)?|РЕВОЛЬВЕР|ДРОБОВИК|(?:ШТУРМОВАЯ\h+|СНАЙПЕРСКАЯ\h+)?ВИНТОВКА|КАРАБИН|ПУЛЕМ[ЕЁ]Т|ГРАНАТОМ[ЕЁ]Т|КОЛЕСО\h+ОРУЖИЯ"#
        let english = #"PISTOL|REVOLVER|SHOTGUN|(?:ASSAULT\h+|SNIPER\h+)?RIFLE|CARBINE|(?:SUB)?MACHINE\h+GUN|SMG|GRENADE\h+LAUNCHER|WEAPON\h+WHEEL"#
        let model = #"(?:\h+[\p{Lu}0-9]+(?:[.-][\p{Lu}0-9]+)*)*"#
        return try! NSRegularExpression(pattern: #"^\h*"# + button + #"\h+(?:"# + russian + "|" + english + ")" + model + #"\h*$"#)
    }()

    private static let inkCoverage = 0.055...0.72
    private static let buttonLabel = try! NSRegularExpression(
        pattern: #"^(?:[\p{Lu}\d-]+\h+)*[\[(]?[LR]\h*[12][\])]?$"#
    )

    // A menu can run right up to a wrapped dialogue row. Exclude only the
    // button and its adjacent uppercase label before choosing the text column.
    static func isButtonLabel(_ text: String) -> Bool {
        guard text.contains("1") || text.contains("2") else { return false }
        return buttonLabel.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func recognize(from observations: [Observation], frameSize: CGSize,
                          rowSeparator: String = " ", detectSpeakers: Bool = false,
                          speakerRule: SpeakerRule = SpeakerRule()) -> SubtitleRecognition? {
        let minHeight = max(8, min(12, frameSize.width * 0.006))
        // Several selection passes consult the same row, including custom regular expressions.
        var signedRows: [String: Bool] = [:]
        func isSigned(_ text: String) -> Bool {
            guard detectSpeakers else { return false }
            if let cached = signedRows[text] { return cached }
            let signed = CharacterDialogue.parse(text, speakerRule: speakerRule) != nil
            signedRows[text] = signed
            return signed
        }
        let buttons = detectSpeakers ? observations.filter { !$0.hasObjectiveHighlight && isButtonLabel($0.text) } : []
        let candidates = observations.filter { line in
            if !buttons.isEmpty, !line.hasObjectiveHighlight {
                if buttons.contains(where: { $0.bounds == line.bounds }) { return false }
                if line.text == line.text.uppercased(), !isSigned(line.text),
                   buttons.contains(where: { button in
                       let gap = max(button.bounds.minX - line.bounds.maxX, line.bounds.minX - button.bounds.maxX)
                       let height = line.bounds.height
                       guard gap >= -0.001, gap * frameSize.width <= height * frameSize.height * 1.6,
                             abs(button.bounds.midY - line.bounds.midY) < height * 0.4 else { return false }
                       return button.bounds.midX > line.bounds.midX
                           ? line.text.last?.isLetter == true : isWeaponPrompt(button.text + " " + line.text)
                   }) { return false }
            }
            let width = line.bounds.width * frameSize.width
            let height = line.bounds.height * frameSize.height
            return height >= minHeight && (width >= height || line.text.filter(\.isLetter).count <= 2)
                && line.text.contains(where: \.isLetter)
                && !isPlate(line.text, game: detectSpeakers)
                && (!detectSpeakers || line.hasObjectiveHighlight || !isWeaponPrompt(line.text))
                && hasSubtitleInk(line, width: width, height: height, isSigned: isSigned(line.text))
        }
        let anchors = candidates.filter { line in
            // A line filling most of the crop vertically should be near its center horizontally.
            let centerTolerance = line.bounds.height > 0.5 ? 0.10 : 0.28
            return abs(line.bounds.midX - 0.5) <= centerTolerance
                && (line.bounds.midY <= 0.58 || line.bounds.height >= 0.17
                    || isSigned(line.text))
        }
        guard let primary = anchors.min(by: { anchorScore($0) < anchorScore($1) }) else { return nil }

        // The box of a last word such as "ask." has no room for capitals or descenders, so it is much lower than the row above.
        func isShortEnding(_ line: Observation, _ row: Observation) -> Bool {
            let (upper, lower) = line.bounds.midY > row.bounds.midY ? (line, row) : (row, line)
            return detectSpeakers && lower.text.last?.isPunctuation == true && (1...7).contains(lower.text.filter(\.isLetter).count)
                && upper.bounds.midY - lower.bounds.midY <= upper.bounds.height * 1.8
                && abs(upper.bounds.midX - lower.bounds.midX) < 0.035
        }
        func adjacent(_ line: Observation, to row: Observation) -> Bool {
            let height = max(line.bounds.height, row.bounds.height)
            let distance = abs(line.bounds.midY - row.bounds.midY)
            let alignment = max(0.055, height * frameSize.height * 1.5 / frameSize.width)
            return distance >= height * 0.45 && distance <= height * 3
                && abs(line.bounds.midX - row.bounds.midX) <= alignment
                && min(line.bounds.height, row.bounds.height) >= height * (isShortEnding(line, row) ? 0.35 : 0.62)
        }

        let neighbors = candidates.filter { adjacent($0, to: primary) }
        let companion = neighbors.min {
            abs($0.bounds.midY - primary.bounds.midY) < abs($1.bounds.midY - primary.bounds.midY)
        }
        var selected = [primary, companion].compactMap { $0 }
        var hasNamedColumn = false
        if detectSpeakers, candidates.contains(where: { isSigned($0.text) }) {
            // Follow the subtitle column in both directions. A speaker and their wrapped text
            // can move several rows upward as another speaker or an objective appears.
            var column = [primary]
            for upward in [true, false] {
                var current = primary
                while let next = candidates.filter({
                    (upward ? $0.bounds.midY > current.bounds.midY : $0.bounds.midY < current.bounds.midY)
                        && adjacent($0, to: current)
                }).min(by: { abs($0.bounds.midY - current.bounds.midY) < abs($1.bounds.midY - current.bounds.midY) }) {
                    column.append(next)
                    current = next
                }
            }
            hasNamedColumn = column.contains(where: { isSigned($0.text) })
            if hasNamedColumn { selected = column }
        }
        var rows = selected.sorted { $0.bounds.midY > $1.bounds.midY }
            .map { fragments(of: $0, in: candidates, frameSize: frameSize) }
        // A short final word often has too little ink to anchor a subtitle on its own.
        if hasNamedColumn, let bottom = selected.min(by: { $0.bounds.midY < $1.bounds.midY }),
           !bottom.hasObjectiveHighlight {
            let tail = observations.filter { line in
                guard let ink = line.inkFraction, (0.004..<inkCoverage.lowerBound).contains(ink),
                      line.confidence >= 0.5, (3...7).contains(line.text.filter(\.isLetter).count),
                      line.text.last?.isPunctuation == true, !isPlate(line.text, game: detectSpeakers) else { return false }
                let distance = bottom.bounds.midY - line.bounds.midY
                return distance > 0 && distance <= bottom.bounds.height * 1.8
                    && abs(bottom.bounds.midX - line.bounds.midX) < 0.035 && adjacent(line, to: bottom)
            }.max { $0.bounds.midY < $1.bounds.midY }
            if let tail { rows.append([tail]) }
        }
        // A controller prompt can sit directly above the named subtitle column.
        if hasNamedColumn, let top = selected.filter({ isSigned($0.text) }).map(\.bounds.midY).max() {
            rows.removeAll { row in
                guard let first = row.first, first.bounds.midY > top,
                      !row.contains(where: \.hasObjectiveHighlight) else { return false }
                let label = row.map(\.text).joined(separator: " ")
                return label == label.uppercased() && label.range(
                    of: #"^(?:[LR][12J]|•)\s+\p{L}"#, options: .regularExpression) != nil
            }
        }
        // Vision sometimes detects the button and the weapon name as separate pieces of one row.
        if detectSpeakers {
            rows.removeAll { row in
                !row.contains(where: \.hasObjectiveHighlight) && isWeaponPrompt(row.map(\.text).joined(separator: " "))
            }
        }
        let texts = rows.map { $0.map(\.text).joined(separator: " ") }
        let text = texts.joined(separator: rowSeparator)
        guard let line = SubtitleLine(text: text) else { return nil }
        let readings = rows.flatMap { $0 }
        let confidence = readings.reduce(0.0 as Float) { $0 + $1.confidence } / Float(readings.count)
        let objective = rows.lastIndex { $0.contains(where: \.hasObjectiveHighlight) }.map { texts[$0] }
        let bounds = readings.reduce(CGRect.null) { $0.union($1.bounds) }
        return SubtitleRecognition(line: line, confidence: confidence, highlightedObjective: objective, bounds: bounds)
    }

    private static func hasSubtitleInk(_ line: Observation, width: CGFloat, height: CGFloat, isSigned: @autoclosure () -> Bool) -> Bool {
        guard let ink = line.inkFraction else { return true }
        if inkCoverage.contains(ink) { return true }
        // Bright or compressed backgrounds leave much less white ink in otherwise legible subtitles.
        return ink >= 0.004 && ink < inkCoverage.lowerBound
            && line.confidence >= 0.5 && width >= height * 3
            && line.text.filter(\.isLetter).count >= 8
            && abs(line.bounds.midX - 0.5) <= 0.15
            && (line.bounds.midY <= 0.58 || isSigned())
    }

    static func textAppearance(in rect: CGRect, bytes: UnsafePointer<UInt8>, width: Int,
                               height: Int, stride: Int) -> (inkFraction: Double, hasObjectiveHighlight: Bool) {
        let x0 = max(0, Int((rect.minX * Double(width)).rounded(.down)))
        let x1 = min(width, Int((rect.maxX * Double(width)).rounded(.up)))
        let y0 = max(0, Int(((1 - rect.maxY) * Double(height)).rounded(.down)))
        let y1 = min(height, Int(((1 - rect.minY) * Double(height)).rounded(.up)))
        guard x1 > x0, y1 > y0 else { return (0, false) }
        let step = (x1 - x0) * (y1 - y0) > 12_000 ? 2 : 1
        let centered = abs(rect.midX - 0.5) <= 0.18
        let mayHaveHighlight = centered && x1 - x0 >= (y1 - y0) * 3

        var white = 0
        var gray = 0
        var dark = 0
        var pink = 0
        var sampled = 0
        for y in Swift.stride(from: y0, to: y1, by: step) {
            for x in Swift.stride(from: x0, to: x1, by: step) {
                let pixel = bytes.advanced(by: y * stride + x * 4)
                let low = min(Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
                let high = max(Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
                let spread = high - low
                if low >= 190, spread <= 42 { white += 1 }
                if low >= 110, spread <= 28 { gray += 1 }
                if high <= 80 { dark += 1 }
                if mayHaveHighlight, isPink(pixel) { pink += 1 }
                sampled += 1
            }
        }
        let whiteFraction = Double(white) / Double(sampled)
        let grayFraction = Double(gray) / Double(sampled)
        let pinkFraction = Double(pink) / Double(sampled)
        let hasHighlight = (0.025...0.35).contains(pinkFraction) && grayFraction >= 0.04
            && hasLessPinkOutsideRow()
        // A compressed or translucent caption can have gray strokes in a mostly dark text box.
        let ink = whiteFraction < inkCoverage.lowerBound && centered && dark * 2 >= sampled
            ? grayFraction : whiteFraction
        return (ink, hasHighlight)

        func hasLessPinkOutsideRow() -> Bool {
            // The highlighted word should be isolated in the text row, even over a colored background.
            let margin = max(1, (y1 - y0) / 3)
            var surroundingPink = 0
            var surroundingSamples = 0
            for band in [max(0, y0 - margin)..<y0, y1..<min(height, y1 + margin)] {
                for y in Swift.stride(from: band.lowerBound, to: band.upperBound, by: step) {
                    for x in Swift.stride(from: x0, to: x1, by: step) {
                        if isPink(bytes.advanced(by: y * stride + x * 4)) { surroundingPink += 1 }
                        surroundingSamples += 1
                    }
                }
            }
            return surroundingSamples > 0 && Double(surroundingPink) / Double(surroundingSamples) < pinkFraction * 0.55
        }
    }

    private static func isPink(_ pixel: UnsafePointer<UInt8>) -> Bool {
        let blue = Int(pixel[0])
        let green = Int(pixel[1])
        let red = Int(pixel[2])
        return red >= 120 && red - green >= 30 && blue - green >= 5 && (5...100).contains(red - blue)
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

    static func isPlate(_ text: String, game: Bool) -> Bool {
        guard text.utf8.contains(where: { (48...57).contains($0) }) else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return platePattern.firstMatch(in: trimmed, range: range) != nil
            || (game && gamePlatePattern.firstMatch(in: trimmed, range: range) != nil)
    }

    private static func isWeaponPrompt(_ text: String) -> Bool {
        let prefix = text.drop(while: \.isWhitespace).first
        guard prefix == "L" || prefix == "R" || prefix == "[" || prefix == "(" || prefix == "•" else { return false }
        return weaponPromptPattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
