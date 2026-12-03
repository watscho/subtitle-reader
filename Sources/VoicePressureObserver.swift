import Darwin
import Foundation

/// Listen on the main queue, where speech requests and cancellation are serialized.
@MainActor
final class VoicePressureObserver {
    private var source: DispatchSourceMemoryPressure?
    private var confirmation: Task<Void, Never>?
    private var last: VoiceMemoryPressure = .normal
    private let grace: Duration
    private let current: () -> VoiceMemoryPressure?
    private let changed: (VoiceMemoryPressure) -> Void
    private let criticalAfterCleanup: () -> Void

    init(listen: Bool = true, grace: Duration = .milliseconds(350),
         current: @escaping () -> VoiceMemoryPressure? = VoicePressureObserver.systemLevel,
         changed: @escaping (VoiceMemoryPressure) -> Void, criticalAfterCleanup: @escaping () -> Void) {
        self.grace = grace
        self.current = current
        self.changed = changed
        self.criticalAfterCleanup = criticalAfterCleanup
        guard listen else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        self.source = source
        source.setEventHandler { [weak self] in
            guard let self, let flags = self.source?.data else { return }
            // Notifications can coalesce while the main queue is busy.
            if let level = self.current() { self.observe(level) }
            else if flags.contains(.critical) { self.observe(.critical) }
            else if flags.contains(.warning) { self.observe(.warning) }
            else if flags.contains(.normal) { self.observe(.normal) }
        }
        source.resume()
        if let level = current() { observe(level) }
    }

    deinit { source?.cancel(); confirmation?.cancel() }

    nonisolated static func systemLevel() -> VoiceMemoryPressure? {
        var value: Int32 = 0
        var size = MemoryLayout.size(ofValue: value)
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &value, &size, nil, 0) == 0 else { return nil }
        switch value {
        case 1: return .normal
        case 2: return .warning
        case 4: return .critical
        default: return nil
        }
    }

    func observe(_ level: VoiceMemoryPressure) {
        guard level != last else { return }
        last = level
        confirmation?.cancel()
        changed(level)
        guard level == .critical else { return }
        confirmation = Task { [weak self, grace] in
            do { try await Task.sleep(for: grace) } catch { return }
            guard let self, last == .critical else { return }
            if let level = current(), level != .critical { observe(level) }
            else { criticalAfterCleanup() }
        }
    }
}
