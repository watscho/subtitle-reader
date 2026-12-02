import Foundation
import os

/// Live and silent synthesis share the same worker, request key and PCM writer.
@MainActor
final class DialogueAudioSynthesis {
    typealias Event = VoiceProcess.Event
    typealias Receive = (Event) -> Void

    private final class Live {
        let receive: Receive
        let capacity: () -> Bool
        var reader: DialogueAudioFile.Reader?
        var following: Job?
        var offset: UInt64 = 0
        var reading = false
        // At most one unspooled packet if persistent storage is unavailable.
        var pending: (DialogueAudioFile.Packet, () -> Void)?

        init(receive: @escaping Receive, capacity: @escaping () -> Bool) {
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
        let id = UUID()
        let request: DialogueAudioRequest
        let spool = Spool()
        var url: URL?
        var started = false
        var finished = false
        var receivedPCM = false
        weak var batch: Batch?
        var written: UInt64 = 0

        init(_ request: DialogueAudioRequest) { self.request = request }
    }

    private let processes: [VoiceBackend: VoiceProcess]
    private let disk = DispatchQueue(label: "SubtitleReader.DialogueAudio", qos: .userInitiated)
    private let keys = DialogueAudioKeys()
    private var openedDirectories = Set<URL>()
    private var live: Live?
    private var batch: Batch?
    private var job: Job?
    var onIdle: (() -> Void)?

    init(processes: [VoiceBackend: VoiceProcess]) { self.processes = processes }

    var activeBackend: VoiceBackend? { job?.request.speaker.backend }

    private func onDisk<T>(_ work: @escaping () throws -> T, then done: @escaping (Result<T, Error>) -> Void) {
        disk.async {
            let result = Result { try work() }
            DispatchQueue.main.async { done(result) }
        }
    }

    private func lookup(_ request: DialogueAudioRequest, in directory: URL,
                        then done: @escaping (Result<(URL, DialogueAudioFile.Reader?), Error>) -> Void) {
        let process = processes[request.speaker.backend]
        let assets = process?.synthesisAssets(for: request.speaker) ?? []
        let worker = request.previousDialogue == nil ? nil : process?.deliveryWorker
        let keys = keys
        let firstUse = openedDirectories.insert(directory.standardizedFileURL).inserted
        onDisk({
            if firstUse { DialogueAudioFile.removeAbandonedWrites(in: directory) }
            let key = try keys.key(for: request, assets: assets, worker: worker)
            let url = directory.appendingPathComponent(key).appendingPathExtension("pcm")
            return (url, try? DialogueAudioFile.Reader(url))
        }, then: done)
    }

    func speak(_ request: DialogueAudioRequest, in directory: URL?,
               capacity: @escaping () -> Bool, receive: @escaping Receive) {
        let turn = Live(receive: receive, capacity: capacity)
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
                    if self.job?.url != url { self.interruptJob() }
                    turn.reader = reader
                    self.pump()
                } else if let job = self.job, job.url == url {
                    turn.following = job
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

    private func startLive(_ request: DialogueAudioRequest, url: URL?, turn: Live) {
        interruptJob()
        let next = Job(request)
        next.url = url
        turn.following = next
        job = next
        synthesize(next)
    }

    func endLive() {
        guard let turn = live else { return }
        live = nil
        if let job, turn.following === job && job.batch == nil { interruptJob() }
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
        guard let batch, live == nil, job == nil else { return }
        guard batch.index < batch.requests.count else {
            self.batch = nil
            onIdle?()
            batch.completion(nil)
            return
        }
        let next = Job(batch.requests[batch.index])
        next.batch = batch
        job = next
        lookup(next.request, in: batch.directory) { [weak self, weak next] result in
            guard let self, let next, self.job === next else { return }
            switch result {
            case .success(let (url, reader)):
                next.url = url
                if reader != nil {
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
                        previousDialogue: request.previousDialogue, compactPauses: request.compactPauses) { [weak self, weak current] event, consumed in
            guard let self, let current, self.job === current else { consumed(); return }
            self.handle(event, from: current, consumed: consumed)
        }
    }

    private func handle(_ event: Event, from current: Job, consumed: @escaping () -> Void) {
        let spool = current.spool
        switch event {
        case .audio(let data, let rate):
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
            guard current.url != nil else { complete(current, error: nil); return }
            onDisk({
                guard !spool.cancelled.withLock({ $0 }) else { return }
                guard let writer = spool.writer else { throw CocoaError(.fileWriteUnknown) }
                try writer.finish()
            }) { [weak self, weak current] result in
                guard let self, let current, self.job === current else { return }
                if case .failure(let error) = result { self.reportStorageFailure(error, from: current) }
                self.complete(current, error: nil)
            }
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
        current.finished = true
        if error != nil { cancel(current) }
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

    private func interruptJob() {
        guard let current = job else { return }
        job = nil
        cancel(current)
    }

    private func cancel(_ current: Job) {
        let spool = current.spool
        spool.cancelled.withLock { $0 = true }
        disk.async { spool.writer = nil }
        if current.started { processes[current.request.speaker.backend]?.cancel(interruptImmediately: current.batch != nil) }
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
