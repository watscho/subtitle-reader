import Foundation

@main
struct SubtitleGateTests {
    static func main() {
        var gate = SubtitleGate()
        precondition(gate.accept("Нам пора") == nil)
        precondition(gate.accept("Нам пора уходить.") == nil)
        precondition(gate.accept("Нам пора уходить.") == "Нам пора уходить.")
        precondition(gate.accept("Нам пора уходить!") == nil)
        precondition(gate.accept("Нам пора уходить!") == nil)
        precondition(gate.accept("") == nil)
        precondition(gate.accept("Нам пора уходить.") == nil)
        precondition(gate.accept("Нам пора уходить.") == nil)
        for _ in 0..<5 { precondition(gate.accept("") == nil) }
        precondition(gate.accept("Нам пора уходить.") == nil)
        precondition(gate.accept("Нам пора уходить.") == "Нам пора уходить.")

        var spelling = SubtitleGate()
        precondition(spelling.accept("Черт!") == nil)
        precondition(spelling.accept("Черт!") == "Черт!")
        precondition(spelling.accept("Чёрт!") == nil)
        precondition(spelling.accept("Чёрт!") == nil)
        precondition(spelling.accept("Черт!") == nil)
        precondition(spelling.accept("Черт!") == nil)

        var interrupted = SubtitleGate()
        let twoLines = "Ключи в бардачке.\nВозьми их, пока я за рулём."
        precondition(interrupted.accept(twoLines) == nil)
        precondition(interrupted.accept(twoLines) == twoLines)
        for fragment in ["Возьми их, пока я за рулем.", "Ключи в бардачке.", twoLines] {
            precondition(interrupted.accept(fragment) == nil)
            precondition(interrupted.accept(fragment) == nil)
        }
        precondition(interrupted.accept("Куда едем?") == nil)
        precondition(interrupted.accept("Куда едем?") == "Куда едем?")
        precondition(interrupted.accept(twoLines) == nil)
        precondition(interrupted.accept(twoLines) == twoLines)

        var stalled = SubtitleGate()
        precondition(stalled.accept("Подожди.") == nil)
        precondition(stalled.accept("Подожди.", isFresh: false) == "Подожди.")
        precondition(stalled.accept("") == nil)
        for _ in 0..<6 { precondition(stalled.accept("", isFresh: false) == nil) }
        precondition(stalled.accept("Подожди.") == nil)
        precondition(stalled.accept("Подожди.") == nil)
        for _ in 0..<5 { precondition(stalled.accept("") == nil) }
        precondition(stalled.accept("Подожди.") == nil)
        precondition(stalled.accept("Подожди.") == "Подожди.")
        print("Subtitle stability, OCR duplicates, true repeats, and replay passed.")
    }
}
