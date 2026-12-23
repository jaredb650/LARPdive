import Foundation

/// One language model on this Mac, in its own process (brain.py). It ends when Meka Mode does, even after a crash.
final class Brain: @unchecked Sendable {
    private let process = Process(), to = Pipe(), from = Pipe(), queue = DispatchQueue(label: "brain")
    private struct Reply: Decodable { let answer: String, sure: Double }

    /// Starts loading right away; a question asked meanwhile waits for it.
    init(_ model: String, apps: [String]) {
        let folder = URL.applicationSupportDirectory.appending(path: "MekaMode/model")
        process.executableURL = folder.appending(path: ".venv/bin/python")
        process.arguments = ["-I", Bundle.main.path(forResource: "brain", ofType: "py") ?? "", folder.appending(path: model).path]
        process.standardInput = to; process.standardOutput = from
        _ = fcntl(to.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)   // writing to a model that died must not end the app
        do { try process.run(); try send(["apps": apps]) } catch { NSLog("Meka Mode: %@ did not start: %@", model, "\(error)") }
    }
    var running: Bool { process.isRunning }
    func stop() { if running { process.terminate() } }

    /// `as` says what it is: a sentence that was "said", or a "screen" to pick a move on.
    func ask(_ words: String, as kind: String = "said") async throws -> (answer: String, sure: Double) {
        try await withCheckedThrowingContinuation { done in queue.async { done.resume(with: Result { try self.exchange([kind: words]) }) } }
    }
    private func exchange(_ question: [String: String]) throws -> (answer: String, sure: Double) {
        guard running else { throw CocoaError(.executableLoad) }
        try send(question)
        var got = Data(), some = [UInt8](repeating: 0, count: 4096)
        while got.last != 10 {
            let end = from.fileHandleForReading.fileDescriptor
            var p = pollfd(fd: end, events: Int16(POLLIN), revents: 0)
            guard poll(&p, 1, 20_000) > 0, case let n = read(end, &some, some.count), n > 0 else { stop(); throw CocoaError(.fileReadUnknown) }   // stuck or gone: the next command starts a new one
            got.append(contentsOf: some[..<n])
        }
        let r = try JSONDecoder().decode(Reply.self, from: got)
        return (r.answer, r.sure)
    }
    private func send(_ o: [String: Any]) throws { try to.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: o) + [10]) }
}
