import Foundation
import AVFoundation
import CoreMotion
import UIKit
import SwiftUI

enum CameraCaptureFormat: String, CaseIterable, Identifiable {
    case heif = "HEIF"
    case jpeg = "JPEG"
    case raw = "RAW"

    var id: String { rawValue }
}

enum CameraFlashOption: String, CaseIterable, Identifiable {
    case auto = "Tự động"
    case on = "Bật"
    case off = "Tắt"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .auto: return "bolt.badge.a.fill"
        case .on: return "bolt.fill"
        case .off: return "bolt.slash.fill"
        }
    }

    var avMode: AVCaptureDevice.FlashMode {
        switch self {
        case .auto: return .auto
        case .on: return .on
        case .off: return .off
        }
    }
}

struct CameraLensOption: Identifiable, Hashable {
    let id: String
    let label: String
    let deviceType: AVCaptureDevice.DeviceType
    let position: AVCaptureDevice.Position
}

private final class LiveFrameBridge: @unchecked Sendable {
    let lock = NSLock()
    var isProcessingFrame: Bool = false
    var frameCounter: Int = 0
    var activeLivePresetFormula: ColorFormula? = nil
    var activeShowZebra: Bool = false
    var activeShowPeaking: Bool = false
    var activeShowHistogram: Bool = false
    var activeIsFront: Bool = false
    var capturingLongExp: Bool = false
    var longExpTargetFrames: Int = 0
    var longExpBuffers: [CVPixelBuffer] = []
}

@MainActor
final class CameraService: NSObject, ObservableObject {
    // Session & Authorization
    let session = AVCaptureSession()
    @Published private(set) var authorizationStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var isSessionRunning: Bool = false
    @Published private(set) var hardwareNotice: String? = nil

    // Hardware Lenses, Seamless Multi-Lens Zoom & Capabilities (Real — never faked)
    @Published private(set) var availableBackLenses: [CameraLensOption] = []
    @Published private(set) var activeLensID: String = ""
    @Published private(set) var isFrontCamera: Bool = false
    @Published private(set) var supportsFlash: Bool = false
    @Published private(set) var supportsManualFocus: Bool = false
    @Published private(set) var supportsManualExposure: Bool = false
    @Published private(set) var supportsManualWhiteBalance: Bool = false
    @Published private(set) var supportedFormats: [CameraCaptureFormat] = [.jpeg]

    // Seamless Rotary Zoom State
    @Published private(set) var currentDisplayZoom: CGFloat = 1.0
    @Published private(set) var minDisplayZoom: CGFloat = 1.0
    @Published private(set) var maxDisplayZoom: CGFloat = 5.0
    @Published private(set) var quickZoomStops: [CGFloat] = [1.0, 2.0]
    private var wideHardwareZoomFactor: CGFloat = 1.0 // 2.0 on ultra-wide virtual devices, 1.0 on single wide

    // Hardware Ranges
    @Published private(set) var minISO: Float = 50
    @Published private(set) var maxISO: Float = 800
    @Published private(set) var minShutterSeconds: Double = 1.0 / 2000.0
    @Published private(set) var maxShutterSeconds: Double = 0.5
    @Published private(set) var minEV: Float = -2.0
    @Published private(set) var maxEV: Float = 2.0

    // Real Live Readout
    @Published private(set) var liveISO: Float = 0
    @Published private(set) var liveShutterSeconds: Double = 0
    @Published private(set) var liveEV: Float = 0

    // Live Pro Overlays (Live LUT Filter, Live Histogram, Focus Peaking, Zebra, Long Exposure)
    @Published var liveFilterPreset: ColorPreset? = nil
    @Published var showLiveHistogram: Bool = false
    @Published var showFocusPeaking: Bool = false
    @Published var showZebraStripes: Bool = false
    @Published var longExposureSeconds: Int = 0 // 0 = Tắt, 2 = 2 giây, 4 = 4 giây
    @Published private(set) var isRecordingLongExposure: Bool = false
    @Published private(set) var longExposureProgress: Double = 0.0
    @Published private(set) var liveProcessedFrame: UIImage? = nil
    @Published private(set) var liveHistogram: RGBHistogramData = .empty

