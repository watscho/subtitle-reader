import AudioToolbox
import AVFoundation
import Synchronization

/// Plays one line at a time through Apple's time and pitch unit.
///
/// The unit's output is 75-85 ms behind its input. Behind an AVAudioPlayerNode every line after a pause
/// came out that much late. The speech is already here when a line starts, so this player runs the unit
/// through its delay at once and begins with the first word.
@MainActor
final class LinePlayer {
    enum Completion { case rendered, playedBack }

    private struct Pending {
        let slot: Int
        let buffer: AVAudioPCMBuffer
        let kind: Completion
        let action: @MainActor @Sendable () -> Void
    }

    private(set) var node: AVAudioSourceNode?
    private var feed: LineFeed?
    private var pending: [Pending] = []
    /// Buffers of an interrupted line outlive it by one, in case the render thread is still inside a cycle.
    private var retired: [Pending] = []
    private var signal: DispatchSourceUserDataAdd?
    /// How long a rendered sample takes to leave the device.
    var outputDelay: () -> TimeInterval = { 0 }
    /// Stays true through a pause in the middle of a line, until `stop`.
    private(set) var isPlaying = false

    var rate: Float = 1 { didSet { feed?.rate.store(rate.bitPattern, ordering: .relaxed) } }
    var pitchCents: Float = 0 { didSet { feed?.cents.store(pitchCents.bitPattern, ordering: .relaxed) } }
    var isMuted = false { didSet { feed?.muted.store(isMuted, ordering: .relaxed) } }

    /// Seconds of speech scheduled and not heard in full yet.
    var queuedSeconds: Double {
        pending.reduce(0) { $0 + Double($1.buffer.frameLength) / $1.buffer.format.sampleRate }
    }
    /// Grows while the output device asks for sound.
    var renderCycles: Int { feed?.cycles.load(ordering: .relaxed) ?? 0 }
    /// Seconds of the current line that have been rendered, at its normal speed.
    var playedSeconds: Double {
        guard let feed else { return 0 }
        return Double(feed.played.load(ordering: .relaxed)) / feed.sampleRate
    }

    /// Called with the engine stopped. The caller connects the new node.
    func prepare(_ format: AVAudioFormat) throws -> AVAudioSourceNode {
        stop()
        signal?.cancel()
        let signal = DispatchSource.makeUserDataAddSource(queue: .main)
        signal.setEventHandler { [weak self, weak signal] in
            guard let signal else { return }
            MainActor.assumeIsolated { self?.finish(from: signal) }
        }
        signal.activate()
        self.signal = signal
        let feed = try LineFeed(format, signal: signal)
        feed.rate.store(rate.bitPattern, ordering: .relaxed)
        feed.cents.store(pitchCents.bitPattern, ordering: .relaxed)
        feed.muted.store(isMuted, ordering: .relaxed)
        self.feed = feed
        let node = feed.makeNode(format)
        self.node = node
        return node
    }

    /// Plays right away. Later buffers of the same line follow without a gap.
    func schedule(_ buffer: AVAudioPCMBuffer, completion kind: Completion, _ action: @escaping @MainActor @Sendable () -> Void) throws {
        guard let feed, let samples = buffer.floatChannelData?[0] else { throw CocoaError(.fileReadCorruptFile) }
        if !isPlaying { feed.played.store(0, ordering: .relaxed) }
        // Keep the buffer before the render thread can see its samples.
        pending.append(Pending(slot: feed.nextSlot, buffer: buffer, kind: kind, action: action))
        guard feed.append(samples, count: Int(buffer.frameLength)) else {
            pending.removeLast()
            throw CocoaError(.fileReadTooLarge)
        }
        isPlaying = true
    }

    /// Nothing follows the scheduled buffers. Until then the player waits for more speech instead of
    /// reading silence into the middle of a word.
    func endLine() { feed?.endLine() }

    func stop() {
        isPlaying = false
        feed?.discardAll()
        retired = Array(pending)
        pending = []
    }

    private func finish(from source: DispatchSourceUserDataAdd) {
        guard source === signal, let feed else { return }
        // Slots are numbered from the start, so a late signal of a stopped line cannot finish the next one.
        let heard = feed.finished.load(ordering: .acquiring)
        while let next = pending.first, next.slot < heard {
            pending.removeFirst()
            switch next.kind {
            case .rendered: next.action()
            case .playedBack: DispatchQueue.main.asyncAfter(deadline: .now() + outputDelay(), execute: next.action)
            }
        }
    }
}

