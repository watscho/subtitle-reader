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
        print("Subtitle stability, deduplication, and replay passed.")
    }
}
