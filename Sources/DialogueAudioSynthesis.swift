import Foundation
import os

enum VoiceMemoryPressure { case normal, warning, critical }

struct VoiceStartup: Equatable {
    let backend: VoiceBackend
    let phase: VoiceProcess.StartupPhase

    var message: BilingualText {
        if backend == .macos || backend == .piper {
            return BilingualText("Preparing voice · \(backend.title)…", "Подготовка голоса · \(backend.title)…")
        }
        switch phase {
        case .loading:
            return BilingualText("Loading voice model · \(backend.title)…", "Загрузка модели · \(backend.title)…")
        case .generating:
            return BilingualText("Generating speech · \(backend.title)…", "Генерация озвучки · \(backend.title)…")
        }
    }
}

/// Live and silent synthesis share the same worker, request key and PCM writer.
@MainActor
final class DialogueAudioSynthesis {
    typealias Event = VoiceProcess.Event
    typealias Receive = (Event) -> Void

    private final class Live {
        let request: DialogueAudioRequest?
        let receive: Receive
        let capacity: () -> Bool
        let skipped: () -> Void
        var mayGenerate: Bool
        var prepared = false
        var reader: DialogueAudioFile.Reader?
        var following: Job?
        var offset: UInt64 = 0
        var reading = false
        // At most one unspooled packet if persistent storage is unavailable.
        var pending: (DialogueAudioFile.Packet, () -> Void)?

        init(_ request: DialogueAudioRequest? = nil, mayGenerate: Bool = false, skipped: @escaping () -> Void = {},
             receive: @escaping Receive, capacity: @escaping () -> Bool) {
            self.request = request
            self.mayGenerate = mayGenerate
            self.skipped = skipped
            self.receive = receive
            self.capacity = capacity
        }
    }

    private final class Batch {
        let requests: [DialogueAudioRequest]
        let directory: URL
        let progress: (Int, Int) -> Void
        let completion: (BilingualText?) -> Void
        var index = 0

        init(_ requests: [DialogueAudioRequest], _ directory: URL,
             _ progress: @escaping (Int, Int) -> Void, _ completion: @escaping (BilingualText?) -> Void) {
            self.requests = requests
            self.directory = directory
            self.progress = progress
            self.completion = completion
        }
    }

    /// The writer belongs to the disk queue. Cancellation is visible immediately.
    private final class Spool: @unchecked Sendable {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        var writer: DialogueAudioFile.Writer?
    }

    private final class Job {
        let id: UUID
        let request: DialogueAudioRequest
        let renderCompletion: ((Result<Void, Error>) -> Void)?
        let spool = Spool()
        var url: URL?
        var started = false
        var finished = false
        var receivedPCM = false
        var speculative = false
        var isPublishing: Bool { !speculative && receivedPCM && !started && !finished }
        weak var batch: Batch?
        var written: UInt64 = 0
        var writtenSeconds: TimeInterval = 0
        var writtenRate: Double = 0

        init(_ request: DialogueAudioRequest, id: UUID = UUID(), renderCompletion: ((Result<Void, Error>) -> Void)? = nil) {
            self.request = request
            self.id = id
            self.renderCompletion = renderCompletion
        }
    }

    private let processes: [VoiceBackend: VoiceProcess]
    private let disk = DispatchQueue(label: "SubtitleReader.DialogueAudio", qos: .userInitiated)
    private static let maintenance = DispatchQueue(label: "SubtitleReader.AudioCleanup", qos: .utility)
    private let keys = DialogueAudioKeys()
    private let discovery = DialogueAudioDiscovery()
    private var openedDirectories = Set<URL>()
    private var live: Live?
    private var nextRecording: (duration: TimeInterval, rate: Double)?
    var nextDuration: TimeInterval? { nextRecording?.duration }
    var nextSampleRate: Double? { nextRecording?.rate }
    private var batch: Batch?
    private var job: Job?
    private var pausedRender: Job?
    private var memoryPressure: VoiceMemoryPressure = .normal
    private var generationSuspended = false
    var onIdle: (() -> Void)?
    var onLiveGeneration: ((VoiceBackend) -> Void)?
    var onCachedAudio: ((DialogueAudioRequest, URL) -> Void)?
    var onStartup: ((VoiceStartup?) -> Void)?
    private var startup: VoiceStartup? {
        didSet { if startup != oldValue { onStartup?(startup) } }
    }

