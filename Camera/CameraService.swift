import Foundation
import AVFoundation
import CoreMotion
import Photos
import Vision
import UIKit
import SwiftUI

enum CameraCaptureMode: String, CaseIterable, Identifiable {
    case photo = "Ảnh"
    case video = "Video"
    var id: String { rawValue }
}

enum CameraVideoFPS: Int, CaseIterable, Identifiable {
    case fps24 = 24
    case fps30 = 30
    case fps60 = 60
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .fps24: return "24fps Điện ảnh"
        case .fps30: return "30fps"
        case .fps60: return "60fps Mượt"
        }
    }
}

enum CameraAspectMask: String, CaseIterable, Identifiable {
    case standard43 = "4:3"
    case square11 = "1:1"
    case portrait45 = "4:5"
    case wide169 = "16:9"
    case anamorphic239 = "2.39:1"

    var id: String { rawValue }

    /// Portrait ratio (width / height) for cropping captured photo
    var cropRatio: CGFloat? {
        switch self {
        case .standard43: return nil
        case .square11: return 1.0
        case .portrait45: return 4.0 / 5.0
        case .wide169: return 16.0 / 9.0
        case .anamorphic239: return 2.39
        }
    }
}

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
    var activeAIAutoBeautify: Bool = false
    var isAnalyzingAIScene: Bool = false
    var lastAISceneTime: Date = .distantPast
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

    // Photo / Video Mode & Cinema Video Pro
    @Published var captureMode: CameraCaptureMode = .photo
    @Published var videoFPS: CameraVideoFPS = .fps24
    @Published var videoIs4K: Bool = false
    @Published private(set) var isRecordingVideo: Bool = false
    @Published private(set) var videoRecordingSeconds: Int = 0
    @Published private(set) var liveMicLevel: Float = 0.0

    // Cinema Viewfinder Aspect Mask, Anti-Shake Gyro & Clap Audio Trigger
    @Published var aspectMask: CameraAspectMask = .standard43
    @Published var antiShakeEnabled: Bool = false
    @Published private(set) var isWaitingForSteady: Bool = false
    @Published private(set) var gyroStabilityScore: Double = 1.0 // 1.0 = rock steady
    @Published var clapTriggerEnabled: Bool = false

    // AI Auto-Beautify BEFORE Shooting (Live Vision scene + auto-grade!)
    @Published var aiAutoBeautifyEnabled: Bool = false
    @Published private(set) var aiDetectedSceneLabel: String? = nil
    @Published private(set) var aiActiveBeautyFormula: ColorFormula? = nil

    // Auto-Shoot Rapid Capture + Smart Review Picker (Keep chosen, delete rest!)
    @Published var autoShootEnabled: Bool = false
    @Published var autoShootTargetCount: Int = 5     // 2...30 photos
    @Published var autoShootInterval: Double = 0.45  // seconds between shots
    @Published private(set) var isAutoShooting: Bool = false
    @Published private(set) var autoShootProgressCount: Int = 0
    @Published var autoShootReviewShots: [CapturedAutoShot] = []
    @Published var showAutoShootReview: Bool = false

    // Hardware Lenses, Seamless Multi-Lens Zoom & Capabilities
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
    private var wideHardwareZoomFactor: CGFloat = 1.0

    // Hardware Ranges & Live Readout
    @Published private(set) var minISO: Float = 50
    @Published private(set) var maxISO: Float = 800
    @Published private(set) var minShutterSeconds: Double = 1.0 / 2000.0
    @Published private(set) var maxShutterSeconds: Double = 0.5
    @Published private(set) var minEV: Float = -2.0
    @Published private(set) var maxEV: Float = 2.0
    @Published private(set) var liveISO: Float = 0
    @Published private(set) var liveShutterSeconds: Double = 0
    @Published private(set) var liveEV: Float = 0

    // Live Pro Overlays
    @Published var liveFilterPreset: ColorPreset? = nil
    @Published var showLiveHistogram: Bool = false
    @Published var showFocusPeaking: Bool = false
    @Published var showZebraStripes: Bool = false
    @Published var longExposureSeconds: Int = 0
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

    // Horizon Level
    @Published private(set) var horizonRollRadians: Double = 0.0

    // Private queues & capture plumbing
    private let sessionQueue = DispatchQueue(label: "com.camid.camera.session")
    private let videoOutputQueue = DispatchQueue(label: "com.camid.camera.videooutput", qos: .userInitiated)
    private let photoOutput = AVCapturePhotoOutput()
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private let movieFileOutput = AVCaptureMovieFileOutput()
    private var currentInput: AVCaptureDeviceInput?
    private var currentAudioInput: AVCaptureDeviceInput?
    private var currentDevice: AVCaptureDevice?
    private var telemetryTimer: Timer?
    private var countdownTimer: Timer?
    private var videoDurationTimer: Timer?
    private var burstRemaining: Int = 0
    private var autoShootBuffer: [CapturedAutoShot] = []
    private var autoShootRemaining: Int = 0
    private var antiShakeWorkItem: DispatchWorkItem? = nil
    private let motionManager = CMMotionManager()
    private var latestGyroMagnitude: Double = 0.0

    // Clap / Mic Audio Monitor
    private var audioMonitorRecorder: AVAudioRecorder?
    private var audioMonitorTimer: Timer?
    private var lastClapTriggerDate: Date = .distantPast

    private weak var photoLibrary: PhotoLibraryService?
    private nonisolated let frameBridge = LiveFrameBridge()

    var effectiveLiveFormula: ColorFormula? {
        if aiAutoBeautifyEnabled, let aiF = aiActiveBeautyFormula {
            if let manualPreset = liveFilterPreset {
                return manualPreset.formula.combined(with: aiF.scaled(by: 0.5))
            }
            return aiF
        }
        return liveFilterPreset?.formula
    }

    var needsLiveProcessedOverlay: Bool {
        effectiveLiveFormula != nil || showZebraStripes || showFocusPeaking
    }

    func bind(photoLibrary: PhotoLibraryService) {
        self.photoLibrary = photoLibrary
    }

    func syncLiveOverlaySettings() {
        frameBridge.lock.lock()
        frameBridge.activeLivePresetFormula = effectiveLiveFormula
        frameBridge.activeShowZebra = showZebraStripes
        frameBridge.activeShowPeaking = showFocusPeaking
        frameBridge.activeShowHistogram = showLiveHistogram
        frameBridge.activeIsFront = isFrontCamera
        frameBridge.activeAIAutoBeautify = aiAutoBeautifyEnabled
        frameBridge.lock.unlock()

        if !aiAutoBeautifyEnabled {
            aiDetectedSceneLabel = nil
            aiActiveBeautyFormula = nil
        }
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
        telemetryTimer?.invalidate(); telemetryTimer = nil
        countdownTimer?.invalidate(); countdownTimer = nil
        videoDurationTimer?.invalidate(); videoDurationTimer = nil
        stopAudioMonitor()
        motionManager.stopDeviceMotionUpdates()

        let capSession = session
        sessionQueue.async {
            if capSession.isRunning { capSession.stopRunning() }
            Task { @MainActor [weak self] in
                self?.isSessionRunning = false
            }
        }
    }

    private func startMotionUpdates() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 0.06
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.horizonRollRadians = atan2(motion.gravity.x, -motion.gravity.y)
            let rr = motion.rotationRate
            let mag = sqrt(rr.x * rr.x + rr.y * rr.y + rr.z * rr.z)
            self.latestGyroMagnitude = mag
            self.gyroStabilityScore = max(0.0, min(1.0, 1.0 - mag / 0.8))

            // If waiting for steady moment in Anti-Shake mode and hand is now steady -> fire immediately!
            if self.isWaitingForSteady && mag < 0.14 {
                self.antiShakeWorkItem?.cancel()
                self.antiShakeWorkItem = nil
                self.isWaitingForSteady = false
                self.executePhotoPipelineNow()
            }
        }
    }

    // MARK: - Clap / Voice Audio Trigger & Live Mic Meter

    func updateAudioMonitorState() {
        if clapTriggerEnabled || captureMode == .video {
            startAudioMonitorIfPermitted()
        } else {
            stopAudioMonitor()
        }
    }

    private func startAudioMonitorIfPermitted() {
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor [weak self] in
                    if granted { self?.beginAudioMetering() }
                }
            }
        } else if micStatus == .authorized {
            beginAudioMetering()
        }
    }

    private func beginAudioMetering() {
        if audioMonitorRecorder?.isRecording == true { return }
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
            try audioSession.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("camid_meter_tmp.caf")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatAppleIMA4),
                AVSampleRateKey: 16000.0,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.min.rawValue
            ]
            let rec = try AVAudioRecorder(url: url, settings: settings)
            rec.isMeteringEnabled = true
            rec.record()
            audioMonitorRecorder = rec

            audioMonitorTimer?.invalidate()
            audioMonitorTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let r = self.audioMonitorRecorder, r.isRecording else { return }
                    r.updateMeters()
                    let peak = r.peakPower(forChannel: 0) // -160...0 dB
                    let normalized = max(0.0, min(1.0, (peak + 50.0) / 50.0))
                    self.liveMicLevel = normalized

                    // Clap spike detection (> -7 dB) with 2.4s cooldown
                    if self.clapTriggerEnabled && !self.isRecordingVideo && !self.isCapturing && !self.isAutoShooting {
                        if peak > -7.0 && Date().timeIntervalSince(self.lastClapTriggerDate) > 2.4 {
                            self.lastClapTriggerDate = Date()
                            self.captureFeedback = "Đã nghe tiếng vỗ tay · Tự động chụp!"
                            self.triggerShutter()
                        }
                    }
                }
            }
        } catch {}
    }

    private func stopAudioMonitor() {
        audioMonitorTimer?.invalidate()
        audioMonitorTimer = nil
        audioMonitorRecorder?.stop()
        audioMonitorRecorder = nil
        liveMicLevel = 0.0
    }

    // MARK: - Hardware Discovery & Session Configuration

    private func bestBackCameraDevice() -> AVCaptureDevice? {
        let preferred: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera,
            .builtInWideAngleCamera
        ]
        for type in preferred {
            if let dev = AVCaptureDevice.default(type, for: .video, position: .back) { return dev }
        }
        return AVCaptureDevice.default(for: .video)
    }

    private func configureAndStartSession() {
        if let multi = bestBackCameraDevice() {
            configureDevice(device: multi, position: .back)
        }
    }

    func switchCaptureMode(to mode: CameraCaptureMode) {
        guard captureMode != mode else { return }
        if isRecordingVideo { stopVideoRecording() }
        captureMode = mode
        if let dev = currentDevice {
            configureDevice(device: dev, position: isFrontCamera ? .front : .back)
        }
        updateAudioMonitorState()
    }

    func applyVideoFormatSettings() {
        guard captureMode == .video, let dev = currentDevice else { return }
        let fps = Double(videoFPS.rawValue)
        let want4K = videoIs4K
        let capSession = session

        sessionQueue.async {
            capSession.beginConfiguration()
            if want4K && capSession.canSetSessionPreset(.hd4K3840x2160) {
                capSession.sessionPreset = .hd4K3840x2160
            } else if capSession.canSetSessionPreset(.hd1920x1080) {
                capSession.sessionPreset = .hd1920x1080
            }
            capSession.commitConfiguration()

            do {
                try dev.lockForConfiguration()
                let maxSupported = dev.activeFormat.videoSupportedFrameRateRanges.map { $0.maxFrameRate }.max() ?? 30
                let clampedFPS = min(fps, maxSupported)
                let frameDur = CMTime(value: 1, timescale: CMTimeScale(clampedFPS))
                dev.activeVideoMinFrameDuration = frameDur
                dev.activeVideoMaxFrameDuration = frameDur
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    private func configureDevice(device: AVCaptureDevice, position: AVCaptureDevice.Position) {
        let capSession = session
        let pOutput = photoOutput
        let vOutput = videoDataOutput
        let mOutput = movieFileOutput
        let mode = captureMode
        let want4K = videoIs4K

        sessionQueue.async { [weak self] in
            guard let self else { return }
            capSession.beginConfiguration()
            if mode == .video {
                if want4K && capSession.canSetSessionPreset(.hd4K3840x2160) {
                    capSession.sessionPreset = .hd4K3840x2160
                } else if capSession.canSetSessionPreset(.hd1920x1080) {
                    capSession.sessionPreset = .hd1920x1080
                } else {
                    capSession.sessionPreset = .high
                }
            } else {
                capSession.sessionPreset = .photo
            }

            if let existing = self.currentInput { capSession.removeInput(existing) }

            do {
                let input = try AVCaptureDeviceInput(device: device)
                if capSession.canAddInput(input) {
                    capSession.addInput(input)
                    self.currentInput = input
                    self.currentDevice = device
                }

                // Audio input for Video mode
                if mode == .video && self.currentAudioInput == nil,
                   AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
                   let mic = AVCaptureDevice.default(for: .audio),
                   let micInput = try? AVCaptureDeviceInput(device: mic),
                   capSession.canAddInput(micInput) {
                    capSession.addInput(micInput)
                    self.currentAudioInput = micInput
                }

                if !capSession.outputs.contains(pOutput) && capSession.canAddOutput(pOutput) {
                    capSession.addOutput(pOutput)
                    pOutput.maxPhotoQualityPrioritization = .quality
                }
                if !capSession.outputs.contains(vOutput) {
                    vOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                    vOutput.alwaysDiscardsLateVideoFrames = true
                    vOutput.setSampleBufferDelegate(self, queue: self.videoOutputQueue)
                    if capSession.canAddOutput(vOutput) { capSession.addOutput(vOutput) }
                }
                if !capSession.outputs.contains(mOutput) && capSession.canAddOutput(mOutput) {
                    capSession.addOutput(mOutput)
                }
            } catch {
                capSession.commitConfiguration()
                Task { @MainActor in self.hardwareNotice = "Không thể khởi tạo máy ảnh: \(error.localizedDescription)" }
                return
            }

            let hasUltraWide = device.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
            let wideFactor: CGFloat = (hasUltraWide && !device.virtualDeviceSwitchOverVideoZoomFactors.isEmpty)
                ? CGFloat(device.virtualDeviceSwitchOverVideoZoomFactors[0].doubleValue)
                : 1.0

            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = max(device.minAvailableVideoZoomFactor, min(device.maxAvailableVideoZoomFactor, wideFactor))
                device.unlockForConfiguration()
            } catch {}

            capSession.commitConfiguration()

            if !capSession.isRunning { capSession.startRunning() }

            let format = device.activeFormat
            let hasFlash = device.hasFlash
            let manualFocusOK = device.isLockingFocusWithCustomLensPositionSupported
            let manualExpOK = device.isExposureModeSupported(.custom)
            let manualWBOK = device.isLockingWhiteBalanceWithCustomDeviceGainsSupported
            let minIso = format.minISO, maxIso = format.maxISO
            let minDur = max(1.0 / 8000.0, CMTimeGetSeconds(format.minExposureDuration))
            let maxDur = min(1.0, CMTimeGetSeconds(format.maxExposureDuration))
            let minBias = device.minExposureTargetBias, maxBias = device.maxExposureTargetBias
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
                self.minISO = minIso; self.maxISO = maxIso
                self.minShutterSeconds = minDur; self.maxShutterSeconds = maxDur
                self.minEV = minBias; self.maxEV = maxBias
                self.supportedFormats = formats
                if !formats.contains(self.captureFormat) { self.captureFormat = formats[0] }
                self.syncLiveOverlaySettings()
                self.startTelemetryPolling()
                if mode == .video { self.applyVideoFormatSettings() }
            }
        }
    }

    // MARK: - Smooth Hardware Rotary Zoom

    func setDisplayZoom(_ displayFactor: CGFloat) {
        let clampedDisplay = max(minDisplayZoom, min(maxDisplayZoom, displayFactor))
        currentDisplayZoom = clampedDisplay
        guard let device = currentDevice else { return }
        let hwFactor = max(device.minAvailableVideoZoomFactor, min(device.maxAvailableVideoZoomFactor, clampedDisplay * wideHardwareZoomFactor))
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = hwFactor
                device.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: - Telemetry & Manual Hardware Controls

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
                if !self.isManualFocusEnabled { self.manualFocusPosition = dev.lensPosition }
            }
        }
    }

    var formattedLiveShutter: String { formatShutter(liveShutterSeconds) }
    func formatShutter(_ sec: Double) -> String {
        guard sec > 0.00001 else { return "--" }
        if sec >= 0.5 { return String(format: "%.1fs", sec) }
        return "1/\(max(1, Int((1.0 / sec).rounded())))s"
    }

    var formattedVideoDuration: String {
        String(format: "%02d:%02d", videoRecordingSeconds / 60, videoRecordingSeconds % 60)
    }

    func flipCamera() {
        if isRecordingVideo { return }
        if isFrontCamera {
            if let back = bestBackCameraDevice() { configureDevice(device: back, position: .back) }
        } else if let front = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) {
            configureDevice(device: front, position: .front)
        }
    }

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
        manualISO = clampedISO; manualShutterSeconds = clampedDur; isManualExposureEnabled = true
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
        isManualExposureEnabled = false; evBias = 0
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
                device.setExposureTargetBias(0, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func applyManualFocus(_ position: Float) {
        guard supportsManualFocus, let device = currentDevice else { return }
        let clamped = max(0.0, min(1.0, position))
        manualFocusPosition = clamped; isManualFocusEnabled = true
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
        isManualFocusEnabled = false; isAEAFlocked = false
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func applyWhiteBalance(kelvin: Float, tint: Float) {
        guard supportsManualWhiteBalance, let device = currentDevice else { return }
        let clampedK = max(2500, min(8500, kelvin)), clampedT = max(-100, min(100, tint))
        whiteBalanceKelvin = clampedK; whiteBalanceTint = clampedT; isManualWhiteBalanceEnabled = true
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
        isManualWhiteBalanceEnabled = false; whiteBalanceKelvin = 5500; whiteBalanceTint = 0
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func focusAndExpose(at devicePoint: CGPoint, viewPoint: CGPoint, lock: Bool) {
        guard let device = currentDevice else { return }
        focusIndicatorPoint = viewPoint; isAEAFlocked = lock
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
                if self?.isAEAFlocked == false { self?.focusIndicatorPoint = nil }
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

    // MARK: - Main Shutter Trigger (Photo / Video / Auto-Shoot / Anti-Shake / Long Exposure)

    func triggerShutter() {
        if captureMode == .video {
            if isRecordingVideo { stopVideoRecording() } else { startVideoRecording() }
            return
        }

        if isAutoShooting {
            stopAutoShootEarly()
            return
        }
        if isCountingDown {
            cancelCountdown()
            return
        }
        if isRecordingLongExposure { return }

        let totalWait = countdownSeconds + (scheduledDelayMinutes * 60)
        if totalWait > 0 {
            startCountdown(seconds: totalWait)
        } else {
            beginActualPhotoCapture()
        }
    }

    private func beginActualPhotoCapture() {
        // Anti-Shake Smart Shutter: wait briefly for steady hand if enabled
        if antiShakeEnabled && !autoShootEnabled && longExposureSeconds == 0 && latestGyroMagnitude > 0.14 {
            isWaitingForSteady = true
            captureFeedback = "Chống rung Gyro · Giữ chắc tay..."
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isWaitingForSteady else { return }
                self.isWaitingForSteady = false
                self.executePhotoPipelineNow()
            }
            antiShakeWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
            return
        }
        executePhotoPipelineNow()
    }

    private func executePhotoPipelineNow() {
        if longExposureSeconds > 0 {
            startHandheldLongExposure(seconds: longExposureSeconds)
        } else if autoShootEnabled {
            startAutoShootSession()
        } else {
            executeCapture(burstCount: isBurstModeEnabled ? 5 : 1)
        }
    }

    // MARK: - Auto-Shoot Rapid Capture & Smart Keep/Delete Picker

    private func startAutoShootSession() {
        guard isSessionRunning else { return }
        autoShootBuffer = []
        autoShootRemaining = max(2, min(30, autoShootTargetCount))
        autoShootProgressCount = 0
        isAutoShooting = true
        isCapturing = true
        captureFeedback = "Auto Chụp: 0/\(autoShootTargetCount) ảnh..."
        fireSingleShot()
    }

    func stopAutoShootEarly() {
        guard isAutoShooting else { return }
        autoShootRemaining = 0
        isAutoShooting = false
        isCapturing = false
        if !autoShootBuffer.isEmpty {
            autoShootReviewShots = autoShootBuffer
            autoShootBuffer = []
            showAutoShootReview = true
        }
    }

    func confirmAutoShootSelection(keptShots: [CapturedAutoShot]) {
        let total = autoShootReviewShots.count
        let discarded = max(0, total - keptShots.count)
        // Immediately wipe unselected shots from memory!
        autoShootReviewShots = []

        if keptShots.isEmpty {
            captureFeedback = "Đã xóa toàn bộ \(total) ảnh không chọn."
            return
        }

        if let last = keptShots.last {
            lastCapturedData = last.imageData
            lastCapturedImage = last.thumbnail
        }

        Task {
            var saved = 0
            if let library = photoLibrary {
                for shot in keptShots {
                    if case .success = await library.saveNewPhotoData(shot.imageData) {
                        saved += 1
                    }
                }
            }
            captureFeedback = "Đã giữ \(saved) ảnh vào Thư viện & xóa \(discarded) ảnh còn lại!"
        }
    }

    func discardAllAutoShootShots() {
        let count = autoShootReviewShots.count
        autoShootReviewShots = []
        captureFeedback = "Đã xóa toàn bộ \(count) ảnh Auto Chụp."
    }

    // MARK: - Cinema Video Pro Recording

    private func startVideoRecording() {
        guard isSessionRunning, !isRecordingVideo else { return }
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("CamID_Video_\(UUID().uuidString.prefix(6)).mov")
        try? FileManager.default.removeItem(at: outURL)

        isRecordingVideo = true
        videoRecordingSeconds = 0
        captureFeedback = "Đang quay \(videoIs4K ? "4K" : "1080p") · \(videoFPS.rawValue)fps"

        videoDurationTimer?.invalidate()
        videoDurationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.videoRecordingSeconds += 1
            }
        }

        let mOut = movieFileOutput
        sessionQueue.async {
            if !mOut.isRecording {
                mOut.startRecording(to: outURL, recordingDelegate: self)
            }
        }
    }

    private func stopVideoRecording() {
        videoDurationTimer?.invalidate()
        videoDurationTimer = nil
        let mOut = movieFileOutput
        sessionQueue.async {
            if mOut.isRecording { mOut.stopRecording() }
        }
    }

    // MARK: - Long Exposure & Single/Burst Capture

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
        let formula = effectiveLiveFormula
        let maskRatio = aspectMask.cropRatio
        let library = photoLibrary

        Task.detached(priority: .userInitiated) {
            guard var merged = ImageProcessingEngine.shared.synthesizeLongExposure(from: buffers, isFrontCamera: front) else {
                await MainActor.run { [weak self] in
                    self?.isRecordingLongExposure = false
                    self?.captureFeedback = "Không thể ghép ảnh phơi sáng lâu."
                }
                return
            }
            if let r = maskRatio { merged = ImageProcessingEngine.shared.cropImage(merged, toAspectRatio: r) }
            if let f = formula, !f.isIdentity {
                merged = ImageProcessingEngine.shared.render(sourceImage: merged, formula: f, transform: .identity, applyTransform: false)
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
                    if case .success = res {
                        self?.captureFeedback = "Đã lưu ảnh Phơi sáng lâu (\(buffers.count) khung) vào Thư viện!"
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
                    self.beginActualPhotoCapture()
                }
            }
        }
    }

    func cancelCountdown() {
        countdownTimer?.invalidate(); countdownTimer = nil
        isCountingDown = false; remainingCountdown = 0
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
            if output.supportedFlashModes.contains(flashChoice) { settings.flashMode = flashChoice }
            settings.photoQualityPrioritization = .quality
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    // MARK: - Live AI Auto-Beautify Scene Detection

    private func applyDetectedLiveAIScene(label: String, presetID: String, isPortrait: Bool, isDark: Bool) {
        guard aiAutoBeautifyEnabled else { return }
        let basePreset = PresetLibrary.builtInPresets.first(where: { $0.id == presetID })
        var formula = basePreset?.formula.scaled(by: 0.72) ?? .identity
        formula.autoEnhance = true
        if isPortrait {
            formula.portraitRetouch = PortraitRetouchSettings(skinSmooth: 0.35, eyeBrighten: 0.25, rosySkin: 0.18)
        }
        if isDark {
            formula.noiseReduction = 0.28
        }
        aiDetectedSceneLabel = "AI: \(label) · \(basePreset?.name ?? "Tối ưu")"
        aiActiveBeautyFormula = formula
        syncLiveOverlaySettings()
    }
}

