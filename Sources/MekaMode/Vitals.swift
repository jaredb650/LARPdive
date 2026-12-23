import AppKit
import IOKit

/// What this Mac is really doing, measured once a second for the screens in LARP mode.
final class Vitals: @unchecked Sendable {
    struct Now {
        var cpu = 0.0, cores: [Double] = [], gpu = 0.0, ram = 0.0, ramUsed = 0.0, ramAll = 1.0, down = 0.0, up = 0.0   // shares are 0 to 1, memory in GB, network in bytes a second
        var battery: Double?, disk = 0.0, programs = 0, load = 0.0, uptime = 0.0, hogs: [(name: String, share: Double)] = []
    }
    private var ticks: [[UInt32]] = [], net: (UInt64, UInt64)?, spent: [pid_t: UInt64] = [:], at = 0.0
    private let host = mach_host_self(), queue = DispatchQueue(label: "vitals", qos: .utility)
    private static let nanos: Double = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return Double(t.numer) / Double(t.denom) }()

    func measure(_ done: @escaping (Now) -> Void) { queue.async { [self] in let n = now(); DispatchQueue.main.async { done(n) } } }

    private func now() -> Now {
        var n = Now(); let t = CACurrentMediaTime(), secs = max(0.1, t - at), first = at == 0; at = t
        // Processor, core by core: busy time against all time since the last look.
        var count = natural_t(0), info: processor_info_array_t?, size = mach_msg_type_number_t(0)
        if host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS, let info {
            let all = (0..<Int(count)).map { c in (0..<4).map { UInt32(bitPattern: info[c * 4 + $0]) } }   // user, system, idle, nice
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), vm_size_t(Int(size) * MemoryLayout<integer_t>.stride))
            if ticks.count == all.count { n.cores = zip(all, ticks).map { a, b in let d = (0..<4).map { Double(a[$0] &- b[$0]) }, sum = d.reduce(0, +); return sum > 0 ? 1 - d[2] / sum : 0 } }
            ticks = all; n.cpu = n.cores.reduce(0, +) / Double(max(1, n.cores.count))
        }
        // Memory, counted the way Activity Monitor does.
        var vm = vm_statistics64(), words = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &vm) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(words)) { host_statistics64(host, HOST_VM_INFO64, $0, &words) } }
        let pages = Double(vm.internal_page_count) - Double(vm.purgeable_count) + Double(vm.wire_count) + Double(vm.compressor_page_count), gig = 1_073_741_824.0
        n.ramAll = Double(ProcessInfo.processInfo.physicalMemory) / gig; n.ramUsed = pages * Double(getpagesize()) / gig; n.ram = n.ramUsed / n.ramAll
        // Network: everything that went over real links.
        var list: UnsafeMutablePointer<ifaddrs>?, sum = (UInt64(0), UInt64(0))
        if getifaddrs(&list) == 0 {
            var next = list
            while let a = next?.pointee {
                next = a.ifa_next
                if a.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let d = a.ifa_data, String(cString: a.ifa_name).hasPrefix("en") { let x = d.load(as: if_data.self); sum.0 += UInt64(x.ifi_ibytes); sum.1 += UInt64(x.ifi_obytes) }
            }
            freeifaddrs(list)
        }
        if let net, sum.0 >= net.0, sum.1 >= net.1 { n.down = Double(sum.0 - net.0) / secs; n.up = Double(sum.1 - net.1) / secs }   // the counters start over at 4 GB
        net = sum
        if let g = registry("IOAccelerator")?["PerformanceStatistics"] as? [String: Any], let u = g["Device Utilization %"] as? Double { n.gpu = u / 100 }
        if let b = registry("AppleSmartBattery"), let c = b["CurrentCapacity"] as? Double, let m = b["MaxCapacity"] as? Double, m > 0 { n.battery = c / m }
        n.disk = ((try? FileManager.default.attributesOfFileSystem(forPath: "/")[.systemFreeSize] as? Double) ?? 0) / 1e9
        var load = [0.0]; getloadavg(&load, 1); n.load = load[0]; n.uptime = ProcessInfo.processInfo.systemUptime
        // Who is eating the processor.
        var pids = [pid_t](repeating: 0, count: 4096); let found = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))); n.programs = max(0, found)
        var used: [pid_t: UInt64] = [:]
        for p in pids.prefix(max(0, found)) { var i = proc_taskinfo(); if proc_pidinfo(p, PROC_PIDTASKINFO, 0, &i, Int32(MemoryLayout<proc_taskinfo>.size)) > 0 { used[p] = i.pti_total_user + i.pti_total_system } }
        if !first {
            n.hogs = used.compactMap { p, u in spent[p].flatMap { u > $0 ? (p, Double(u - $0) * Self.nanos / 1e9 / secs) : nil } }.sorted { $0.1 > $1.1 }.prefix(5).map { p, share in
                var name = [CChar](repeating: 0, count: 64); proc_name(p, &name, 64); let s = String(cString: name); return (s == "MekaMode" ? "LARPdive" : s, share)
            }
        }
        spent = used
        return n
    }
    private func registry(_ name: String) -> [String: Any]? {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(name)); guard s != 0 else { return nil }
        defer { IOObjectRelease(s) }
        var p: Unmanaged<CFMutableDictionary>?; return IORegistryEntryCreateCFProperties(s, &p, kCFAllocatorDefault, 0) == KERN_SUCCESS ? p?.takeRetainedValue() as? [String: Any] : nil
    }
    static func speed(_ b: Double) -> String { b >= 1e6 ? String(format: "%.1f MB/s", b / 1e6) : String(format: "%.0f KB/s", b / 1e3) }
}

