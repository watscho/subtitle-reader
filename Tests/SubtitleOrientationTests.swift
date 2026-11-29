@main
struct SubtitleOrientationTests {
    static func main() {
        let upright = SubtitleRecognition(line: SubtitleLine(text: "Я вижу дорогу.")!, confidence: 0.9)
        let reflectedNoise = SubtitleRecognition(line: SubtitleLine(text: "orop")!, confidence: 0.5)
        var orientation = SubtitleOrientation()

        precondition(!orientation.mirrored)
        precondition(orientation.shouldCheckOpposite(primary: reflectedNoise))
        precondition(orientation.select(primary: reflectedNoise, opposite: upright)?.line == upright.line)
        precondition(orientation.mirrored)
        precondition(!orientation.shouldCheckOpposite(primary: upright))
        precondition(orientation.select(primary: upright, opposite: nil)?.line == upright.line)

        precondition(orientation.shouldCheckOpposite(primary: nil))
        precondition(orientation.select(primary: nil, opposite: nil) == nil)
        precondition(!orientation.shouldCheckOpposite(primary: nil))
        precondition(orientation.select(primary: nil, opposite: nil) == nil)
        precondition(orientation.shouldCheckOpposite(primary: nil))
        precondition(orientation.select(primary: nil, opposite: upright) == nil)
        precondition(orientation.mirrored)
        precondition(orientation.shouldCheckOpposite(primary: nil))
        precondition(orientation.select(primary: nil, opposite: upright)?.line == upright.line)
        precondition(!orientation.mirrored)

        precondition(orientation.shouldCheckOpposite(primary: reflectedNoise))
        precondition(orientation.select(primary: reflectedNoise, opposite: reflectedNoise)?.line == reflectedNoise.line)
        precondition(!orientation.mirrored)

        let weakRussian = SubtitleRecognition(line: SubtitleLine(text: "Йоу.")!, confidence: 0.3)
        let englishNoise = SubtitleRecognition(line: SubtitleLine(text: "•YOÑ")!, confidence: 0.5)
        precondition(orientation.shouldCheckOpposite(primary: weakRussian))
        precondition(orientation.select(primary: weakRussian, opposite: englishNoise)?.line == weakRussian.line)
        let confidentNoise = SubtitleRecognition(line: SubtitleLine(text: "...OTE ...ON .A")!, confidence: 1)
        precondition(orientation.shouldCheckOpposite(primary: weakRussian))
        precondition(orientation.select(primary: weakRussian, opposite: confidentNoise)?.line == weakRussian.line)
        precondition(!orientation.mirrored)
        print("Subtitle orientation detects reflected text, recovers from a source flip, and keeps the current direction on ties.")
    }
}
