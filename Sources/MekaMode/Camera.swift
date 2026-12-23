import AVFoundation
import MekaCore
import Vision

private let joints: [VNHumanHandPoseObservation.JointName] = [
    .wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip, .indexMCP, .indexPIP, .indexDIP, .indexTip,
    .middleMCP, .middlePIP, .middleDIP, .middleTip, .ringMCP, .ringPIP, .ringDIP, .ringTip,
    .littleMCP, .littlePIP, .littleDIP, .littleTip,
]

final class Reader {
    private let hands: VNDetectHumanHandPoseRequest = { let r = VNDetectHumanHandPoseRequest(); r.maximumHandCount = 4; return r }()

    func read(_ handler: VNImageRequestHandler, aspect: Double, t: Double) -> [Hand] {
        try? handler.perform([hands])
        return (hands.results ?? []).compactMap { o in
            guard let all = try? o.recognizedPoints(.all) else { return nil }
            return Hand(t: t, pts: joints.map { P((1 - Double(all[$0]?.location.x ?? 0)) * aspect, 1 - Double(all[$0]?.location.y ?? 0)) },
                        conf: joints.map { Double(all[$0]?.confidence ?? 0) })
        }
    }
}

/// The Mac's own camera. Frames are read for hand joints and dropped; none is stored or shown.
final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession(), queue = DispatchQueue(label: "meka.camera", qos: .userInteractive), reader = Reader()
    private var ready = false
    var onFrame: ((Double, [Hand]) -> Void)?

    func start(_ done: @escaping (String?) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            self.queue.async {
                let problem = ok ? self.configure() : "Allow the camera in System Settings > Privacy & Security > Camera"
                if problem == nil { self.session.startRunning() }
                DispatchQueue.main.async { done(problem) }
            }
        }
    }
    func stop() { queue.async { self.session.stopRunning() } }

    private func configure() -> String? {
        if ready { return nil }
        guard let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified),
              let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input) else { return "No built-in camera found" }
        // Center Stage would slide the picture around under the hand.
        AVCaptureDevice.centerStageControlMode = .app
        AVCaptureDevice.isCenterStageEnabled = false
        let out = AVCaptureVideoDataOutput()
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        session.addInput(input)
        if session.canAddOutput(out) { session.addOutput(out) }
        // Smallest picture of at least 720 lines, at the highest rate up to 60.
        func rate(_ f: AVCaptureDevice.Format) -> Double { min(60, f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0) }
        func size(_ f: AVCaptureDevice.Format) -> CMVideoDimensions { CMVideoFormatDescriptionGetDimensions(f.formatDescription) }
        let best = cam.formats.filter { size($0).height >= 720 && size($0).width > size($0).height }
            .max { (rate($0), -size($0).height) < (rate($1), -size($1).height) }
        if let f = best, (try? cam.lockForConfiguration()) != nil {
            cam.activeFormat = f
            if let r = f.videoSupportedFrameRateRanges.first(where: { $0.maxFrameRate >= rate(f) }) {
                let d = r.maxFrameRate <= 60 ? r.minFrameDuration : CMTime(value: 1, timescale: 60)
                cam.activeVideoMinFrameDuration = d
            }
            cam.unlockForConfiguration()
        }
        session.commitConfiguration()
        ready = true
        return nil
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buf: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let px = CMSampleBufferGetImageBuffer(buf) else { return }
        let t = CMSampleBufferGetPresentationTimeStamp(buf).seconds
        let seen = reader.read(VNImageRequestHandler(cvPixelBuffer: px), aspect: Double(CVPixelBufferGetWidth(px)) / Double(CVPixelBufferGetHeight(px)), t: t)
        DispatchQueue.main.async { self.onFrame?(t, seen) }
    }
}