// MARK: - Live Video Data Output Delegate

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
        let aiEnabled = bridge.activeAIAutoBeautify
        let shouldRunAI = aiEnabled && !bridge.isAnalyzingAIScene && Date().timeIntervalSince(bridge.lastAISceneTime) > 1.25
        bridge.frameCounter += 1
        let fc = bridge.frameCounter

        if isLongExp {
            if fc % 3 == 0 {
                bridge.longExpBuffers.append(pixelBuffer)
                let cur = bridge.longExpBuffers.count
                let target = bridge.longExpTargetFrames
                if cur >= target {
                    let collected = bridge.longExpBuffers
                    bridge.longExpBuffers = []
                    bridge.capturingLongExp = false
                    bridge.lock.unlock()
                    Task { @MainActor [weak self] in self?.finishLongExposure(buffers: collected) }
                    return
                } else {
                    let prog = Double(cur) / Double(max(1, target))
                    bridge.lock.unlock()
                    Task { @MainActor [weak self] in self?.longExposureProgress = prog }
                    return
                }
            } else {
                bridge.lock.unlock()
                return
            }
        }

        if shouldRunAI {
            bridge.isAnalyzingAIScene = true
            bridge.lastAISceneTime = Date()
        }

        let needFrameRender = (livePreset != nil || zebra || peaking)
        let shouldProcessFrame = (needFrameRender || (showHist && fc % 6 == 0)) && !bridge.isProcessingFrame
        if shouldProcessFrame {
            bridge.isProcessingFrame = true
        }
        bridge.lock.unlock()

        // 1. Periodic Vision AI Auto-Beautify Scene Detection (every ~1.25s)
        if shouldRunAI {
            let faceReq = VNDetectFaceRectanglesRequest()
            let classifyReq = VNClassifyImageRequest()
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: front ? .leftMirrored : .right, options: [:])
            try? handler.perform([faceReq, classifyReq])

            let faces = faceReq.results?.count ?? 0
            let labels = (classifyReq.results ?? []).filter { $0.confidence >= 0.25 }.prefix(6).map { $0.identifier.lowercased() }.joined(separator: " ")

            // Quick luminance sample from center row
            CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
            var avgLuma = 0.5
            if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
                let w = CVPixelBufferGetWidth(pixelBuffer)
                let h = CVPixelBufferGetHeight(pixelBuffer)
                let bpr = CVPixelBufferGetBytesPerRow(pixelBuffer)
                let row = base.advanced(by: (h / 2) * bpr).assumingMemoryBound(to: UInt8.self)
                var sum = 0.0
                var samples = 0
                for x in stride(from: 0, to: w * 4, by: 32) {
                    let b = Double(row[x]), g = Double(row[x + 1]), r = Double(row[x + 2])
                    sum += (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0
                    samples += 1
                }
                if samples > 0 { avgLuma = sum / Double(samples) }
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)

            let sceneLabel: String
            let presetID: String
            let isPortrait = faces > 0 || labels.contains("portrait") || labels.contains("person")
            let isDark = avgLuma < 0.28 || labels.contains("night")

            if isPortrait {
                sceneLabel = isDark ? "Chân dung đêm" : "Chân dung"
                presetID = isDark ? "warm_portrait" : "portrait_pro"
            } else if isDark {
                sceneLabel = "Phố đêm"
                presetID = "urban_night"
            } else if labels.contains("sunset") || labels.contains("sunrise") {
                sceneLabel = "Hoàng hôn"
                presetID = "golden_hour"
            } else if labels.contains("sky") || labels.contains("ocean") || labels.contains("water") {
                sceneLabel = "Biển & Trời"
                presetID = "ocean_blue"
            } else if labels.contains("forest") || labels.contains("tree") || labels.contains("plant") || labels.contains("nature") {
                sceneLabel = "Thiên nhiên"
                presetID = "green_forest"
            } else if labels.contains("food") || labels.contains("coffee") || labels.contains("indoor") {
                sceneLabel = "Trong nhà"
                presetID = "milky_white"
            } else {
                sceneLabel = "Tối ưu sáng"
                presetID = "pure_light"
            }

            bridge.lock.lock()
            bridge.isAnalyzingAIScene = false
            bridge.lock.unlock()

            Task { @MainActor [weak self] in
                self?.applyDetectedLiveAIScene(label: sceneLabel, presetID: presetID, isPortrait: isPortrait, isDark: isDark)
            }
        }

        // 2. Live GPU Frame Rendering
        if shouldProcessFrame {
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
                if needFrameRender, let img = result.image { self.liveProcessedFrame = img }
                if let h = result.histogram { self.liveHistogram = h }
            }
        }
    }
}

