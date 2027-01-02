import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A per-request ephemeral session with a streaming byte limit. Delegate
/// callbacks are serialized by URLSession's default delegate queue.
final class BoundedMapResponse: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let limit: Int
    private let live: Bool
    init(limit: Int, live: Bool = false) {
        self.limit = limit
        self.live = live
    }

    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var session: URLSession?
    private var continuation: CheckedContinuation<Data, Error>?
    private var cancelled = false
    private var body = Data()
    private var failure: Error?
    private var cellular = false
    private var received = 0
    var receivedBytes: Int { lock.withLock { received } }

    /// Metrics are collected before task completion on the session delegate queue.
    func loadMeasured(_ request: URLRequest) async throws -> (Data, Bool) {
        let data = try await load(request)
        return (data, lock.withLock { cellular })
    }

    func load(_ request: URLRequest) async throws -> Data {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let config = URLSessionConfiguration.ephemeral
                config.urlCache = nil
                config.httpCookieStorage = nil
                config.urlCredentialStorage = nil
                config.requestCachePolicy = .reloadIgnoringLocalCacheData
                config.timeoutIntervalForRequest = 12
                config.timeoutIntervalForResource = 15
                if live {
                    config.allowsCellularAccess = true
                    config.allowsConstrainedNetworkAccess = false
                }
                let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
                let task = session.dataTask(with: request)
                lock.lock()
                if cancelled {
                    lock.unlock()
                    session.invalidateAndCancel()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                self.session = session
                self.task = task
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            self.cancel()
        }
    }

    private func cancel() {
        lock.lock()
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            failure = CensusRoadError.http
            completionHandler(.cancel)
            return
        }
        guard response.expectedContentLength <= Int64(limit) else {
            failure = CensusRoadError.limitExceeded
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.withLock { received = min(limit, received + data.count) }
        guard data.count <= limit - body.count else {
            failure = CensusRoadError.limitExceeded
            dataTask.cancel()
            return
        }
        body.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didFinishCollecting metrics: URLSessionTaskMetrics) {
        let observed = metrics.transactionMetrics.contains { $0.isCellular }
        lock.withLock { cellular = observed }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let continuation = self.continuation
        let cancelled = self.cancelled
        self.continuation = nil
        self.task = nil
        self.session = nil
        lock.unlock()
        session.finishTasksAndInvalidate()
        if cancelled { continuation?.resume(throwing: CancellationError()) }
        else if let failure = failure ?? error { continuation?.resume(throwing: failure) }
        else { continuation?.resume(returning: body) }
    }
}
