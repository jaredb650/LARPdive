import Foundation
import MekaCore

/// Writes hand joints and gestures (never pictures, app names or text) so the feel can be tuned afterwards.
final class Recorder {
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/MekaMode")
    private var file: FileHandle?
    func start() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd-HHmmss"
        let url = Self.folder.appendingPathComponent("hand-\(f.string(from: Date())).jsonl")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        file = try? FileHandle(forWritingTo: url)
    }
    func stop() { try? file?.close(); file = nil }
    private func line(_ o: [String: Any]) { if let d = try? JSONSerialization.data(withJSONObject: o) { try? file?.write(contentsOf: d + [10]) } }
    /// `p` is the hand being followed, `q` any other one in view.
    func hand(_ h: Hand, followed: Bool) {
        line(["t": Int(h.t * 1000), followed ? "p" : "q": h.pts.flatMap { [Int($0.x * 10000), Int($0.y * 10000)] }, "c": h.conf.map { Int($0 * 100) }])
    }
    func note(_ t: Double, _ s: String) { line(["t": Int(t * 1000), "e": s]) }

    /// Every hand of every camera frame.
    static func read(_ path: String) throws -> [[Hand]] {
        var frames: [[Hand]] = []
        for h in try hands(path) { if frames.last?.first?.t == h.t { frames[frames.count - 1].append(h) } else { frames.append([h]) } }
        return frames
    }
    private static func hands(_ path: String) throws -> [Hand] {
        try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").compactMap {
            guard let o = try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any], let t = o["t"] as? Int,
                  let p = (o["p"] ?? o["q"]) as? [Int], let c = o["c"] as? [Int], p.count == 42, c.count == 21 else { return nil }
            return Hand(t: Double(t) / 1000, pts: (0..<21).map { P(Double(p[$0 * 2]) / 10000, Double(p[$0 * 2 + 1]) / 10000) }, conf: c.map { Double($0) / 100 })
        }
    }
}
