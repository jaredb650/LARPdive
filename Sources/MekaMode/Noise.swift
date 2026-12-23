import AVFoundation

/// Beeps, boops and the lady in the computer, for LARP mode. The beeps are made here, so there are no sound files.
final class Noise: @unchecked Sendable {
    let engine = AVAudioEngine(), bus = AVAudioMixerNode()
    private let beeps = (0..<5).map { _ in AVAudioPlayerNode() }, voice = AVAudioPlayerNode(), hum = AVAudioPlayerNode()
    private let metal = AVAudioUnitDelay(), hall = AVAudioUnitReverb(), lady = AVSpeechSynthesizer()
    private static let rate = 48_000.0, format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!   // the echo and the hall only take two
    private var turn = 0, next = 0, busyUntil = 0.0
    /// Nothing may sound while the microphone is on, or it ends up in what the user dictates.
    var micLive: () -> Bool = { false }
    var speaking: Bool { CACurrentMediaTime() < busyUntil }
    /// The most film-like voice this Mac has. The first two come with Siri and may be missing.
    private static let siren = ["com.apple.siri.natural.Nora", "com.apple.ttsbundle.gryphon-neural_Nora_en-US_premium", "com.apple.voice.compact.en-US.Samantha"].lazy.compactMap(AVSpeechSynthesisVoice.init(identifier:)).first

    // MARK: making the sounds