    // User Manual Controls
    @Published var isManualExposureEnabled: Bool = false
    @Published var manualISO: Float = 100
    @Published var manualShutterSeconds: Double = 1.0 / 120.0
    @Published var evBias: Float = 0.0

    @Published var isManualFocusEnabled: Bool = false
    @Published var manualFocusPosition: Float = 0.5

    @Published var isManualWhiteBalanceEnabled: Bool = false
    @Published var whiteBalanceKelvin: Float = 5500
    @Published var whiteBalanceTint: Float = 0

    @Published var isAEAFlocked: Bool = false
    @Published var focusIndicatorPoint: CGPoint? = nil

    @Published var flashOption: CameraFlashOption = .auto
    @Published var captureFormat: CameraCaptureFormat = .heif
    @Published var countdownSeconds: Int = 0
    @Published var scheduledDelayMinutes: Int = 0
    @Published var isBurstModeEnabled: Bool = false

    // Capture Status
    @Published private(set) var isCountingDown: Bool = false
    @Published private(set) var remainingCountdown: Int = 0
    @Published private(set) var isCapturing: Bool = false
    @Published private(set) var lastCapturedImage: UIImage? = nil
    @Published private(set) var lastCapturedData: Data? = nil
    @Published var captureFeedback: String? = nil

    // Horizon Level (CoreMotion)
    @Published private(set) var horizonRollRadians: Double = 0.0

    // Private queues & capture plumbing
    private let sessionQueue = DispatchQueue(label: "com.camid.camera.session")
    private let videoOutputQueue = DispatchQueue(label: "com.camid.camera.videooutput", qos: .userInitiated)
    private let photoOutput = AVCapturePhotoOutput()
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private var currentInput: AVCaptureDeviceInput?
    private var currentDevice: AVCaptureDevice?
    private var telemetryTimer: Timer?
    private var countdownTimer: Timer?
    private var burstRemaining: Int = 0
    private let motionManager = CMMotionManager()
    private weak var photoLibrary: PhotoLibraryService?

    // Thread-safe bridge state for video frame callback
    private nonisolated let frameBridge = LiveFrameBridge()

    var needsLiveProcessedOverlay: Bool {
        liveFilterPreset != nil || showZebraStripes || showFocusPeaking
    }

    func bind(photoLibrary: PhotoLibraryService) {
        self.photoLibrary = photoLibrary
    }

    func syncLiveOverlaySettings() {
        frameBridge.lock.lock()
        frameBridge.activeLivePresetFormula = liveFilterPreset?.formula
        frameBridge.activeShowZebra = showZebraStripes
        frameBridge.activeShowPeaking = showFocusPeaking
        frameBridge.activeShowHistogram = showLiveHistogram
        frameBridge.activeIsFront = isFrontCamera
        frameBridge.lock.unlock()

        if !needsLiveProcessedOverlay {
            liveProcessedFrame = nil
        }
    }

    // MARK: - Lifecycle & Permissions

    func checkPermissionAndStart() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        authorizationStatus = status