    init(processes: [VoiceBackend: VoiceProcess]) { self.processes = processes }

    var activeBackend: VoiceBackend? { job?.request.speaker.backend }

    // The player schedules only three packets ahead. A verified file or a completed
    // spool can be much longer. Never read the disk queue's mutable file position.
    var recordedDuration: TimeInterval? {
        if let reader = live?.reader { return reader.duration }
        guard let job = live?.following, job.finished, job.url != nil else { return nil }
        return job.writtenSeconds
    }

    enum PlaybackSource: String { case library, cache, synthesis, prepared }

    // Read at first PCM, after the asynchronous natural-key lookup has resolved.
    var playbackSource: PlaybackSource? {
        guard let live else { return nil }
        if live.request == nil { return .library }
        if live.prepared { return .prepared }
        return live.reader != nil ? .cache : .synthesis
    }

    func preventLiveGeneration() {
        cancelNext()
        live?.mayGenerate = false
    }

    // Only use spare capacity in a resident Silero process. Never open a
    // second model, interrupt another producer or advance the speech queue.
    var canPrepareNext: Bool {
        live != nil && job == nil && batch == nil && pausedRender == nil &&
            memoryPressure == .normal && processes[.silero]?.isReady == true &&
            processes[.silero]?.isGenerating == false
    }

    func prepareNext(_ request: DialogueAudioRequest, in directory: URL) {
        guard request.speaker.backend == .silero, canPrepareNext else { return }
        let next = Job(request)
        next.speculative = true
        job = next
        lookup(request, in: directory) { [weak self, weak next] result in
            guard let self, let next, self.job === next else { return }
            if case .success(let (url, reader)) = result {
                if reader == nil, self.processes[.silero]?.isReady == true {
                    next.url = url
                    self.synthesize(next)
                    return
                }
                self.nextRecording = reader.map { ($0.duration, $0.rate) }
            }
            self.job = nil
            self.runBatch()
        }
    }

    func cancelNext() {
        nextRecording = nil
        guard job?.speculative == true else { return }
        interruptJob()
        runBatch()
    }

    func setMemoryPressure(_ level: VoiceMemoryPressure) {
        memoryPressure = level
        switch level {
        case .normal:
            generationSuspended = false
            runBatch()
        case .warning:
            cancelNext()
        case .critical:
            generationSuspended = true
            // An outstanding lookup may still play a cache hit. A miss for this turn must
            // never start a worker, even if normal pressure returns before disk replies.
            preventLiveGeneration()
            pauseManualJobIfNeeded()
        }
    }

    /// Called after idle workers have been released and the pressure level rechecked.
    func cancelLiveIfMemoryPressureIsCritical() {
        guard memoryPressure == .critical, let current = job, current.started,
              let turn = live, turn.following === current else { return }
        interruptJob(immediately: true)
        skip(turn)
    }

    private func skip(_ turn: Live) {
        guard live === turn else { return }
        live = nil
        turn.skipped()
        runBatch()
        if job == nil { onIdle?() }
    }

    private func pauseManualJobIfNeeded() {
        guard generationSuspended, let current = job, live?.following !== current else { return }
        // A worker that sent its final event has already generated a complete recording.
        // Let the disk queue finish publishing it and advancing its batch cursor.
        guard !current.isPublishing else { return }
        if let completion = current.renderCompletion {
            let retry = Job(current.request, id: current.id, renderCompletion: completion)
            retry.url = current.url
            pausedRender = retry
            interruptJob(notifyRender: false)
        } else if current.batch != nil {
            interruptJob()
        }
    }