/// A small screen with one running graph, like the ones in a task manager.
final class Graph {
    static let size = CGSize(width: 240, height: 128)
    let layer = CALayer(); var frame: CGRect?, until = 0.0   // no frame: not on show
    private let value = CATextLayer(), line = CAShapeLayer(), fill = CAShapeLayer(), move = CALayer(), top: Double?
    private var past: [Double] = []
    private static let shown = 40, step = 224.0 / 38

    /// `top` is the highest value there can be; without one the graph fits itself to what it shows.
    init(_ name: String, _ color: NSColor, top: Double?, scale: CGFloat) {
        self.top = top; layer.bounds.size = Self.size; layer.opacity = 0
        layer.backgroundColor = NSColor(srgbRed: 0.01, green: 0.04, blue: 0.09, alpha: 0.5).cgColor; layer.borderColor = color.withAlphaComponent(0.7).cgColor; layer.borderWidth = 1; layer.cornerRadius = 3
        let title = CATextLayer(); title.string = NSAttributedString(string: name, attributes: [.font: Larp.wide(9.5), .foregroundColor: color]); title.frame = CGRect(x: 8, y: 9, width: 130, height: 14)
        value.frame = CGRect(x: 90, y: 5, width: 142, height: 20); value.alignmentMode = .right
        let grid = CAShapeLayer(), g = CGMutablePath(), clip = CALayer(); clip.frame = CGRect(x: 8, y: 30, width: 224, height: 90); clip.masksToBounds = true
        for i in 0...4 { g.move(to: CGPoint(x: 0, y: Double(i) * 22.5)); g.addLine(to: CGPoint(x: 224, y: Double(i) * 22.5)) }
        for i in 0...8 { g.move(to: CGPoint(x: Double(i) * 28, y: 0)); g.addLine(to: CGPoint(x: Double(i) * 28, y: 90)) }
        grid.path = g; grid.strokeColor = color.withAlphaComponent(0.2).cgColor; grid.lineWidth = 0.6
        line.fillColor = nil; line.strokeColor = color.cgColor; line.lineWidth = 1.8; line.lineJoin = .round; fill.fillColor = color.withAlphaComponent(0.22).cgColor
        [title, value].forEach { $0.contentsScale = scale }
        move.anchorPoint = .zero; [fill, line].forEach(move.addSublayer); [grid, move].forEach(clip.addSublayer); [clip, title, value].forEach(layer.addSublayer)
    }
    func add(_ v: Double, _ words: String) {
        past = Array((past + [v]).suffix(Self.shown)); value.string = NSAttributedString(string: words, attributes: [.font: Larp.mono(14, .bold), .foregroundColor: NSColor.white])
        let high = max(top ?? (past.max() ?? 1) * 1.2, 0.001), at = past.enumerated().map { i, v in CGPoint(x: 224 + Self.step - Double(past.count - 1 - i) * Self.step, y: 89 - min(1, v / high) * 84) }
        guard at.count > 1 else { return }
        let p = CGMutablePath(); p.addLines(between: at); line.path = p
        let q = p.mutableCopy()!; q.addLine(to: CGPoint(x: at.last!.x, y: 90)); q.addLine(to: CGPoint(x: at[0].x, y: 90)); q.closeSubpath(); fill.path = q
        let a = CABasicAnimation(keyPath: "position.x"); a.fromValue = 0; a.toValue = -Self.step; a.duration = 1; a.fillMode = .forwards; a.isRemovedOnCompletion = false; move.add(a, forKey: "slide")
    }
}