        switch status {
        case .authorized:
            configureAndStartSession()
            startMotionUpdates()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    self?.authorizationStatus = granted ? .authorized : .denied
                    if granted {
                        self?.configureAndStartSession()
                        self?.startMotionUpdates()
                    }
                }
            }
        default:
            hardwareNotice = "CamID chưa có quyền truy cập máy ảnh. Vui lòng bật trong Cài đặt iPhone."
        }
    }

    func stopSession() {
        telemetryTimer?.invalidate()
        telemetryTimer = nil
        countdownTimer?.invalidate()
        countdownTimer = nil
        motionManager.stopDeviceMotionUpdates()

        let capSession = session
        sessionQueue.async {
            if capSession.isRunning {
                capSession.stopRunning()
            }
            Task { @MainActor [weak self] in
                self?.isSessionRunning = false
            }
        }
    }

    private func startMotionUpdates() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 0.08
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let gravity = motion?.gravity else { return }
            self?.horizonRollRadians = atan2(gravity.x, -gravity.y)
        }
    }

    // MARK: - Hardware Discovery & Seamless Virtual Multi-Camera Configuration

    private func bestBackCameraDevice() -> AVCaptureDevice? {
        // Prefer Apple multi-lens virtual device so rotary Zoom Dial smoothly glides across 0.5x -> 1x -> 2x -> 3x/5x!
        let preferred: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera,
            .builtInWideAngleCamera
        ]
        for type in preferred {
            if let dev = AVCaptureDevice.default(type, for: .video, position: .back) {
                return dev
            }
        }
        return AVCaptureDevice.default(for: .video)
    }

    private func discoverBackLenses() -> [CameraLensOption] {
        let types: [(AVCaptureDevice.DeviceType, String)] = [
            (.builtInUltraWideCamera, "0.5×"),
            (.builtInWideAngleCamera, "1×"),
            (.builtInTelephotoCamera, "Tele")
        ]
        var found: [CameraLensOption] = []
        for (type, label) in types {
            if let dev = AVCaptureDevice.default(type, for: .video, position: .back) {
                found.append(CameraLensOption(id: dev.uniqueID, label: label, deviceType: type, position: .back))
            }
        }
        return found
    }

    private func configureAndStartSession() {
        availableBackLenses = discoverBackLenses()
        if let multi = bestBackCameraDevice() {
            configureDevice(device: multi, position: .back)
        }
    }

    private func configureDevice(device: AVCaptureDevice, position: AVCaptureDevice.Position) {
        let capSession = session
        let pOutput = photoOutput
        let vOutput = videoDataOutput

        sessionQueue.async { [weak self] in
            guard let self else { return }
            capSession.beginConfiguration()
            capSession.sessionPreset = .photo

            if let existing = self.currentInput {
                capSession.removeInput(existing)
            }

            do {
                let input = try AVCaptureDeviceInput(device: device)
                if capSession.canAddInput(input) {
                    capSession.addInput(input)
                    self.currentInput = input
                    self.currentDevice = device
                }
                if !capSession.outputs.contains(pOutput) && capSession.canAddOutput(pOutput) {
                    capSession.addOutput(pOutput)
                    pOutput.maxPhotoQualityPrioritization = .quality
                }
                if !capSession.outputs.contains(vOutput) {
                    vOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                    vOutput.alwaysDiscardsLateVideoFrames = true
                    vOutput.setSampleBufferDelegate(self, queue: self.videoOutputQueue)
                    if capSession.canAddOutput(vOutput) {
                        capSession.addOutput(vOutput)
                    }
                }
            } catch {
                capSession.commitConfiguration()
                Task { @MainActor in
                    self.hardwareNotice = "Không thể khởi tạo máy ảnh: \(error.localizedDescription)"
                }
                return
            }

            // Compute seamless multi-lens zoom mapping (0.5x UltraWide if constituent includes it)
            let hasUltraWide = device.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
            let wideFactor: CGFloat = (hasUltraWide && !device.virtualDeviceSwitchOverVideoZoomFactors.isEmpty)
                ? CGFloat(device.virtualDeviceSwitchOverVideoZoomFactors[0].doubleValue)
                : 1.0

            // Start cleanly at 1.0x Wide lens
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = max(device.minAvailableVideoZoomFactor, min(device.maxAvailableVideoZoomFactor, wideFactor))
                device.unlockForConfiguration()
            } catch {}

            capSession.commitConfiguration()

            if !capSession.isRunning {
                capSession.startRunning()
            }

            let format = device.activeFormat
            let hasFlash = device.hasFlash
            let manualFocusOK = device.isLockingFocusWithCustomLensPositionSupported
            let manualExpOK = device.isExposureModeSupported(.custom)
            let manualWBOK = device.isLockingWhiteBalanceWithCustomDeviceGainsSupported
            let minIso = format.minISO
            let maxIso = format.maxISO
            let minDur = max(1.0 / 8000.0, CMTimeGetSeconds(format.minExposureDuration))
            let maxDur = min(1.0, CMTimeGetSeconds(format.maxExposureDuration))
            let minBias = device.minExposureTargetBias
            let maxBias = device.maxExposureTargetBias
            let uniqueID = device.uniqueID
            let isFront = (position == .front)

            let minDisp = max(0.5, device.minAvailableVideoZoomFactor / wideFactor)
            let maxDisp = min(12.0, device.maxAvailableVideoZoomFactor / wideFactor)

            var stops: [CGFloat] = []
            if minDisp <= 0.55 { stops.append(0.5) }
            stops.append(1.0)
            if maxDisp >= 2.0 { stops.append(2.0) }
            if maxDisp >= 3.0 && device.constituentDevices.contains(where: { $0.deviceType == .builtInTelephotoCamera }) {
                stops.append(3.0)
            } else if maxDisp >= 5.0 {
                stops.append(5.0)
            }

            var formats: [CameraCaptureFormat] = []
            if pOutput.availablePhotoCodecTypes.contains(.hevc) { formats.append(.heif) }
            if pOutput.availablePhotoCodecTypes.contains(.jpeg) { formats.append(.jpeg) }
            if !pOutput.availableRawPhotoPixelFormatTypes.isEmpty { formats.append(.raw) }
            if formats.isEmpty { formats = [.jpeg] }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSessionRunning = true
                self.hardwareNotice = nil
                self.activeLensID = uniqueID
                self.isFrontCamera = isFront
                self.wideHardwareZoomFactor = wideFactor
                self.minDisplayZoom = minDisp
                self.maxDisplayZoom = max(minDisp + 0.5, maxDisp)
                self.currentDisplayZoom = 1.0
                self.quickZoomStops = stops
                self.supportsFlash = hasFlash
                self.supportsManualFocus = manualFocusOK
                self.supportsManualExposure = manualExpOK
                self.supportsManualWhiteBalance = manualWBOK
                self.minISO = minIso
                self.maxISO = maxIso
                self.minShutterSeconds = minDur
                self.maxShutterSeconds = maxDur
                self.minEV = minBias
                self.maxEV = maxBias
                self.supportedFormats = formats
                if !formats.contains(self.captureFormat) {
                    self.captureFormat = formats[0]
                }
                self.isManualExposureEnabled = false
                self.isManualFocusEnabled = false
                self.isManualWhiteBalanceEnabled = false
                self.isAEAFlocked = false
                self.evBias = 0
                self.syncLiveOverlaySettings()
                self.startTelemetryPolling()
            }
        }
    }

    // MARK: - Smooth Hardware Rotary Zoom

    func setDisplayZoom(_ displayFactor: CGFloat) {
        let clampedDisplay = max(minDisplayZoom, min(maxDisplayZoom, displayFactor))
        currentDisplayZoom = clampedDisplay
        guard let device = currentDevice else { return }
        let hwFactor = max(
            device.minAvailableVideoZoomFactor,
            min(device.maxAvailableVideoZoomFactor, clampedDisplay * wideHardwareZoomFactor)
        )
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = hwFactor
                device.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: - Live Telemetry

    private func startTelemetryPolling() {
        telemetryTimer?.invalidate()
        telemetryTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let dev = self.currentDevice else { return }
                self.liveISO = dev.iso
                self.liveShutterSeconds = CMTimeGetSeconds(dev.exposureDuration)
                self.liveEV = dev.exposureTargetBias
                if !self.isManualExposureEnabled {
                    self.manualISO = dev.iso
                    self.manualShutterSeconds = max(self.minShutterSeconds, min(self.maxShutterSeconds, CMTimeGetSeconds(dev.exposureDuration)))
                }
                if !self.isManualFocusEnabled {
                    self.manualFocusPosition = dev.lensPosition
                }
            }
        }
    }

    var formattedLiveShutter: String {
        formatShutter(liveShutterSeconds)
    }

    func formatShutter(_ sec: Double) -> String {
        guard sec > 0.00001 else { return "--" }
        if sec >= 0.5 { return String(format: "%.1fs", sec) }
        return "1/\(max(1, Int((1.0 / sec).rounded())))s"
    }

    // MARK: - Switching Camera

    func flipCamera() {
        if isFrontCamera {
            if let back = bestBackCameraDevice() {
                configureDevice(device: back, position: .back)
            }
        } else {
            if let front = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) {
                configureDevice(device: front, position: .front)
            }
        }
    }

    // MARK: - Manual Hardware Controls

    func applyEVBias(_ value: Float) {
        evBias = max(minEV, min(maxEV, value))
        guard let device = currentDevice else { return }
        let target = evBias
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if device.exposureMode != .continuousAutoExposure && device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.setExposureTargetBias(target, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
        isManualExposureEnabled = false
    }

    func applyManualExposure(iso: Float, shutterSeconds: Double) {
        guard supportsManualExposure, let device = currentDevice else { return }
        let clampedISO = max(minISO, min(maxISO, iso))
        let clampedDur = max(minShutterSeconds, min(maxShutterSeconds, shutterSeconds))
        manualISO = clampedISO
        manualShutterSeconds = clampedDur
        isManualExposureEnabled = true

        let cmDur = CMTimeMakeWithSeconds(clampedDur, preferredTimescale: 1_000_000)
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                device.setExposureModeCustom(duration: cmDur, iso: clampedISO, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func resetAutoExposure() {
        guard let device = currentDevice else { return }
        isManualExposureEnabled = false
        evBias = 0
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.setExposureTargetBias(0, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func applyManualFocus(_ position: Float) {
        guard supportsManualFocus, let device = currentDevice else { return }
        let clamped = max(0.0, min(1.0, position))
        manualFocusPosition = clamped
        isManualFocusEnabled = true

        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                device.setFocusModeLocked(lensPosition: clamped, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func resetAutoFocus() {
        guard let device = currentDevice else { return }
        isManualFocusEnabled = false
        isAEAFlocked = false
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func applyWhiteBalance(kelvin: Float, tint: Float) {
        guard supportsManualWhiteBalance, let device = currentDevice else { return }
        let clampedK = max(2500, min(8500, kelvin))
        let clampedT = max(-100, min(100, tint))
        whiteBalanceKelvin = clampedK
        whiteBalanceTint = clampedT
        isManualWhiteBalanceEnabled = true

        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                let vals = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: clampedK, tint: clampedT)
                var gains = device.deviceWhiteBalanceGains(for: vals)
                let maxGain = device.maxWhiteBalanceGain
                gains.redGain = max(1.0, min(maxGain, gains.redGain))
                gains.greenGain = max(1.0, min(maxGain, gains.greenGain))
                gains.blueGain = max(1.0, min(maxGain, gains.blueGain))
                device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func resetAutoWhiteBalance() {
        guard let device = currentDevice else { return }
        isManualWhiteBalanceEnabled = false
        whiteBalanceKelvin = 5500
        whiteBalanceTint = 0
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = .continuousAutoWhiteBalance
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func focusAndExpose(at devicePoint: CGPoint, viewPoint: CGPoint, lock: Bool) {
        guard let device = currentDevice else { return }
        focusIndicatorPoint = viewPoint
        isAEAFlocked = lock

        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = devicePoint
                    if lock && device.isFocusModeSupported(.locked) { device.focusMode = .locked }
                    else if device.isFocusModeSupported(.autoFocus) { device.focusMode = .autoFocus }
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = devicePoint
                    if lock && device.isExposureModeSupported(.locked) { device.exposureMode = .locked }
                    else if device.isExposureModeSupported(.autoExpose) { device.exposureMode = .autoExpose }
                }
                device.unlockForConfiguration()
            } catch {}
        }

        if !lock {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                if self?.isAEAFlocked == false {
                    self?.focusIndicatorPoint = nil
                }
            }
        }
    }

    func toggleAEAFLock() {
        guard let device = currentDevice else { return }
        let newLock = !isAEAFlocked
        isAEAFlocked = newLock
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if newLock {
                    if device.isFocusModeSupported(.locked) { device.focusMode = .locked }
                    if device.isExposureModeSupported(.locked) { device.exposureMode = .locked }
                } else {
                    if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                    if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: - Shutter Trigger (Standard / Countdown / Scheduled / Burst / Long Exposure)

    func triggerShutter() {
        if isCountingDown {
            cancelCountdown()
            return
        }
        if isRecordingLongExposure { return }

        let totalWait = countdownSeconds + (scheduledDelayMinutes * 60)
        if totalWait > 0 {
            startCountdown(seconds: totalWait)
        } else {
            beginActualCapture()
        }
    }

    private func beginActualCapture() {
        if longExposureSeconds > 0 {
            startHandheldLongExposure(seconds: longExposureSeconds)
        } else {
            executeCapture(burstCount: isBurstModeEnabled ? 5 : 1)
        }
    }

    private func startHandheldLongExposure(seconds: Int) {
        guard isSessionRunning else { return }
        isRecordingLongExposure = true
        longExposureProgress = 0.0
        captureFeedback = "Giữ vững tay · Đang phơi sáng lâu \(seconds)s..."

        let targetFrames = max(8, seconds * 6)
        frameBridge.lock.lock()
        frameBridge.longExpBuffers = []
        frameBridge.longExpTargetFrames = targetFrames
        frameBridge.capturingLongExp = true
        frameBridge.lock.unlock()
    }

    private func finishLongExposure(buffers: [CVPixelBuffer]) {
        let front = isFrontCamera
        let presetFormula = liveFilterPreset?.formula
        let library = photoLibrary

        Task.detached(priority: .userInitiated) {
            guard var merged = ImageProcessingEngine.shared.synthesizeLongExposure(from: buffers, isFrontCamera: front) else {
                await MainActor.run { [weak self] in
                    self?.isRecordingLongExposure = false
                    self?.captureFeedback = "Không thể ghép ảnh phơi sáng lâu."
                }
                return
            }

            if let formula = presetFormula, !formula.isIdentity {
                merged = ImageProcessingEngine.shared.render(
                    sourceImage: merged,
                    formula: formula,
                    transform: .identity,
                    applyTransform: false
                )
            }

            let jpgData = merged.jpegData(compressionQuality: 0.94)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isRecordingLongExposure = false
                self.longExposureProgress = 1.0
                self.lastCapturedImage = merged
                self.lastCapturedData = jpgData
            }

            if let jpgData, let library {
                let res = await library.saveNewPhotoData(jpgData)
                await MainActor.run { [weak self] in
                    switch res {
                    case .success:
                        self?.captureFeedback = "Đã lưu ảnh Phơi sáng lâu (\(buffers.count) khung hình) vào Thư viện!"
                    case .failure(let err):
                        self?.captureFeedback = err.localizedDescription
                    }
                }
            }
        }
    }

    private func startCountdown(seconds: Int) {
        countdownTimer?.invalidate()
        isCountingDown = true
        remainingCountdown = seconds
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            Task { @MainActor [weak self] in
                guard let self else { timer.invalidate(); return }
                self.remainingCountdown -= 1
                if self.remainingCountdown <= 0 {
                    timer.invalidate()
                    self.isCountingDown = false
                    self.beginActualCapture()
                }
            }
        }
    }

    func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        isCountingDown = false
        remainingCountdown = 0
    }

    private func executeCapture(burstCount: Int) {
        guard isSessionRunning else { return }
        isCapturing = true
        burstRemaining = max(1, burstCount)
        fireSingleShot()
    }

    private func fireSingleShot() {
        let formatChoice = captureFormat
        let flashChoice = supportsFlash ? flashOption.avMode : .off
        let output = photoOutput

        sessionQueue.async { [weak self] in
            guard let self else { return }
            let settings: AVCapturePhotoSettings
            if formatChoice == .raw, let rawType = output.availableRawPhotoPixelFormatTypes.first {
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawType)
            } else if formatChoice == .heif && output.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            }
            if output.supportedFlashModes.contains(flashChoice) {
                settings.flashMode = flashChoice
            }
            settings.photoQualityPrioritization = .quality
            output.capturePhoto(with: settings, delegate: self)
        }
    }
}

// MARK: - Live Video Data Output (Live LUT, Zebra, Focus Peaking, Histogram, Long Exposure)

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let bridge = frameBridge
        bridge.lock.lock()
        let isLongExp = bridge.capturingLongExp
        let livePreset = bridge.activeLivePresetFormula
        let zebra = bridge.activeShowZebra
        let peaking = bridge.activeShowPeaking
        let showHist = bridge.activeShowHistogram
        let front = bridge.activeIsFront
        bridge.frameCounter += 1
        let fc = bridge.frameCounter

        if isLongExp {
            if fc % 3 == 0 {
                bridge.longExpBuffers.append(pixelBuffer)
                let currentCount = bridge.longExpBuffers.count
                let target = bridge.longExpTargetFrames
                if currentCount >= target {
                    let collected = bridge.longExpBuffers
                    bridge.longExpBuffers = []
                    bridge.capturingLongExp = false
                    bridge.lock.unlock()
                    Task { @MainActor [weak self] in
                        self?.finishLongExposure(buffers: collected)
                    }
                    return
                } else {
                    let progress = Double(currentCount) / Double(max(1, target))
                    bridge.lock.unlock()
                    Task { @MainActor [weak self] in
                        self?.longExposureProgress = progress
                    }
                    return
                }
            } else {
                bridge.lock.unlock()
                return
            }
        }

        let needFrameRender = (livePreset != nil || zebra || peaking)
        if !needFrameRender && !showHist {
            bridge.lock.unlock()
            return
        }
        if bridge.isProcessingFrame {
            bridge.lock.unlock()
            return
        }
        // Throttle histogram-only mode to every 6th frame to save battery
        if !needFrameRender && showHist && (fc % 6 != 0) {
            bridge.lock.unlock()
            return
        }
        bridge.isProcessingFrame = true
        bridge.lock.unlock()

        let shouldComputeHist = showHist && (fc % 5 == 0)
        let result = ImageProcessingEngine.shared.processLiveCameraFrame(
            pixelBuffer: pixelBuffer,
            isFrontCamera: front,
            livePreset: livePreset,
            showZebra: zebra,
            showFocusPeaking: peaking,
            computeHistogram: shouldComputeHist
        )

        bridge.lock.lock()
        bridge.isProcessingFrame = false
        bridge.lock.unlock()

        Task { @MainActor [weak self] in
            guard let self else { return }
            if needFrameRender, let img = result.image {
                self.liveProcessedFrame = img
            }
            if let h = result.histogram {
                self.liveHistogram = h
            }
        }
    }
}

