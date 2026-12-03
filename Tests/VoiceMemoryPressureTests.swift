import Foundation

@main @MainActor
struct VoiceMemoryPressureTests {
    static func main() async throws {
        var events: [VoiceMemoryPressure] = []
        var cancellations = 0
        var current: VoiceMemoryPressure? = .normal
        let watch = VoicePressureObserver(listen: false, grace: .milliseconds(15), current: { current },
                                          changed: { events.append($0) }, criticalAfterCleanup: { cancellations += 1 })
        watch.observe(.critical)
        try await Task.sleep(for: .milliseconds(60))
        precondition(events == [.critical, .normal] && cancellations == 0)
        current = .critical
        watch.observe(.critical)
        watch.observe(.critical)
        try await Task.sleep(for: .milliseconds(60))
        precondition(cancellations == 1)
        watch.observe(.warning)
        current = .normal
        watch.observe(.normal)
        precondition(events.suffix(2) == [.warning, .normal])
        print("PASS critical pressure recheck, recovery and duplicate notification handling")
    }
}