    /// A tone that slides from one pitch to another and dies away. `buzz` 0 is a flute, 1 an alarm clock.
    private static func tone(_ from: Double, _ to: Double, _ secs: Double, buzz: Double = 0, loud: Double = 0.3) -> [Float] {
        var phase = 0.0; let n = Int(secs * rate)
        return (0..<n).map { i in
            let x = Double(i) / Double(n); phase += from * pow(to / from, x) / rate
            let s = sin(2 * .pi * phase), edge = min(1, Double(i) / 90, Double(n - i) / 200)
            return Float((s * (1 - buzz) + (s > 0 ? 1 : -1) * buzz * 0.5) * edge * (1 - x * 0.7) * loud)
        }
    }
    private static func buffer(_ s: [Float]) -> AVAudioPCMBuffer {
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count))!; b.frameLength = b.frameCapacity
        s.withUnsafeBufferPointer { for c in 0..<2 { b.floatChannelData![c].update(from: $0.baseAddress!, count: s.count) } }; return b
    }
    private static func mix(_ a: [Float], _ b: [Float]) -> [Float] { (0..<max(a.count, b.count)).map { (a.indices.contains($0) ? a[$0] : 0) + (b.indices.contains($0) ? b[$0] : 0) } }
    // Five notes per octave, so even waving about sounds like a tune.
    private let steps: [AVAudioPCMBuffer] = (0..<15).map { i in
        let half: [Double] = [0, 2, 4, 7, 9], pitch = 440 * pow(2, Double(i / 5) + half[i % 5] / 12)
        return buffer(tone(pitch, pitch, 0.05, buzz: 0.12, loud: 0.13))
    }
    private let chirps = (0..<8).map { _ in buffer((0..<Int.random(in: 4...9)).flatMap { _ in tone(.random(in: 500...2600), .random(in: 500...2600), .random(in: 0.035...0.09), buzz: 0.1, loud: 0.12) }) }
    private let pew = buffer(mix(tone(3200, 260, 0.2, buzz: 0.35, loud: 0.3), tone(170, 45, 0.28, loud: 0.55))), found = buffer(tone(880, 880, 0.07, loud: 0.22) + tone(1320, 1320, 0.07, loud: 0.22) + tone(1760, 1760, 0.12, loud: 0.22))
    private let alarm = buffer((0..<3).flatMap { _ in tone(660, 640, 0.13, buzz: 0.6, loud: 0.22) + tone(440, 430, 0.13, buzz: 0.6, loud: 0.22) })
    private let rise = buffer(mix(tone(60, 1900, 1.5, buzz: 0.25, loud: 0.3), (0..<20).flatMap { tone(300 + Double($0) * 120, 340 + Double($0) * 130, 0.07, buzz: 0.2, loud: 0.12) }) + tone(140, 32, 0.9, loud: 0.8)), fall = buffer(tone(1300, 40, 1.1, buzz: 0.3, loud: 0.3))
    private let drone: AVAudioPCMBuffer = buffer((0..<Int(4 * rate)).map { i -> Float in
        let t = Double(i) / rate * 2 * .pi, low = 0.03 * sin(55 * t), mid = 0.02 * sin(110.5 * t), high = 0.012 * sin(165.25 * t)
        return Float(low + mid + high)
    })

    init() {
        ([bus, voice, hum, metal, hall] + beeps).forEach(engine.attach)
        for p in beeps + [hum] { engine.connect(p, to: bus, format: Self.format) }
        beeps.forEach { $0.volume = 0.6 }; bus.outputVolume = 0.85   // the lady goes first
        // A very short echo is what makes a voice sound like metal.
        metal.delayTime = 0.013; metal.feedback = 42; metal.wetDryMix = 34; metal.lowPassCutoff = 9000
        hall.loadFactoryPreset(.largeRoom2); hall.wetDryMix = 16
        engine.connect(voice, to: metal, format: Self.format); engine.connect(metal, to: hall, format: Self.format); engine.connect(hall, to: bus, format: Self.format)
        engine.connect(bus, to: engine.mainMixerNode, format: Self.format)
    }

    // MARK: playing them

    /// Also after headphones come or go, which stops the engine.
    private func ready() -> Bool {
        if micLive() { return false }
        if !engine.isRunning { do { try engine.start() } catch { NSLog("LARPdive: no sound: %@", "\(error)"); return false } }
        return true
    }
    private func play(_ b: AVAudioPCMBuffer) {
        guard ready() else { return }
        next = (next + 1) % beeps.count; let p = beeps[next]; p.scheduleBuffer(b, at: nil, options: .interrupts); p.play()
    }
    /// 0 is the lowest note and 1 the highest.
    func step(_ height: Double) { play(steps[min(steps.count - 1, max(0, Int(height * Double(steps.count))))]) }
    func chirp() { play(chirps.randomElement()!) }
    func click() { play(pew) }
    func hello() { play(found) }
    func warn() { play(alarm) }
    func start() { play(rise); guard engine.isRunning else { return }; hum.scheduleBuffer(drone, at: nil, options: [.loops, .interrupts]); hum.play() }
    func stop() { hush(); play(fall) }
    func off() { turn += 1; engine.stop() }
    func hush() { turn += 1; busyUntil = 0; ([voice, hum] + beeps).forEach { $0.stop() }; metal.reset(); hall.reset(); lady.stopSpeaking(at: .immediate) }   // the echo too

    /// Says it through the metal. Something urgent cuts her off; anything else waits for a better moment, which is never.
    @discardableResult func say(_ s: String, urgent: Bool = false, after: Double = 0) -> Bool {
        guard urgent || !speaking, ready() else { return false }
        if urgent { voice.stop(); lady.stopSpeaking(at: .immediate) }
        turn += 1; busyUntil = CACurrentMediaTime() + 3 + after   // until the real length is known
        let mine = turn, u = AVSpeechUtterance(string: s); u.voice = Self.siren; u.pitchMultiplier = 0.95; u.rate = 0.5
        let got = Heard(), begun = CACurrentMediaTime()
        lady.write(u) { [weak self] b in
            guard let b = b as? AVAudioPCMBuffer else { return }
            if b.frameLength > 0 { got.add(b); return }
            guard let whole = got.whole(as: Self.format) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, after - (CACurrentMediaTime() - begun))) {
                guard let self, mine == self.turn, self.ready() else { return }
                self.busyUntil = CACurrentMediaTime() + Double(whole.frameLength) / Self.rate + 0.3
                self.voice.scheduleBuffer(whole, at: nil, options: .interrupts); self.voice.play()
            }
        }
        return true
    }
    /// The pieces of one sentence, which come in on another thread.
    private final class Heard: @unchecked Sendable {
        private var parts: [AVAudioPCMBuffer] = [], done = false
        func add(_ b: AVAudioPCMBuffer) { parts.append(b) }
        func whole(as f: AVAudioFormat) -> AVAudioPCMBuffer? {
            guard !done, let first = parts.first, let c = AVAudioConverter(from: first.format, to: f) else { return nil }   // the end is sometimes told twice
            done = true
            let n = parts.reduce(0) { $0 + Double($1.frameLength) } * f.sampleRate / first.format.sampleRate
            guard let out = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n) + 4096) else { return nil }
            var i = 0
            c.convert(to: out, error: nil) { _, status in
                guard i < self.parts.count else { status.pointee = .endOfStream; return nil }
                status.pointee = .haveData; i += 1; return self.parts[i - 1]
            }
            return out.frameLength > 0 ? out : nil
        }
    }
}
