import CoreGraphics
import Foundation

/// Slides between desktops and full-screen apps by imitating the trackpad swipe, so the screen follows the hand.
/// shortcut: macOS has no public way to do this. The event layout was worked out by others (github.com/jurplel/InstantSpaceSwitcher)
/// for macOS 27; if an update breaks it, press Control-arrow at the end of the drag instead.
final class Desktops {
    private var from: (index: Int, count: Int)?, offset = 0.0

    /// Which desktop is in front on the main display, counted from the left.
    static func now() -> (index: Int, count: Int)? {
        typealias Connection = @convention(c) () -> Int32
        typealias Copy = @convention(c) (Int32) -> Unmanaged<CFArray>?
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW), let c = dlsym(lib, "SLSMainConnectionID"), let s = dlsym(lib, "SLSCopyManagedDisplaySpaces"),
              let d = (unsafeBitCast(s, to: Copy.self)(unsafeBitCast(c, to: Connection.self)())?.takeRetainedValue() as? [[String: Any]])?.first,
              let all = d["Spaces"] as? [[String: Any]], let id = (d["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int,
              let i = all.firstIndex(where: { $0["ManagedSpaceID"] as? Int == id }) else { return nil }
        return (i, all.count)
    }

    /// `to` is how far the screen has been dragged, in screens; positive is right, which shows the desktop on the left.
    /// Never goes past the first or last one: on macOS 27 that can leave the Dock stuck on a black screen.
    func drag(_ to: Double) {
        if from == nil { from = Self.now(); offset = 0; if from != nil { post(1, 0, 0) } }
        guard let f = from else { return }
        offset = min(f.index > 0 ? 1 : 0, max(f.index < f.count - 1 ? -1 : 0, to))
        post(2, offset, 0)
    }
    /// Lets go: on to the next desktop after half a screen or a flick, otherwise back. True if it moves on.
    @discardableResult func drop(_ speed: Double) -> Bool {
        guard from != nil else { return false }
        from = nil
        let on = abs(offset) > 0.08 && (abs(speed) > 1 ? speed * offset > 0 : abs(offset) > 0.5)
        post(on ? 4 : 8, offset, on ? (offset > 0 ? 1 : -1) * 20 : 0)
        return on
    }

    private func post(_ phase: Int, _ progress: Double, _ speed: Double) {
        guard let e = CGEvent(source: nil), let mate = CGEvent(source: nil) else { return }
        func set(_ field: UInt32, _ v: Double) { if let f = CGEventField(rawValue: field) { e.setDoubleValueField(f, value: v) } }
        for (f, v) in [(55, 30), (110, 23), (132, Double(phase)), (134, Double(phase)), (123, 1), (138, 3), (125, 0.1), (124, progress), (129, speed), (169, Double(mach_absolute_time()))] as [(UInt32, Double)] { set(f, v) }
        mate.setDoubleValueField(CGEventField(rawValue: 55)!, value: 29)
        // macOS 27 only listens if the raw trackpad reading is attached too.
        guard var d = e.data as Data?, d.prefix(4) == Data([0, 0, 0, 2]) else { return }
        var raw = Data()
        func add<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { raw.append(contentsOf: $0) } }
        func fixed(_ v: Double) { add(Int32(v * 65536)) }
        let moving = speed != 0 || phase == 4
        add(mach_absolute_time()); add(UInt64(0)); add(UInt32(0)); add(UInt32(0)); add(UInt32(moving ? 2 : 1))
        add(UInt32(40)); add(UInt32(23)); add(UInt32(phase) << 24); add(UInt32(0)); fixed(0.1); fixed(0); fixed(0); add(UInt32(0)); add(UInt16(1)); add(UInt16(3)); fixed(progress)
        if moving { add(UInt32(28)); add(UInt32(9)); add(UInt32(0)); add(UInt32(1)); fixed(speed); fixed(0); fixed(0) }
        for v in [UInt16(raw.count), 4205] { withUnsafeBytes(of: v.bigEndian) { d.append(contentsOf: $0) } }
        CGEvent(withDataAllocator: nil, data: (d + raw) as CFData)?.post(tap: .cgSessionEventTap)
        mate.post(tap: .cgSessionEventTap)
    }
}
