import AppKit
import AVFoundation
import Metal
import MekaCore
import QuartzCore

/// Developer check: acts out a short scene in LARP mode and saves raw pictures (film.bgra, 30 a second, upside down) and sound (film.caf).
func larpFilm(_ folder: String) throws {
    NSApplication.shared.setActivationPolicy(.accessory)
    let o = Overlay(), n = o.larp.noise, w = Int(o.size.width) / 2 * 2, h = Int(o.size.height) / 2 * 2
    let gpu = MTLCreateSystemDefaultDevice()!, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared; d.allowGPUOptimizedContents = false
    let page = gpu.makeTexture(descriptor: d)!, queue = gpu.makeCommandQueue()!, r = CARenderer(mtlTexture: page, options: [kCARendererMetalCommandQueue: queue])
    o.canvas.removeFromSuperlayer(); r.layer = o.canvas; r.bounds = CGRect(x: 0, y: 0, width: w, height: h)
    // An open right hand, in hand widths.
    let palm = [(0.0, 1.0), (-0.45, 0.7), (-0.75, 0.35), (-0.95, 0.05), (-1.15, -0.2), (-0.42, 0), (-0.5, -0.55), (-0.54, -0.85), (-0.57, -1.1), (-0.12, -0.08), (-0.13, -0.7), (-0.13, -1.05), (-0.13, -1.33),
                (0.18, -0.03), (0.24, -0.6), (0.27, -0.92), (0.29, -1.18), (0.45, 0.12), (0.6, -0.3), (0.68, -0.52), (0.75, -0.73)].map { P($0.0 * 0.16, $0.1 * 0.16) }, hand = Hand(t: 0, pts: palm, conf: [Double](repeating: 1, count: 21))
    let film = URL(fileURLWithPath: folder + "/film.bgra"); FileManager.default.createFile(atPath: film.path, contents: nil)
    let out = try FileHandle(forWritingTo: film), sound = try AVAudioFile(forWriting: URL(fileURLWithPath: folder + "/film.caf"), settings: n.bus.outputFormat(forBus: 0).settings)
    n.engine.mainMixerNode.outputVolume = 0
    n.bus.installTap(onBus: 0, bufferSize: 4096, format: nil) { b, _ in try? sound.write(from: b) }
    let f = Features(hand)!, start = CACurrentMediaTime(); var bytes = [UInt8](repeating: 0, count: w * h * 4), done = Set<String>(), late = 0.0, busy = 0.0
    func at(_ t: Double, _ name: String, _ now: Double, _ go: () -> Void) { if now >= t, done.insert(name).inserted { go() } }
    o.larp.micLive = { (14.5..<16.5).contains(CACurrentMediaTime() - start) }   // as if dictating: must be silent
    o.place = { CGPoint(x: $0.x * o.size.height, y: $0.y * o.size.height) }
    for frame in 0..<(26 * 30) {
        let due = start + Double(frame) / 30; RunLoop.main.run(until: Date() + max(0.001, due - CACurrentMediaTime())); late = max(late, CACurrentMediaTime() - due)
        let t = CACurrentMediaTime() - start, W = o.size.width, H = o.size.height
        at(0.3, "on", t) { o.larping = true }
        if t < 6 { o.status("Raise an open hand to begin", heading: "Asleep"); o.track(nil, radius: 0, aim: nil); o.hand(nil, all: []) }
        else if t < 21 {
            let a = (t - 6) * 0.9, p = CGPoint(x: W * (0.5 + 0.23 * sin(a)), y: H * (0.47 + 0.17 * sin(a * 1.7))), locked = t > 11 && t < 14, c = locked ? CGPoint(x: W * 0.52, y: H * 0.45) : p
            let aim = locked ? CGPoint(x: c.x + 150 * cos(t * 2), y: c.y + 100 * sin(t * 2)) : nil, row = (0..<4).map { Target(rect: CGRect(x: c.x - 150 + Double($0) * 90, y: c.y - 20, width: 70, height: 30)) }
            if t > 17 { o.status(t < 17.1 ? "" : "Thumb up to do it,\nthumb down to cancel", heading: "Is this right?"); o.track(nil, radius: 0, aim: nil); o.ask("open Instagram and go to my DMs", ["Open Instagram", "Go to your direct messages"], up: t > 20 ? true : nil, hold: max(0, t - 20)) }
            else { o.status(locked ? "Pinch or make a fist to click" : "Make a fist to lock the zone", heading: locked ? "Aim" : "Position"); o.track(c, radius: 277, aim: aim, near: locked ? row : [], pick: locked ? row[1] : nil) }
            let there = CGPoint(x: c.x / H, y: c.y / H), live = Hand(t: t, pts: hand.pts.map { P(there.x + $0.x - f.center.x, there.y + $0.y - f.center.y) }, conf: hand.conf)
            o.hand(live, all: [live])
            at(13.4, "click", t) { o.flash(at: aim!) }
        } else { at(21, "yes", t) { o.askDone(); o.status("Opened Instagram") }; o.hand(nil, all: []); at(24, "off", t) { o.larping = false } }
        CATransaction.flush(); busy += CACurrentMediaTime() - start - t
        let clear = MTLRenderPassDescriptor(); clear.colorAttachments[0].texture = page; clear.colorAttachments[0].loadAction = .clear; clear.colorAttachments[0].storeAction = .store; clear.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        let wipe = queue.makeCommandBuffer()!; wipe.makeRenderCommandEncoder(descriptor: clear)!.endEncoding(); wipe.commit(); wipe.waitUntilCompleted()
        r.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil); r.addUpdate(r.bounds); r.render(); r.endFrame()
        let sync = queue.makeCommandBuffer()!; sync.commit(); sync.waitUntilCompleted()
        page.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0); out.write(Data(bytes))
    }
    print("saved", w, h, "latest picture", Int(late * 1000), "ms behind, drawing took", String(format: "%.2f", busy / (26 * 30) * 1000), "ms each"); exit(0)
}
