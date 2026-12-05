import AVFoundation
import CoreImage
import ImageIO
import UIKit

final class CameraStreamer: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published var isStreaming = false
    @Published var isFrontCamera = true
    @Published var isTorchOn = false
    @Published var isHighQuality = true
    @Published var zoomFactor: CGFloat = 1.0
    @Published var maxZoomFactor: CGFloat = 5.0
    @Published var currentFps = 0
    @Published var statusMessage = "พร้อมเชื่อมต่อ"
    @Published var permissionDenied = false

    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "com.asapslive.cam.session")
    private let videoOutputQueue = DispatchQueue(label: "com.asapslive.cam.output")
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private var videoDevice: AVCaptureDevice?
    private var videoInput: AVCaptureDeviceInput?
    private let videoOutput = AVCaptureVideoDataOutput()

    private var targetURL: URL?
    private let uploadLock = NSLock()
    private var inFlightCount = 0
    private var fpsCount = 0
    private var fpsWindowStart = Date()

    private lazy var urlSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 2.5
        cfg.timeoutIntervalForResource = 3.5
        cfg.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: cfg)
    }()

    func requestPermissionAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureSession()
                    } else {
                        self?.permissionDenied = true
                        self?.statusMessage = "ไม่ได้รับอนุญาตให้ใช้กล้อง"
                    }
                }
            }
        default:
            DispatchQueue.main.async {
                self.permissionDenied = true
                self.statusMessage = "กรุณาเปิดสิทธิ์กล้องในการตั้งค่า iPhone"
            }
        }
    }

    private func configureSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = self.isHighQuality ? .hd1920x1080 : .hd1280x720

            let position: AVCaptureDevice.Position = self.isFrontCamera ? .front : .back
            if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) {
                self.videoDevice = device
                do {
                    let input = try AVCaptureDeviceInput(device: device)
                    if let existing = self.videoInput {
                        self.session.removeInput(existing)
                    }
                    if self.session.canAddInput(input) {
                        self.session.addInput(input)
                        self.videoInput = input
                    }

                    try device.lockForConfiguration()
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                    let allowedMax = min(device.activeFormat.videoMaxZoomFactor, 5.0)
                    let clampedZoom = min(max(1.0, self.zoomFactor), allowedMax)
                    device.videoZoomFactor = clampedZoom
                    device.unlockForConfiguration()

                    DispatchQueue.main.async {
                        self.maxZoomFactor = max(1.5, allowedMax)
                        self.zoomFactor = clampedZoom
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.statusMessage = "เปิดกล้องไม่สำเร็จ"
                    }
                }
            }

            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            self.videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            self.videoOutput.setSampleBufferDelegate(self, queue: self.videoOutputQueue)
            if !self.session.outputs.contains(self.videoOutput), self.session.canAddOutput(self.videoOutput) {
                self.session.addOutput(self.videoOutput)
            }

            if let conn = self.videoOutput.connection(with: .video) {
                if conn.isVideoOrientationSupported {
                    conn.videoOrientation = .portrait
                }
                if conn.isVideoMirroringSupported {
                    conn.isVideoMirrored = false
                }
            }

            self.session.commitConfiguration()
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func setZoom(_ factor: CGFloat) {
        let clamped = min(max(1.0, factor), maxZoomFactor)
        DispatchQueue.main.async {
            self.zoomFactor = clamped
        }
        sessionQueue.async { [weak self] in
            guard let self = self, let device = self.videoDevice else { return }
            let hardwareMax = min(device.activeFormat.videoMaxZoomFactor, 5.0)
            let finalZoom = min(max(1.0, clamped), hardwareMax)
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = finalZoom
                device.unlockForConfiguration()
            } catch {
            }
        }
    }

    func switchCamera() {
        isFrontCamera.toggle()
        if isFrontCamera {
            isTorchOn = false
        }
        zoomFactor = 1.0
        configureSession()
    }

    func toggleQuality() {
        isHighQuality.toggle()
        configureSession()
    }

    func toggleTorch() {
        sessionQueue.async { [weak self] in
            guard let self = self, let device = self.videoDevice, device.hasTorch else { return }
            do {
                try device.lockForConfiguration()
                let nextState = !self.isTorchOn
                device.torchMode = nextState ? .on : .off
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.isTorchOn = nextState
                }
            } catch {
            }
        }
    }

    func startStreaming(hostAndPort: String) {
        let cleaned = hostAndPort.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            statusMessage = "กรุณากรอก IP ของคอม"
            return
        }
        let fullStr = cleaned.contains(":")
            ? "http://\(cleaned)/frame"
            : "http://\(cleaned):8765/frame"

        guard let url = URL(string: fullStr) else {
            statusMessage = "รูปแบบ IP ไม่ถูกต้อง"
            return
        }

        targetURL = url
        isStreaming = true
        statusMessage = "กำลังส่งภาพไปที่คอม..."
        DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }

    func stopStreaming() {
        isStreaming = false
        targetURL = nil
        currentFps = 0
        statusMessage = "หยุดส่งภาพแล้ว"
        DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard isStreaming, let url = targetURL else { return }

        uploadLock.lock()
        if inFlightCount >= 1 {
            uploadLock.unlock()
            return
        }
        inFlightCount += 1
        uploadLock.unlock()

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            finishUpload()
            return
        }

        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let quality: CGFloat = isHighQuality ? 0.86 : 0.78

        guard let jpegData = ciContext.jpegRepresentation(
            of: ciImage,
            colorSpace: colorSpace,
            options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: quality]
        ) else {
            finishUpload()
            return
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        req.httpBody = jpegData

        let task = urlSession.dataTask(with: req) { [weak self] _, response, error in
            guard let self = self else { return }
            defer { self.finishUpload() }

            if let error = error {
                DispatchQueue.main.async {
                    if self.isStreaming {
                        self.statusMessage = "เชื่อมต่อไม่ได้: \(error.localizedDescription)"
                    }
                }
                return
            }

            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                self.fpsCount += 1
                let now = Date()
                let elapsed = now.timeIntervalSince(self.fpsWindowStart)
                if elapsed >= 1.0 {
                    let measured = Int(round(Double(self.fpsCount) / elapsed))
                    self.fpsCount = 0
                    self.fpsWindowStart = now
                    DispatchQueue.main.async {
                        if self.isStreaming {
                            self.currentFps = measured
                            self.statusMessage = "กำลังส่งภาพสด • \(measured) FPS"
                        }
                    }
                }
            }
        }
        task.resume()
    }

    private func finishUpload() {
        uploadLock.lock()
        inFlightCount = max(0, inFlightCount - 1)
        uploadLock.unlock()
    }
}
