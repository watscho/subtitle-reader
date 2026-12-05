import Foundation

/// Owns one HTTP request. Network callbacks serialize access to the file and the transfer result.
final class ReadyProfileTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let part: ReadyGameProfile.Part
    private let start: Int64
    private let offset: Int64
    private let output: FileHandle
    private let progress: ReadyProfileDownload.Progress
    private var position: Int64
    private var reported: Int64?
    private var failure: Error?
    private let lock = NSLock()
    private var canceled = false
    private var continuation: CheckedContinuation<Void, Error>?

    @Sendable static func run(_ part: ReadyGameProfile.Part, start: Int64, offset: Int64, output: FileHandle,
                              progress: @escaping ReadyProfileDownload.Progress) async throws {
        let transfer = ReadyProfileTransfer(part: part, start: start, offset: offset, output: output,
                                            progress: progress)
        var request = URLRequest(url: part.url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if offset > 0 { request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
        let session = URLSession(configuration: .ephemeral, delegate: transfer, delegateQueue: nil)
        let task = session.dataTask(with: request)
        defer { session.finishTasksAndInvalidate() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { transfer.begin(task, $0) }
        } onCancel: {
            transfer.cancel(task)
        }
    }

    private init(part: ReadyGameProfile.Part, start: Int64, offset: Int64, output: FileHandle,
                 progress: @escaping ReadyProfileDownload.Progress) {
        self.part = part
        self.start = start
        self.offset = offset
        self.output = output
        self.progress = progress
        position = offset
    }

    private func begin(_ task: URLSessionTask, _ continuation: CheckedContinuation<Void, Error>) {
        let ready = lock.withLock {
            guard !canceled else { return false }
            self.continuation = continuation
            return true
        }
        if ready { task.resume() }
        else {
            task.cancel()
            continuation.resume(throwing: CancellationError())
        }
    }

    private func cancel(_ task: URLSessionTask) {
        let started = lock.withLock {
            canceled = true
            return continuation != nil
        }
        if started { task.cancel() }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        do {
            guard let http = response as? HTTPURLResponse, http.url?.scheme == part.url.scheme else {
                throw ReadyProfileDownload.incomplete
            }
            switch http.statusCode {
            case 200:
                // Some servers ignore Range. Only restart this part after accepting a full response.
                try checkLength(http.expectedContentLength, expected: part.bytes)
                if offset > 0 {
                    try output.truncate(atOffset: UInt64(start))
                    position = 0
                    progress(start)
                }
            case 206:
                let range = "bytes \(offset)-\(part.bytes - 1)/\(part.bytes)"
                guard offset > 0, http.value(forHTTPHeaderField: "Content-Range") == range else {
                    throw ReadyProfileDownload.incomplete
                }
                try checkLength(http.expectedContentLength, expected: part.bytes - offset)
            default:
                throw BilingualText("Could not download the profile. Please try again.",
                                    "Не удалось скачать профиль. Попробуй ещё раз.")
            }
            try output.seek(toOffset: UInt64(start + position))
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        do {
            guard Int64(data.count) <= part.bytes - position else { throw ReadyProfileDownload.incomplete }
            try output.write(contentsOf: data)
            position += Int64(data.count)
            if reported.map({ position - $0 >= 4 * 1024 * 1024 }) ?? true {
                reported = position
                progress(start + position)
            }
        } catch {
            failure = error
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (waiter, wasCanceled) = lock.withLock {
            let waiter = continuation
            continuation = nil
            return (waiter, canceled)
        }
        if wasCanceled { waiter?.resume(throwing: CancellationError()) }
        else if let error = failure ?? error { waiter?.resume(throwing: error) }
        else if position != part.bytes { waiter?.resume(throwing: ReadyProfileDownload.incomplete) }
        else { waiter?.resume() }
    }

    private func checkLength(_ length: Int64, expected: Int64) throws {
        guard length < 0 || length == expected else { throw ReadyProfileDownload.incomplete }
    }
}