/// Speech handed from the main thread to the render thread. The render thread never locks, allocates or frees.
private final class LineFeed: @unchecked Sendable {
    private static let capacity = 64
    private static let maximumFrames = 4096

    private struct Slot {
        var samples: UnsafePointer<Float>
        var count: Int
    }

    let sampleRate: Double
    let rate = Atomic<UInt32>(Float(1).bitPattern), cents = Atomic<UInt32>(0)
    let muted = Atomic<Bool>(false), played = Atomic<Int>(0), cycles = Atomic<Int>(0), finished = Atomic<Int>(0)
    private let slots = UnsafeMutablePointer<Slot>.allocate(capacity: capacity)
    private let written = Atomic<Int>(0), complete = Atomic<Int>(0), discarded = Atomic<Int>(0)
    private let signal: DispatchSourceUserDataAdd
    private var unit: AudioUnit?
    private var delay = 0.0         // of the unit at normal speed, in seconds
    private let discard = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!,
                                           frameCapacity: AVAudioFrameCount(maximumFrames))!

    // Used by the render thread only.
    private var done = 0            // slots heard in full
    private var doneFrames = 0      // where the last of them ended in the line
    private var reading = 0         // the slot the unit reads next, and how far
    private var offset = 0
    private var available = 0       // slots that can be read
    private var heard = 0.0
    private var active = false
    private var drain = 0
    private var clock = 0.0
    private var currentRate: Float = 1, currentCents: Float = 0

    init(_ format: AVAudioFormat, signal: DispatchSourceUserDataAdd) throws {
        sampleRate = format.sampleRate
        self.signal = signal
        var description = AudioComponentDescription(componentType: kAudioUnitType_FormatConverter, componentSubType: kAudioUnitSubType_NewTimePitch,
                                                    componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        func check(_ status: OSStatus) throws {
            if status != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        }
        guard format.channelCount == 1, format.commonFormat == .pcmFormatFloat32,
              let component = AudioComponentFindNext(nil, &description) else { throw CocoaError(.featureUnsupported) }
        try check(AudioComponentInstanceNew(component, &unit))
        guard let unit else { throw CocoaError(.featureUnsupported) }
        var stream = format.streamDescription.pointee, slice = UInt32(Self.maximumFrames)
        for scope in [kAudioUnitScope_Input, kAudioUnitScope_Output] {
            try check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, scope, 0, &stream, UInt32(MemoryLayout.size(ofValue: stream))))
        }
        try check(AudioUnitSetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &slice, 4))
        var input = AURenderCallbackStruct(inputProc: { context, _, _, _, frames, data in
            guard let data else { return kAudio_ParamError }
            Unmanaged<LineFeed>.fromOpaque(context).takeUnretainedValue().read(Int(frames), into: data)
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        try check(AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &input,
                                       UInt32(MemoryLayout.size(ofValue: input))))
        try check(AudioUnitInitialize(unit))
        var size = UInt32(MemoryLayout.size(ofValue: delay))
        try check(AudioUnitGetProperty(unit, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &delay, &size))
    }

    deinit {
        if let unit {
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
        }
        slots.deallocate()
    }

    // MARK: Main thread

    var nextSlot: Int { written.load(ordering: .relaxed) }

    /// Outside the main actor, so that the render block is not isolated to it.
    func makeNode(_ format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { silent, _, frames, output in self.render(frames, output, silent) }
    }

    func append(_ samples: UnsafePointer<Float>, count: Int) -> Bool {
        let next = written.load(ordering: .relaxed)
        guard next - finished.load(ordering: .acquiring) < Self.capacity else { return false }
        slots.advanced(by: next % Self.capacity).initialize(to: Slot(samples: samples, count: count))
        written.store(next + 1, ordering: .releasing)
        return true
    }

    func endLine() { complete.store(written.load(ordering: .relaxed), ordering: .releasing) }

    func discardAll() {
        let all = written.load(ordering: .relaxed)
        complete.store(all, ordering: .releasing)
        discarded.store(all, ordering: .releasing)
    }

    // MARK: Render thread

    func render(_ frames: AVAudioFrameCount, _ output: UnsafeMutablePointer<AudioBufferList>, _ silent: UnsafeMutablePointer<ObjCBool>) -> OSStatus {
        func silence() -> OSStatus {
            for buffer in UnsafeMutableAudioBufferListPointer(output) { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            silent.pointee = true
            return noErr
        }
        cycles.add(1, ordering: .relaxed)
        guard let unit else { return silence() }
        let dropped = discarded.load(ordering: .acquiring)
        if dropped > done {
            done = dropped
            finished.store(done, ordering: .releasing)
            active = false
            drain = 0
        }
        // Read before the slot count: a line marked complete can only have gained slots since.
        let end = complete.load(ordering: .acquiring)
        available = written.load(ordering: .acquiring)
        let starting = !active && done < available
        if starting {
            AudioUnitReset(unit, kAudioUnitScope_Global, 0)
            reading = done
            offset = 0; doneFrames = 0
            heard = 0
        }
        guard active || starting || drain > 0 else { return silence() }

        let speed = Float(bitPattern: rate.load(ordering: .relaxed)), tone = Float(bitPattern: cents.load(ordering: .relaxed))
        let advance = Double(frames) * Double(speed)
        // Half of the delay is input and half is output. Stay a little short of it to keep the first consonant whole.
        let skipped = starting ? min(Self.maximumFrames, Int(0.95 * delay / 2 * (1 + 1 / Double(speed)) * sampleRate)) : 0
        if end < available {
            var ready = -offset
            for slot in reading..<available { ready += slots[slot % Self.capacity].count }
            if Double(ready) < advance + Double(skipped) * Double(speed) + 64 { return silence() }
        }
        active = active || starting
        if speed != currentRate {
            AudioUnitSetParameter(unit, kNewTimePitchParam_Rate, kAudioUnitScope_Global, 0, speed, 0)
            currentRate = speed
        }
        if tone != currentCents {
            AudioUnitSetParameter(unit, kNewTimePitchParam_Pitch, kAudioUnitScope_Global, 0, tone, 0)
            currentCents = tone
        }
        if skipped > 0 {
            discard.frameLength = AVAudioFrameCount(skipped)
            let status = process(unit, AVAudioFrameCount(skipped), discard.mutableAudioBufferList)
            guard status == noErr else { return status }
        }
        let status = process(unit, frames, output)
        guard status == noErr else { return status }
        if muted.load(ordering: .relaxed) { _ = silence() }

        guard active else {
            drain -= Int(frames)
            return noErr
        }
        heard += advance
        played.store(Int(heard), ordering: .relaxed)
        var count: UInt = 0
        while done < available, Double(doneFrames + slots[done % Self.capacity].count) <= heard {
            doneFrames += slots[done % Self.capacity].count
            done += 1
            count += 1
        }
        if count > 0 {
            finished.store(done, ordering: .releasing)
            if done == available, end == available {
                active = false
                // A speed change shifts the unit's own position by up to a hop. Let the quiet end out.
                drain = Int(sampleRate / 20)
            }
            signal.add(data: count)
        }
        return noErr
    }

    private func process(_ unit: AudioUnit, _ frames: AVAudioFrameCount, _ output: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        var flags = AudioUnitRenderActionFlags(), time = AudioTimeStamp()
        time.mSampleTime = clock
        time.mFlags = .sampleTimeValid
        clock += Double(frames)
        return AudioUnitRender(unit, &flags, &time, 0, frames, output)
    }

    private func read(_ frames: Int, into list: UnsafeMutablePointer<AudioBufferList>) {
        guard let target = UnsafeMutableAudioBufferListPointer(list).first?.mData?.assumingMemoryBound(to: Float.self) else { return }
        var filled = 0
        while filled < frames, reading < available {
            let slot = slots[reading % Self.capacity]
            let count = min(frames - filled, slot.count - offset)
            memcpy(target + filled, slot.samples + offset, count * MemoryLayout<Float>.stride)
            filled += count
            offset += count
            if offset == slot.count { reading += 1; offset = 0 }
        }
        if filled < frames { memset(target + filled, 0, (frames - filled) * MemoryLayout<Float>.stride) }
    }
}