// MARK: - Photo Capture Delegate

extension CameraService: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let rawData = photo.fileDataRepresentation()
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let error {
                self.captureFeedback = "Lỗi chụp ảnh: \(error.localizedDescription)"
                self.isCapturing = false
                return
            }

            if let rawData {
                var finalDataToSave = rawData
                let activePreset = self.liveFilterPreset

                // If user enabled a Live Preset Filter on viewfinder, bake it cleanly into the saved image!
                if let preset = activePreset {
                    let gradedData: Data? = await Task.detached(priority: .userInitiated) {
                        guard let fullUI = UIImage(data: rawData) else { return nil }
                        let rendered = ImageProcessingEngine.shared.render(
                            sourceImage: fullUI,
                            formula: preset.formula,
                            transform: .identity,
                            applyTransform: false
                        )
                        return rendered.jpegData(compressionQuality: 0.94)
                    }.value
                    if let gradedData {
                        finalDataToSave = gradedData
                    }
                }

                self.lastCapturedData = finalDataToSave
                if let img = ImageUtilities.downsample(data: finalDataToSave, maxPixelSize: 1200) {
                    self.lastCapturedImage = img
                }
                if let library = self.photoLibrary {
                    let saveRes = await library.saveNewPhotoData(finalDataToSave)
                    switch saveRes {
                    case .success:
                        if let preset = activePreset {
                            self.captureFeedback = "Đã chụp & lưu màu \(preset.name) vào Thư viện"
                        } else {
                            self.captureFeedback = self.isBurstModeEnabled
                                ? "Đã lưu ảnh chụp liên tục vào Thư viện"
                                : "Đã lưu ảnh chất lượng cao vào Thư viện"
                        }
                    case .failure(let saveErr):
                        self.captureFeedback = saveErr.localizedDescription
                    }
                }
            }

            self.burstRemaining -= 1
            if self.burstRemaining > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
                    self?.fireSingleShot()
                }
            } else {
                self.isCapturing = false
            }
        }
    }
}

// MARK: - Camera Preview UIViewRepresentable

struct CameraPreviewRepresentable: UIViewRepresentable {
    let session: AVCaptureSession
    var onTap: ((CGPoint, CGPoint) -> Void)?

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var onTapHandler: ((CGPoint, CGPoint) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            addGestureRecognizer(tap)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
            let viewPt = gesture.location(in: self)
            let devPt = previewLayer.captureDevicePointConverted(fromLayerPoint: viewPt)
            onTapHandler?(devPt, viewPt)
        }
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.backgroundColor = .black
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        v.onTapHandler = onTap
        return v
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.onTapHandler = onTap
    }
}