// MARK: - Video Recording Delegate

extension CameraService: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isRecordingVideo = false
            self.videoDurationTimer?.invalidate()
            self.videoDurationTimer = nil

            if let error {
                self.captureFeedback = "Lỗi quay video: \(error.localizedDescription)"
                return
            }

            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: outputFileURL)
                }
                self.captureFeedback = "Đã lưu video điện ảnh (\(self.videoFPS.rawValue)fps) vào Thư viện!"
            } catch {
                self.captureFeedback = "Không thể lưu video: \(error.localizedDescription)"
            }
            try? FileManager.default.removeItem(at: outputFileURL)
        }
    }
}

// MARK: - Photo Capture Delegate (Handles Standard, Burst, AI Beautify Bake, Anamorphic Crop & Auto-Shoot Buffer!)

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
                self.isAutoShooting = false
                return
            }

            if let rawData {
                var finalData = rawData
                let liveFormula = self.effectiveLiveFormula
                let cropRatio = self.aspectMask.cropRatio

                if liveFormula != nil || cropRatio != nil {
                    let processed: Data? = await Task.detached(priority: .userInitiated) {
                        guard var fullUI = UIImage(data: rawData) else { return nil }
                        if let r = cropRatio {
                            fullUI = ImageProcessingEngine.shared.cropImage(fullUI, toAspectRatio: r)
                        }
                        if let f = liveFormula, !f.isIdentity {
                            fullUI = ImageProcessingEngine.shared.render(sourceImage: fullUI, formula: f, transform: .identity, applyTransform: false)
                        }
                        return fullUI.jpegData(compressionQuality: 0.94)
                    }.value
                    if let processed { finalData = processed }
                }

                // If in Auto-Shoot mode: hold in memory buffer until all N shots finish, THEN open Keep/Delete picker!
                if self.isAutoShooting {
                    let thumb = ImageUtilities.downsample(data: finalData, maxPixelSize: 420) ?? UIImage()
                    let shotNum = self.autoShootBuffer.count + 1
                    self.autoShootBuffer.append(CapturedAutoShot(index: shotNum, imageData: finalData, thumbnail: thumb))
                    self.autoShootProgressCount = shotNum
                    self.autoShootRemaining -= 1
                    self.captureFeedback = "Auto Chụp: \(shotNum)/\(self.autoShootTargetCount) ảnh..."

                    if self.autoShootRemaining > 0 {
                        let delay = max(0.25, self.autoShootInterval)
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                            guard let self, self.isAutoShooting else { return }
                            self.fireSingleShot()
                        }
                    } else {
                        self.isAutoShooting = false
                        self.isCapturing = false
                        self.autoShootReviewShots = self.autoShootBuffer
                        self.autoShootBuffer = []
                        self.showAutoShootReview = true
                    }
                    return
                }

                // Normal / Burst save directly to Photos
                self.lastCapturedData = finalData
                if let img = ImageUtilities.downsample(data: finalData, maxPixelSize: 1200) {
                    self.lastCapturedImage = img
                }
                if let library = self.photoLibrary {
                    let saveRes = await library.saveNewPhotoData(finalData)
                    switch saveRes {
                    case .success:
                        if self.aiAutoBeautifyEnabled, let label = self.aiDetectedSceneLabel {
                            self.captureFeedback = "Đã chụp & lưu (\(label))"
                        } else if let preset = self.liveFilterPreset {
                            self.captureFeedback = "Đã chụp & lưu màu \(preset.name)"
                        } else {
                            self.captureFeedback = self.isBurstModeEnabled ? "Đã lưu ảnh chụp liên tục" : "Đã lưu ảnh chất lượng cao vào Thư viện"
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

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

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