    private func onDisk<T>(_ work: @escaping () throws -> T, then done: @escaping (Result<T, Error>) -> Void) {
        disk.async {
            let result = Result { try work() }
            DispatchQueue.main.async { done(result) }
        }
    }

    func naturalCacheKey(for request: DialogueAudioRequest) async throws -> String {
        let process = processes[request.speaker.backend]
        let assets = process?.synthesisAssets(for: request.speaker) ?? []
        let worker = request.previousDialogue == nil ? nil : process?.deliveryWorker
        let keys = keys
        return try await withCheckedThrowingContinuation { continuation in
            onDisk({ try keys.key(for: request, assets: assets, worker: worker) }) { continuation.resume(with: $0) }
        }
    }

    func existingCachedKeys(for requests: [DialogueAudioRequest], in directory: URL,
                            among candidateKeys: Set<String>? = nil) async throws -> [(DialogueAudioRequest, String)] {
        guard !requests.isEmpty, candidateKeys?.isEmpty != true else { return [] }
        let speakers = Set(requests.map(\.speaker))
        let files = Dictionary(uniqueKeysWithValues: speakers.map { speaker in
            (speaker, processes[speaker.backend]?.synthesisAssets(for: speaker) ?? [])
        })
        return try await discovery.matches(for: requests, assets: files, in: directory, among: candidateKeys)
    }

    private func lookup(_ request: DialogueAudioRequest, in directory: URL,
                        then done: @escaping (Result<(URL, DialogueAudioFile.Reader?), Error>) -> Void) {
        let process = processes[request.speaker.backend]
        let assets = process?.synthesisAssets(for: request.speaker) ?? []
        let worker = request.previousDialogue == nil ? nil : process?.deliveryWorker
        let keys = keys
        let firstUse = openedDirectories.insert(directory.standardizedFileURL).inserted
        onDisk({
            let key = try keys.key(for: request, assets: assets, worker: worker)
            let url = directory.appendingPathComponent(key).appendingPathExtension("pcm")
            return (url, try? DialogueAudioFile.Reader(url))
        }) { result in
            done(result)
            // Let the player request its first packet before starting directory maintenance.
            // Later packets and misses must also never queue behind a full profile scan.
            if firstUse {
                Self.maintenance.async { DialogueAudioFile.removeAbandonedWrites(in: directory) }
            }
        }
    }

    func speak(_ request: DialogueAudioRequest, in directory: URL?,
               capacity: @escaping () -> Bool, skipped: @escaping () -> Void = {}, receive: @escaping Receive) {
        nextRecording = nil
        if job?.speculative == true && (directory == nil || job?.request != request) { cancelNext() }
        if job?.renderCompletion != nil { interruptForPlayback() }
        let turn = Live(request, mayGenerate: !generationSuspended, skipped: skipped, receive: receive, capacity: capacity)
        live = turn
        guard let directory else {
            startLive(request, url: nil, turn: turn)
            return
        }
        lookup(request, in: directory) { [weak self, weak turn] result in
            guard let self, let turn, self.live === turn else { return }
            switch result {
            case .success(let (url, reader)):
                if let reader {
                    if self.job?.speculative == true || self.job?.url != url { self.interruptForPlayback() }
                    turn.reader = reader
                    self.pump()
                    self.onCachedAudio?(request, url)
                } else if !turn.mayGenerate {
                    self.skip(turn)
                } else if let job = self.job, job.url == url {
                    turn.following = job
                    self.onLiveGeneration?(request.speaker.backend)
                    if job.speculative {
                        turn.prepared = true
                        job.speculative = false
                        if !job.started { self.publish(job) }
                    }
                    self.pump()
                } else {
                    self.startLive(request, url: url, turn: turn)
                }
            case .failure(let error):
                Self.logCacheFailure(error)
                self.startLive(request, url: nil, turn: turn)
            }
        }
    }

