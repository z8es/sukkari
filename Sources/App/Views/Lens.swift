import AVFoundation
import SwiftUI
import UIKit

/// The back camera in a small window: open in a moment, one picture, closed again.
final class Lens: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    enum State { case starting, ready, denied, missing }
    @Published private(set) var state = State.starting
    let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "sukkari.lens")
    private var isBuilt = false
    private var done: ((UIImage?) -> Void)?

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else { DispatchQueue.main.async { self.state = .denied }; return }
            self.queue.async {
                if !self.isBuilt { self.build() }
                guard self.isBuilt else { DispatchQueue.main.async { self.state = .missing }; return }
                if !self.session.isRunning { self.session.startRunning() }
                DispatchQueue.main.async { self.state = .ready }
            }
        }
    }

    func stop() { queue.async { if self.session.isRunning { self.session.stopRunning() } } }

    private func build() {
        // The lenses that change over by themselves up close come first: a plate is often nearer than the main lens can focus.
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera], mediaType: .video, position: .back).devices
        guard let device = found.first, let input = try? AVCaptureDeviceInput(device: device) else { return }
        session.beginConfiguration()
        session.sessionPreset = .photo
        if session.canAddInput(input), session.canAddOutput(output) {
            session.addInput(input)
            session.addOutput(output)
            output.maxPhotoQualityPrioritization = .balanced
            isBuilt = true
        }
        session.commitConfiguration()
        // Those lenses begin at half; the plate should look as it does to the eye.
        if let one = device.virtualDeviceSwitchOverVideoZoomFactors.first, (try? device.lockForConfiguration()) != nil {
            device.videoZoomFactor = CGFloat(truncating: one)
            device.unlockForConfiguration()
        }
    }

    func shoot(_ done: @escaping (UIImage?) -> Void) {
        guard state == .ready, self.done == nil else { return }
        self.done = done
        queue.async {
            let s = AVCapturePhotoSettings()
            s.photoQualityPrioritization = .balanced
            self.output.capturePhoto(with: s, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap(UIImage.init(data:))
        DispatchQueue.main.async { self.done?(image); self.done = nil }
        stop()
    }
}

struct LensView: UIViewRepresentable {
    var session: AVCaptureSession
    final class Pane: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
    func makeUIView(context: Context) -> Pane {
        let v = Pane()
        v.preview.session = session
        v.preview.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ v: Pane, context: Context) {}
}

extension UIImage {
    /// Upright, no side over `side`, small enough to travel fast.
    func forTravel(_ side: CGFloat = 1120) -> Data? {
        let k = min(1, side / max(size.width, size.height)), to = CGSize(width: (size.width * k).rounded(), height: (size.height * k).rounded())
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: to, format: f).image { _ in draw(in: CGRect(origin: .zero, size: to)) }.jpegData(compressionQuality: 0.75)
    }
}