    func playCachedAudio(at url: URL, capacity: @escaping () -> Bool, receive: @escaping Receive) {
        nextRecording = nil
        interruptForPlayback()
        let turn = Live(receive: receive, capacity: capacity)
        live = turn
        onDisk({ try DialogueAudioFile.Reader(url) }) { [weak self, weak turn] result in
            guard let self, let turn, self.live === turn else { return }
            switch result {
            case .success(let reader):
                turn.reader = reader
                self.pump()
            case .failure: turn.receive(.failed)
            }
        }
    }

    func renderCachedAudio(_ request: DialogueAudioRequest, to url: URL) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                guard !Task.isCancelled else { continuation.resume(throwing: CancellationError()); return }
                guard pausedRender == nil, batch == nil, job?.renderCompletion == nil,
                      generationSuspended || (live == nil && job == nil) else {
                    continuation.resume(throwing: BilingualText("Wait for the current audio to finish.",
                                                               "Дождись окончания текущей озвучки."))
                    return
                }
                let next = Job(request, id: id) { continuation.resume(with: $0) }
                next.url = url
                if generationSuspended { pausedRender = next }
                else {
                    job = next
                    synthesize(next)
                }
            }
        } onCancel: {
            Task { @MainActor in
                if let parked = self.pausedRender, parked.id == id {
                    self.pausedRender = nil
                    // Serialize cancellation with cleanup of an earlier attempt.
                    self.cancel(parked)
                    return
                }
                guard self.job?.id == id else { return }
                self.interruptJob()
                self.runBatch()
                if self.job == nil { self.onIdle?() }
            }
        }
    }

    private func startLive(_ request: DialogueAudioRequest, url: URL?, turn: Live) {
        guard turn.mayGenerate else { skip(turn); return }
        interruptJob()
        let next = Job(request)
        next.url = url
        turn.following = next
        job = next
        onLiveGeneration?(request.speaker.backend)
        synthesize(next)
    }

    func endLive(keepNext: Bool = false) {
        if !keepNext { cancelNext() }
        guard let turn = live else { return }
        live = nil
        if let job, turn.following === job && job.batch == nil { interruptJob() }
        pauseManualJobIfNeeded()
        runBatch()
    }

    func prepare(_ requests: [DialogueAudioRequest], in directory: URL,
                 progress: @escaping (Int, Int) -> Void, completion: @escaping (BilingualText?) -> Void) {
        cancelPreparation()
        batch = Batch(requests, directory, progress, completion)
        progress(0, requests.count)
        runBatch()
    }

    func cancelPreparation() {
        guard let old = batch else { return }
        batch = nil
        if let job, job.batch === old {
            if live?.following !== job { interruptJob() }
            job.batch = nil
        }
        old.completion(BilingualText("Preparation cancelled.", "Подготовка отменена."))
        onIdle?()
    }

    private func runBatch() {
        guard live == nil, job == nil else { return }
        if !generationSuspended, let next = pausedRender {
            pausedRender = nil
            job = next
            synthesize(next)
            return
        }
        guard let batch else { return }
        guard batch.index < batch.requests.count else {
            self.batch = nil
            onIdle?()
            batch.completion(nil)
            return
        }
        guard !generationSuspended else { return }
        let next = Job(batch.requests[batch.index])
        next.batch = batch
        job = next
        lookup(next.request, in: batch.directory) { [weak self, weak next] result in
            guard let self, let next, self.job === next else { return }
            switch result {
            case .success(let (url, reader)):
                next.url = url
                if reader != nil {
                    self.onCachedAudio?(next.request, url)
                    self.complete(next, error: nil)
                } else {
                    self.synthesize(next)
                }
            case .failure(let error):
                self.complete(next, error: Self.storageError(error))
            }
        }
    }

    private func synthesize(_ current: Job) {
        let request = current.request
        guard let process = processes[request.speaker.backend] else {
            complete(current, error: Self.synthesisError(request.speaker.backend))
            return
        }
        current.started = true
        process.request(id: current.id, text: request.text, speaker: request.speaker,
                        previousDialogue: request.previousDialogue, compactPauses: request.compactPauses,
                        voiceDirection: request.voiceDirection, progress: { [weak self, weak current] phase in
            guard let self, let current, self.job === current, !current.speculative else { return }
            self.startup = VoiceStartup(backend: request.speaker.backend, phase: phase)
        }) { [weak self, weak current] event, consumed in
            guard let self, let current, self.job === current else { consumed(); return }
            self.handle(event, from: current, consumed: consumed)
        }
    }

    private func handle(_ event: Event, from current: Job, consumed: @escaping () -> Void) {
        let spool = current.spool
        switch event {
        case .audio(let data, let rate):
            startup = nil
            current.receivedPCM = true
            let packet = DialogueAudioFile.Packet(data: data, rate: rate)
            guard let url = current.url else {
                deliverUnspooled(packet, from: current, consumed: consumed)
                return
            }
            onDisk({
                guard !spool.cancelled.withLock({ $0 }) else { return }
                if spool.writer == nil { spool.writer = try DialogueAudioFile.Writer(url) }
                try spool.writer?.append(data, rate: rate)
            }) { [weak self, weak current] result in
                guard let self, let current, self.job === current else { consumed(); return }
                switch result {
                case .success:
                    current.written += UInt64(data.count)
                    current.writtenRate = rate
                    current.writtenSeconds += Double(data.count) / (2 * rate)
                    if self.live?.following === current { self.pump() }
                    consumed()
                case .failure(let error):
                    current.url = nil
                    self.reportStorageFailure(error, from: current)
                    self.deliverUnspooled(packet, from: current, consumed: consumed)
                }
            }
        case .failed:
            complete(current, error: Self.synthesisError(current.request.speaker.backend))
        case .finished:
            current.started = false
            guard current.receivedPCM else {
                complete(current, error: Self.synthesisError(current.request.speaker.backend))
                return
            }
            // Keep the private partial until dequeue confirms both the
            // request and profile-specific URL. A correction can discard it.
            if current.speculative {
                nextRecording = (current.writtenSeconds, current.writtenRate)
                return
            }
            publish(current)
        }
    }

    private func publish(_ current: Job) {
        guard let url = current.url else { complete(current, error: nil); return }
        let spool = current.spool
        let exclusive = current.renderCompletion != nil
        let request = current.request
        onDisk({
            guard !spool.cancelled.withLock({ $0 }) else { throw CancellationError() }
            guard let writer = spool.writer else { throw CocoaError(.fileWriteUnknown) }
            try writer.finish(exclusive: exclusive)
            if exclusive { try DialogueAudioFile.validate(url) }
        }) { [weak self, weak current] result in
            guard let self else { return }
            if case .success = result, !exclusive {
                self.onCachedAudio?(request, url)
                if let current, self.live?.following === current, let joined = self.live?.request,
                   joined != request { self.onCachedAudio?(joined, url) }
            }
            guard let current, self.job === current else { return }
            if case .failure(let error) = result { self.reportStorageFailure(error, from: current) }
            self.complete(current, error: nil)
        }
    }

    private func reportStorageFailure(_ error: Error, from current: Job) {
        Self.logCacheFailure(error)
        if live?.following === current {
            if let batch = current.batch, self.batch === batch {
                current.batch = nil
                self.batch = nil
                batch.completion(Self.storageError(error))
            }
        } else {
            complete(current, error: Self.storageError(error))
        }
    }

    private func deliverUnspooled(_ packet: DialogueAudioFile.Packet, from current: Job, consumed: @escaping () -> Void) {
        guard let turn = live, turn.following === current else { consumed(); return }
        turn.pending = (packet, consumed)
        pump()
    }

    private func complete(_ current: Job, error: BilingualText?) {
        guard job === current else { return }
        job = nil
        startup = nil
        current.finished = true
        if let error { cancel(current, with: error) }
        else { current.renderCompletion?(.success(())) }
        if let batch = current.batch, self.batch === batch {
            if let error {
                self.batch = nil
                batch.completion(error)
            } else {
                batch.index += 1
                batch.progress(batch.index, batch.requests.count)
            }
        }
        if let turn = live, turn.following === current {
            if error != nil { turn.receive(.failed) } else { pump() }
        }
        runBatch()
        if job == nil { onIdle?() }
    }

    private func interruptForPlayback() {
        // During pressure a cache hit needs no generation slot. Manual work that has already
        // finished generating can safely publish its complete file alongside cached playback.
        if generationSuspended, job?.isPublishing == true { return }
        interruptJob()
    }

    private func interruptJob(immediately: Bool = false, notifyRender: Bool = true) {
        guard let current = job else { return }
        job = nil
        startup = nil
        cancel(current, immediately: immediately || generationSuspended, notifyRender: notifyRender)
    }

    private func cancel(_ current: Job, with error: Error = CancellationError(),
                        immediately: Bool = false, notifyRender: Bool = true) {
        let spool = current.spool
        let renderCompletion = current.renderCompletion
        spool.cancelled.withLock { $0 = true }
        disk.async {
            if renderCompletion != nil { spool.writer?.discardPublication() }
            spool.writer = nil
            if notifyRender, let renderCompletion { DispatchQueue.main.async { renderCompletion(.failure(error)) } }
        }
        if current.started {
            processes[current.request.speaker.backend]?.cancel(interruptImmediately: immediately || current.batch != nil || renderCompletion != nil)
        }
    }

    /// Read at most three player buffers ahead. For a growing file, either a write or the next
    /// AVAudioPlayerNode completion will wake the pump. The main thread never reads the file.
    func pump() {
        guard let turn = live, !turn.reading, turn.capacity() else { return }
        let read: () throws -> DialogueAudioFile.Packet?
        if let reader = turn.reader {
            read = { try reader.next() }
        } else if let following = turn.following {
            guard turn.offset < following.written else {
                if let (packet, consumed) = turn.pending {
                    turn.pending = nil
                    turn.receive(.audio(packet.data, sampleRate: packet.rate))
                    consumed()
                } else if following.finished {
                    turn.following = nil
                    turn.receive(.finished)
                }
                return
            }
            let spool = following.spool
            let offset = turn.offset
            read = { try spool.writer?.read(at: offset) }
        } else { return }
        turn.reading = true
        onDisk(read) { [weak self, weak turn] result in
            guard let self, let turn, self.live === turn else { return }
            turn.reading = false
            switch result {
            case .success(let packet?):
                turn.offset += UInt64(packet.data.count)
                turn.receive(.audio(packet.data, sampleRate: packet.rate))
                self.pump()
            case .success(nil):
                if turn.reader != nil {
                    turn.reader = nil
                    turn.receive(.finished)
                } else {
                    turn.receive(.failed)
                }
            case .failure: turn.receive(.failed)
            }
        }
    }

    static func synthesisError(_ backend: VoiceBackend) -> BilingualText {
        BilingualText("\(backend.title) could not read the subtitle. Try again.",
                      "\(backend.title) не смог озвучить субтитры. Попробуй ещё раз.")
    }

    private static func storageError(_ error: Error) -> BilingualText {
        BilingualText("Could not save dialogue audio. \(error.localizedDescription)",
                      "Не удалось сохранить звук реплики. \(error.localizedDescription)")
    }

    private static func logCacheFailure(_ error: Error) {
        Logger(subsystem: "SubtitleReader", category: "DialogueAudio").error("Audio cache: \(error.localizedDescription, privacy: .public)")
    }
}
