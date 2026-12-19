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
    case timelapse = "Time-Lapse"
    var id: String { rawValue }
}

enum SelfieRingLightStyle: String, CaseIterable, Identifiable {
    case off = "Tắt"
    case studioWhite = "Trắng Studio"
    case warmGold = "Vàng Nắng"
    case softPink = "Hồng Dịu"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .off: return .clear
        case .studioWhite: return Color(red: 0.98, green: 0.99, blue: 1.0)
        case .warmGold: return Color(red: 1.0, green: 0.88, blue: 0.68)
        case .softPink: return Color(red: 1.0, green: 0.80, blue: 0.88)
        }
    }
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

enum PhysicalCameraOrientation: String, Equatable {
    case portrait = "Dọc"
    case landscapeLeft = "Ngang trái"
    case landscapeRight = "Ngang phải"
    case portraitUpsideDown = "Ngược"

    var isLandscape: Bool { self == .landscapeLeft || self == .landscapeRight }

    var videoRotationAngle: CGFloat {
        switch self {
        case .portrait: return 90
        case .landscapeLeft: return 0
        case .landscapeRight: return 180
        case .portraitUpsideDown: return 270
        }
    }

    var hudRotationDegrees: Double {
        switch self {
        case .portrait: return 0
        case .landscapeLeft: return 90
        case .landscapeRight: return -90
        case .portraitUpsideDown: return 180
        }
    }

    func cgOrientation(isFront: Bool) -> CGImagePropertyOrientation {
        switch self {
        case .portrait: return isFront ? .leftMirrored : .right
        case .landscapeLeft: return isFront ? .downMirrored : .up
        case .landscapeRight: return isFront ? .upMirrored : .down
        case .portraitUpsideDown: return isFront ? .rightMirrored : .left
        }
    }
}

private final class LiveFrameBridge: @unchecked Sendable {
    let lock = NSLock()
    var isProcessingFrame: Bool = false
    var frameCounter: Int = 0
    var activeLivePresetFormula: ColorFormula? = nil
    var activeShowZebra: Bool = false
    var activeShowPeaking: Bool = false
    var activeShowFalseColor: Bool = false
    var activeShowHistogram: Bool = false
    var activeIsFront: Bool = false
    var activeAIAutoBeautify: Bool = false
    var isAnalyzingAIScene: Bool = false
    var lastAISceneTime: Date = .distantPast
    var activePhysicalOrientation: PhysicalCameraOrientation = .portrait

    // Hand Gesture Shutter, 3x Focus Loupe, AI Framing Coach & Spot Meter
    var activeHandGestureShutter: Bool = false
    var isDetectingHand: Bool = false
    var lastHandCheckTime: Date = .distantPast
    var lastHandTriggerTime: Date = .distantPast
    var activeFocusLoupe: Bool = false
    var activeFramingCoach: Bool = false
    var isAnalyzingFraming: Bool = false
    var lastFramingCheckTime: Date = .distantPast
    var currentHorizonAbsRad: Double = 0.0
    var pendingSpotDevicePoint: CGPoint? = nil
    var pendingSpotViewPoint: CGPoint? = nil

    // Night Stack Pro (6-frame aligned low-light merge)
    var capturingNightStack: Bool = false
    var nightStackTargetFrames: Int = 6
    var nightStackFrames: [UIImage] = []

    // #37 Crowd Eraser (9-frame median stack removes moving people/cars)
    var capturingCrowdEraser: Bool = false
    var crowdEraserTargetFrames: Int = 9
    var crowdEraserLastTime: Date = .distantPast
    var crowdEraserFrames: [UIImage] = []

    // #38 Pre-Capture Time-Travel Ring Buffer (15 frames before shutter!)
    var activePreCapture: Bool = false
    var preCaptureLastTime: Date = .distantPast
    var preCaptureRing: [UIImage] = []

    // #29 Light Painting / Star Trails (CILightenBlendMode)
    var capturingLightPainting: Bool = false
    var lightPaintingLastTime: Date = .distantPast
    var lightPaintingFrames: [UIImage] = []

    // Long Exposure
    var capturingLongExp: Bool = false
    var longExpTargetFrames: Int = 0
    var longExpBuffers: [CVPixelBuffer] = []

    // Turbo Auto-Shoot (Direct high-speed video stream capture — custom 1..100 shots!)
    var turboAutoShooting: Bool = false
    var turboTargetCount: Int = 8
    var turboMinInterval: TimeInterval = 0.14
    var turboLastShotTime: Date = .distantPast
    var turboCapturedFrames: [UIImage] = []

    // Time-Lapse
    var recordingTimeLapse: Bool = false
    var timeLapseInterval: TimeInterval = 2.0
    var timeLapseLastFrameTime: Date = .distantPast
    var timeLapseFrames: [UIImage] = []
}

@MainActor
final class CameraService: NSObject, ObservableObject {
    // Session & Authorization
    let session = AVCaptureSession()
    @Published private(set) var authorizationStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var isSessionRunning: Bool = false
    @Published private(set) var hardwareNotice: String? = nil

    // Modes: Photo / Video / Time-Lapse
    @Published var captureMode: CameraCaptureMode = .photo
    @Published var videoFPS: CameraVideoFPS = .fps24
    @Published var videoIs4K: Bool = false
    @Published private(set) var isRecordingVideo: Bool = false
    @Published private(set) var videoRecordingSeconds: Int = 0
    @Published private(set) var liveMicLevel: Float = 0.0

    // Pack 11: Time-Lapse, HDR 3-Frame Bracketing, Soft Ring Light Selfie
    @Published var timeLapseIntervalSeconds: Int = 2 // 1, 2, 5, 10s
    @Published private(set) var isRecordingTimeLapse: Bool = false
    @Published private(set) var timeLapseFrameCount: Int = 0
    @Published var hdrBracketingEnabled: Bool = false
    @Published private(set) var supportsHDRBracketing: Bool = false
    @Published var selfieRingLight: SelfieRingLightStyle = .off
    private var savedScreenBrightness: CGFloat? = nil

    // Cinema Aspect Mask, Anti-Shake Gyro & Clap Trigger
    @Published var aspectMask: CameraAspectMask = .standard43
    @Published var antiShakeEnabled: Bool = false
    @Published private(set) var isWaitingForSteady: Bool = false
    @Published private(set) var gyroStabilityScore: Double = 1.0
    @Published var clapTriggerEnabled: Bool = false

    // AI Auto-Beautify BEFORE Shooting
    @Published var aiAutoBeautifyEnabled: Bool = false
    @Published private(set) var aiDetectedSceneLabel: String? = nil
    @Published private(set) var aiActiveBeautyFormula: ColorFormula? = nil

    // Turbo Auto-Shoot + AI Best-Shot Review Picker
    @Published var autoShootEnabled: Bool = false
    @Published var autoShootTargetCount: Int = 8
    @Published var autoShootInterval: Double = 0.14 // 0.14s Siêu tốc (~7-8 ảnh/s), 0.28s Nhanh, 0.55s Vừa
    @Published private(set) var isAutoShooting: Bool = false
    @Published private(set) var autoShootProgressCount: Int = 0
    @Published var autoShootReviewShots: [CapturedAutoShot] = []
    @Published var showAutoShootReview: Bool = false

    // Hardware Lenses & Sharp Hybrid Zoom
    @Published private(set) var activeLensID: String = ""
    @Published private(set) var isFrontCamera: Bool = false
    @Published private(set) var supportsFlash: Bool = false
    @Published private(set) var supportsManualFocus: Bool = false
    @Published private(set) var supportsManualExposure: Bool = false
    @Published private(set) var supportsManualWhiteBalance: Bool = false
    @Published private(set) var supportedFormats: [CameraCaptureFormat] = [.jpeg]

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
    @Published var liveCameraProfile: FlagshipCameraProfile = .none
    @Published var showLiveHistogram: Bool = false
    @Published var showFocusPeaking: Bool = false
    @Published var showZebraStripes: Bool = false
    @Published var showFalseColorIRE: Bool = false

    // #44 Live AI Framing Coach, #46 Spot Light & Kelvin Meter, #48 Leica Rangefinder
    @Published var framingCoachEnabled: Bool = false
    @Published private(set) var framingCoachScore: Int = 85
    @Published private(set) var framingCoachTip: String = "Đang phân tích bố cục..."
    @Published var spotMeterEnabled: Bool = false
    @Published private(set) var spotMeterViewPoint: CGPoint? = nil
    @Published private(set) var spotMeterEVText: String = ""
    @Published private(set) var spotMeterKelvinText: String = ""
    @Published var rangefinderFrame: RangefinderFrameline = .off

    // Flagship Camera Modes (#18 Clone/Mirror, #28 Ghost, #29 Light Trails, #37 Crowd Eraser, #38 Pre-Capture)
    @Published var crowdEraserEnabled: Bool = false
    @Published private(set) var isCapturingCrowdEraser: Bool = false
    @Published var preCaptureEnabled: Bool = false
    @Published var preCaptureCapturedFrames: [UIImage] = []
    @Published var showPreCapturePicker: Bool = false
    @Published var lightPaintingEnabled: Bool = false
    @Published private(set) var isCapturingLightPainting: Bool = false
    @Published private(set) var lightPaintingFrameCount: Int = 0
    @Published var cloneModeEnabled: Bool = false
    @Published var cloneFirstHalfImage: UIImage? = nil
    @Published var mirrorCamEnabled: Bool = false
    @Published var ghostOverlayImage: UIImage? = nil
    @Published var ghostOverlayOpacity: Double = 0.35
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

    // Horizon Level, Physical Landscape Orientation & Flatlay 3D Level
    @Published private(set) var horizonRollRadians: Double = 0.0
    @Published private(set) var physicalOrientation: PhysicalCameraOrientation = .portrait
    @Published private(set) var flatlayGravityX: Double = 0.0
    @Published private(set) var flatlayGravityY: Double = 0.0
    @Published private(set) var isFlatlayLevelActive: Bool = false

    // New Pro Camera Tools: Pose Guide, Gesture Shutter, Night Stack, Document Scan, 3x Loupe, Floating/Volume Shutter
    @Published var activePoseGuide: CameraPoseGuide = .none
    @Published var handGestureShutterEnabled: Bool = false
    @Published var nightStackEnabled: Bool = false
    @Published private(set) var isCapturingNightStack: Bool = false
    @Published var documentScanEnabled: Bool = false
    @Published var focusLoupeEnabled: Bool = false
    @Published private(set) var focusLoupeImage: UIImage? = nil
    @Published var floatingShutterEnabled: Bool = false
    @Published var volumeShutterEnabled: Bool = true

    var hudRotationDegrees: Double { physicalOrientation.hudRotationDegrees }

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
    private var hdrBracketBuffer: [UIImage] = []
    private var isCapturingHDRBracket: Bool = false
    private var antiShakeWorkItem: DispatchWorkItem? = nil
    private let motionManager = CMMotionManager()
    private var latestGyroMagnitude: Double = 0.0

    private var audioMonitorRecorder: AVAudioRecorder?
    private var audioMonitorTimer: Timer?
    private var lastClapTriggerDate: Date = .distantPast

    private weak var photoLibrary: PhotoLibraryService?
    private nonisolated let frameBridge = LiveFrameBridge()

    var effectiveLiveFormula: ColorFormula? {
        var base: ColorFormula? = liveFilterPreset?.formula
        if liveCameraProfile != .none {
            var profF = ColorFormula.identity
            profF.cameraProfile = liveCameraProfile
            profF.cameraProfileIntensity = 1.0
            base = base != nil ? base!.combined(with: profF) : profF
        }
        if aiAutoBeautifyEnabled, let aiF = aiActiveBeautyFormula {
            if let b = base {
                return b.combined(with: aiF.scaled(by: 0.5))
            }
            return aiF
        }
        return base
    }

    var needsLiveProcessedOverlay: Bool {
        effectiveLiveFormula != nil || showZebraStripes || showFocusPeaking || showFalseColorIRE
    }

    func bind(photoLibrary: PhotoLibraryService) {
        self.photoLibrary = photoLibrary
    }

    func syncLiveOverlaySettings() {
        frameBridge.lock.lock()
        frameBridge.activeLivePresetFormula = effectiveLiveFormula
        frameBridge.activeShowZebra = showZebraStripes
        frameBridge.activeShowPeaking = showFocusPeaking
        frameBridge.activeShowFalseColor = showFalseColorIRE
        frameBridge.activeShowHistogram = showLiveHistogram
        frameBridge.activeIsFront = isFrontCamera
        frameBridge.activeAIAutoBeautify = aiAutoBeautifyEnabled
        frameBridge.activeHandGestureShutter = handGestureShutterEnabled
        frameBridge.activeFocusLoupe = focusLoupeEnabled
        frameBridge.activeFramingCoach = framingCoachEnabled
        frameBridge.activePreCapture = preCaptureEnabled
        if !preCaptureEnabled { frameBridge.preCaptureRing = [] }
        frameBridge.activePhysicalOrientation = physicalOrientation
        frameBridge.lock.unlock()

        if !spotMeterEnabled { spotMeterViewPoint = nil }

        if !aiAutoBeautifyEnabled {
            aiDetectedSceneLabel = nil
            aiActiveBeautyFormula = nil
        }
        if !needsLiveProcessedOverlay {
            liveProcessedFrame = nil
        }
        if !focusLoupeEnabled {
            focusLoupeImage = nil
        }
    }

    func updateRingLightBrightness() {
        if isFrontCamera && selfieRingLight != .off {
            if savedScreenBrightness == nil {
                savedScreenBrightness = UIScreen.main.brightness
            }
            UIScreen.main.brightness = 0.96
        } else if let saved = savedScreenBrightness {
            UIScreen.main.brightness = saved
            savedScreenBrightness = nil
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
        if let saved = savedScreenBrightness {
            UIScreen.main.brightness = saved
            savedScreenBrightness = nil
        }
        telemetryTimer?.invalidate(); telemetryTimer = nil
        countdownTimer?.invalidate(); countdownTimer = nil
        videoDurationTimer?.invalidate(); videoDurationTimer = nil
        stopAudioMonitor()
        motionManager.stopDeviceMotionUpdates()

        let capSession = session
        sessionQueue.async {
            if capSession.isRunning { capSession.stopRunning() }
            Task { @MainActor [weak self] in self?.isSessionRunning = false }
        }
    }

    private func startMotionUpdates() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 0.06
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let gx = motion.gravity.x
            let gy = motion.gravity.y
            let gz = motion.gravity.z

            self.horizonRollRadians = atan2(gx, -gy)
            self.frameBridge.lock.lock()
            self.frameBridge.currentHorizonAbsRad = abs(self.horizonRollRadians)
            self.frameBridge.lock.unlock()
            self.flatlayGravityX = gx
            self.flatlayGravityY = gy
            self.isFlatlayLevelActive = abs(gz) > 0.78

            // Detect real physical Portrait / Landscape orientation even when iOS Rotation Lock is enabled!
            if abs(gz) < 0.76 {
                let detected: PhysicalCameraOrientation
                if abs(gx) > abs(gy) + 0.14 {
                    detected = gx < 0 ? .landscapeLeft : .landscapeRight
                } else if abs(gy) > abs(gx) + 0.14 {
                    detected = gy < 0 ? .portrait : .portraitUpsideDown
                } else {
                    detected = self.physicalOrientation
                }
                if detected != self.physicalOrientation {
                    self.physicalOrientation = detected
                    self.frameBridge.lock.lock()
                    self.frameBridge.activePhysicalOrientation = detected
                    self.frameBridge.lock.unlock()
                }
            }

            let rr = motion.rotationRate
            let mag = sqrt(rr.x * rr.x + rr.y * rr.y + rr.z * rr.z)
            self.latestGyroMagnitude = mag
            self.gyroStabilityScore = max(0.0, min(1.0, 1.0 - mag / 0.8))

            if self.isWaitingForSteady && mag < 0.14 {
                self.antiShakeWorkItem?.cancel()
                self.antiShakeWorkItem = nil
                self.isWaitingForSteady = false
                self.executePhotoPipelineNow()
            }
        }
    }

    // MARK: - Clap Trigger & Live Mic Meter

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
                    let peak = r.peakPower(forChannel: 0)
                    self.liveMicLevel = max(0.0, min(1.0, (peak + 50.0) / 50.0))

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
        audioMonitorTimer?.invalidate(); audioMonitorTimer = nil
        audioMonitorRecorder?.stop(); audioMonitorRecorder = nil
        liveMicLevel = 0.0
    }

    // MARK: - Sharp Optics Hardware Discovery & Configuration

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
        if isRecordingTimeLapse { stopAndExportTimeLapse() }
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
            capSession.automaticallyConfiguresCaptureDeviceForWideColor = true

            if mode == .video {
                if want4K && capSession.canSetSessionPreset(.hd4K3840x2160) {
                    capSession.sessionPreset = .hd4K3840x2160
                } else if capSession.canSetSessionPreset(.hd1920x1080) {
                    capSession.sessionPreset = .hd1920x1080
                } else {
                    capSession.sessionPreset = .high
                }
            } else {
                // Full crisp photo sensor preset for razor-sharp preview, zoom & stills!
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

                // CRITICAL SHARPNESS FIX: Configure maximum native sensor photo dimensions + Optical Stabilization + Continuous AutoFocus!
                pOutput.maxPhotoQualityPrioritization = .quality
                if let maxDim = device.activeFormat.supportedMaxPhotoDimensions.max(by: { Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height) }) {
                    pOutput.maxPhotoDimensions = maxDim
                }
                if let videoConn = vOutput.connection(with: .video), videoConn.isVideoStabilizationSupported {
                    videoConn.preferredVideoStabilizationMode = .standard
                }
                if let movieConn = mOutput.connection(with: .video), movieConn.isVideoStabilizationSupported {
                    movieConn.preferredVideoStabilizationMode = .cinematic
                }
            } catch {
                capSession.commitConfiguration()
                Task { @MainActor in self.hardwareNotice = "Không thể khởi tạo máy ảnh: \(error.localizedDescription)" }
                return
            }

            // Compute optical multi-lens zoom mapping & configure crisp focus/distortion correction
            let hasUltraWide = device.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
            let hasTele = device.constituentDevices.contains { $0.deviceType == .builtInTelephotoCamera }
            let wideFactor: CGFloat = (hasUltraWide && !device.virtualDeviceSwitchOverVideoZoomFactors.isEmpty)
                ? CGFloat(device.virtualDeviceSwitchOverVideoZoomFactors[0].doubleValue)
                : 1.0

            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = max(device.minAvailableVideoZoomFactor, min(device.maxAvailableVideoZoomFactor, wideFactor))
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                if device.isAutoFocusRangeRestrictionSupported {
                    device.autoFocusRangeRestriction = .none
                }
                if device.isSmoothAutoFocusSupported {
                    device.isSmoothAutoFocusEnabled = true
                }
                if device.isGeometricDistortionCorrectionSupported {
                    device.isGeometricDistortionCorrectionEnabled = true
                }
                if device.isLowLightBoostSupported {
                    device.automaticallyEnablesLowLightBoostWhenAvailable = true
                }
                device.unlockForConfiguration()
            } catch {}

            capSession.commitConfiguration()
            if !capSession.isRunning { capSession.startRunning() }

            let format = device.activeFormat
            let hasFlash = device.hasFlash
            let manualFocusOK = device.isLockingFocusWithCustomLensPositionSupported
            let manualExpOK = device.isExposureModeSupported(.custom)
            let manualWBOK = device.isLockingWhiteBalanceWithCustomDeviceGainsSupported
            let supportsBracket = pOutput.maxBracketedCapturePhotoCount >= 3
            let minIso = format.minISO, maxIso = format.maxISO
            let minDur = max(1.0 / 8000.0, CMTimeGetSeconds(format.minExposureDuration))
            let maxDur = min(1.0, CMTimeGetSeconds(format.maxExposureDuration))
            let minBias = device.minExposureTargetBias, maxBias = device.maxExposureTargetBias
            let uniqueID = device.uniqueID
            let isFront = (position == .front)

            let minDisp = max(0.5, device.minAvailableVideoZoomFactor / wideFactor)
            // Cap zoom to clean optical/hybrid sharpness range (max 6x on Telephoto iPhones, 4x on non-Telephoto) so zoom NEVER gets pixelated!
            let cleanSharpCap: CGFloat = hasTele ? 6.0 : (isFront ? 2.0 : 4.0)
            let maxDisp = min(cleanSharpCap, device.maxAvailableVideoZoomFactor / wideFactor)

            var stops: [CGFloat] = []
            if minDisp <= 0.55 { stops.append(0.5) }
            stops.append(1.0)
            if maxDisp >= 2.0 { stops.append(2.0) }
            if maxDisp >= 3.0 && hasTele { stops.append(3.0) }
            else if maxDisp >= 4.0 && !hasTele { stops.append(4.0) }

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
                self.supportsHDRBracketing = supportsBracket
                self.minISO = minIso; self.maxISO = maxIso
                self.minShutterSeconds = minDur; self.maxShutterSeconds = maxDur
                self.minEV = minBias; self.maxEV = maxBias
                self.supportedFormats = formats
                if !formats.contains(self.captureFormat) { self.captureFormat = formats[0] }
                self.updateRingLightBrightness()
                self.syncLiveOverlaySettings()
                self.startTelemetryPolling()
                if mode == .video { self.applyVideoFormatSettings() }
            }
        }
    }

    // MARK: - Smooth Optical-First Hardware Zoom (With Auto-Refocus Sharpness)

    func setDisplayZoom(_ displayFactor: CGFloat) {
        let clampedDisplay = max(minDisplayZoom, min(maxDisplayZoom, displayFactor))
        currentDisplayZoom = clampedDisplay
        guard let device = currentDevice else { return }
        let hwFactor = max(device.minAvailableVideoZoomFactor, min(device.maxAvailableVideoZoomFactor, clampedDisplay * wideHardwareZoomFactor))
        let shouldRefocus = !isManualFocusEnabled && !isAEAFlocked
        sessionQueue.async {
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = hwFactor
                if shouldRefocus && device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: - Telemetry & Manual Controls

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
        if isRecordingVideo || isRecordingTimeLapse { return }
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
        if spotMeterEnabled {
            frameBridge.lock.lock()
            frameBridge.pendingSpotDevicePoint = devicePoint
            frameBridge.pendingSpotViewPoint = viewPoint
            frameBridge.lock.unlock()
        }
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

    // MARK: - Main Shutter Trigger

    func triggerShutter() {
        switch captureMode {
        case .video:
            if isRecordingVideo { stopVideoRecording() } else { startVideoRecording() }
            return
        case .timelapse:
            if isRecordingTimeLapse { stopAndExportTimeLapse() } else { startTimeLapse() }
            return
        case .photo:
            break
        }

        if isAutoShooting {
            stopTurboAutoShootEarly()
            return
        }
        if isCapturingLightPainting {
            stopAndFinishLightPainting()
            return
        }
        if isCountingDown {
            cancelCountdown()
            return
        }
        if isRecordingLongExposure || isCapturingCrowdEraser || isCapturingNightStack { return }

        let totalWait = countdownSeconds + (scheduledDelayMinutes * 60)
        if totalWait > 0 {
            startCountdown(seconds: totalWait)
        } else {
            beginActualPhotoCapture()
        }
    }

    private func beginActualPhotoCapture() {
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
        if preCaptureEnabled {
            popPreCaptureTimeTravelFrames()
        } else if lightPaintingEnabled {
            startLightPaintingCapture()
        } else if crowdEraserEnabled {
            startCrowdEraserCapture()
        } else if longExposureSeconds > 0 {
            startHandheldLongExposure(seconds: longExposureSeconds)
        } else if autoShootEnabled {
            startTurboAutoShootSession()
        } else if nightStackEnabled {
            startNightStackCapture()
        } else if hdrBracketingEnabled && supportsHDRBracketing {
            fireHDR3FrameBracketShot()
        } else {
            executeCapture(burstCount: isBurstModeEnabled ? 5 : 1)
        }
    }

    // MARK: - #38 Pre-Capture Time-Travel Pop

    private func popPreCaptureTimeTravelFrames() {
        frameBridge.lock.lock()
        let buffered = frameBridge.preCaptureRing
        frameBridge.lock.unlock()
        guard !buffered.isEmpty else {
            captureFeedback = "Đang nạp bộ đệm Quay ngược thời gian (chờ 1 giây)..."
            return
        }
        preCaptureCapturedFrames = buffered
        showPreCapturePicker = true
    }

    // MARK: - #37 Crowd Eraser Capture (9-Frame Median Stack)

    private func startCrowdEraserCapture() {
        guard isSessionRunning, !isCapturingCrowdEraser else { return }
        isCapturingCrowdEraser = true
        isCapturing = true
        captureFeedback = "Xóa Đám Đông · Giữ yên máy 3 giây..."
        frameBridge.lock.lock()
        frameBridge.crowdEraserFrames = []
        frameBridge.crowdEraserTargetFrames = 9
        frameBridge.crowdEraserLastTime = .distantPast
        frameBridge.capturingCrowdEraser = true
        frameBridge.lock.unlock()
    }

    private func finishCrowdEraser(frames: [UIImage]) {
        let library = photoLibrary
        captureFeedback = "Đang lọc Median xóa sạch người & xe di chuyển..."
        Task.detached(priority: .userInitiated) {
            guard let clean = CrowdEraserProcessor.eraseMovingCrowds(frames: frames) else {
                await MainActor.run { [weak self] in
                    self?.isCapturingCrowdEraser = false; self?.isCapturing = false
                }
                return
            }
            let data = clean.jpegData(compressionQuality: 0.95)
            await MainActor.run { [weak self] in
                self?.isCapturingCrowdEraser = false; self?.isCapturing = false
                self?.lastCapturedImage = clean; self?.lastCapturedData = data
            }
            if let data, let library {
                let res = await library.saveNewPhotoData(data)
                await MainActor.run { [weak self] in
                    if case .success = res { self?.captureFeedback = "Đã xóa sạch đám đông di chuyển & lưu vào Thư viện!" }
                }
            }
        }
    }

    // MARK: - #29 Light Painting / Star Trails

    private func startLightPaintingCapture() {
        guard isSessionRunning, !isCapturingLightPainting else { return }
        isCapturingLightPainting = true
        isCapturing = true
        lightPaintingFrameCount = 0
        captureFeedback = "Đang vẽ vệt sáng / sao đêm · Bấm chụp lần nữa để dừng"
        frameBridge.lock.lock()
        frameBridge.lightPaintingFrames = []
        frameBridge.lightPaintingLastTime = .distantPast
        frameBridge.capturingLightPainting = true
        frameBridge.lock.unlock()
    }

    private func stopAndFinishLightPainting() {
        guard isCapturingLightPainting else { return }
        isCapturingLightPainting = false
        frameBridge.lock.lock()
        frameBridge.capturingLightPainting = false
        let frames = frameBridge.lightPaintingFrames
        frameBridge.lightPaintingFrames = []
        frameBridge.lock.unlock()

        let library = photoLibrary
        guard !frames.isEmpty else { isCapturing = false; return }
        captureFeedback = "Đang tổng hợp vệt sáng từ \(frames.count) khung hình..."
        Task.detached(priority: .userInitiated) {
            guard let merged = LightPaintingProcessor.mergeLightTrails(frames: frames) else {
                await MainActor.run { [weak self] in self?.isCapturing = false }
                return
            }
            let data = merged.jpegData(compressionQuality: 0.95)
            await MainActor.run { [weak self] in
                self?.isCapturing = false
                self?.lastCapturedImage = merged; self?.lastCapturedData = data
            }
            if let data, let library {
                let res = await library.saveNewPhotoData(data)
                await MainActor.run { [weak self] in
                    if case .success = res { self?.captureFeedback = "Đã lưu ảnh Vẽ Ánh Sáng / Vệt Sao vào Thư viện!" }
                }
            }
        }
    }

    // MARK: - Night Stack Pro (6-Frame Handheld Aligned Low-Light Noise Reduction)

    private func startNightStackCapture() {
        guard isSessionRunning, !isCapturingNightStack else { return }
        isCapturingNightStack = true
        isCapturing = true
        captureFeedback = "Chụp Đêm Chồng Khung · Giữ yên tay 1 giây..."

        frameBridge.lock.lock()
        frameBridge.nightStackFrames = []
        frameBridge.nightStackTargetFrames = 6
        frameBridge.capturingNightStack = true
        frameBridge.lock.unlock()
    }

    private func finishNightStack(frames: [UIImage]) {
        let formula = effectiveLiveFormula
        let cropRatio = aspectMask.cropRatio
        let library = photoLibrary

        captureFeedback = "Đang căn chỉnh chống rung & khử nhiễu \(frames.count) khung..."
        Task.detached(priority: .userInitiated) {
            guard var merged = NightStackProcessor.merge(frames: frames) else {
                await MainActor.run { [weak self] in
                    self?.isCapturingNightStack = false
                    self?.isCapturing = false
                }
                return
            }
            if let r = cropRatio { merged = ImageProcessingEngine.shared.cropImage(merged, toAspectRatio: r) }
            if let f = formula, !f.isIdentity {
                merged = ImageProcessingEngine.shared.render(sourceImage: merged, formula: f, transform: .identity, applyTransform: false)
            }
            let data = merged.jpegData(compressionQuality: 0.95)
            await MainActor.run { [weak self] in
                self?.isCapturingNightStack = false
                self?.isCapturing = false
                self?.lastCapturedImage = merged
                self?.lastCapturedData = data
            }
            if let data, let library {
                let res = await library.saveNewPhotoData(data)
                await MainActor.run { [weak self] in
                    if case .success = res {
                        self?.captureFeedback = "Đã ghép & lưu ảnh Chụp Đêm Chồng Khung sắc nét!"
                    }
                }
            }
        }
    }

    // MARK: - TURBO Auto-Shoot (Custom 1..100 Shots + AI Smart Scoring!)

    private func startTurboAutoShootSession() {
        guard isSessionRunning else { return }
        let target = max(1, min(100, autoShootTargetCount))
        let minInterval = max(0.08, autoShootInterval)

        isAutoShooting = true
        isCapturing = true
        autoShootProgressCount = 0
        captureFeedback = "Auto Chụp Siêu Tốc: 0/\(target)..."

        frameBridge.lock.lock()
        frameBridge.turboCapturedFrames = []
        frameBridge.turboTargetCount = target
        frameBridge.turboMinInterval = minInterval
        frameBridge.turboLastShotTime = .distantPast
        frameBridge.turboAutoShooting = true
        frameBridge.lock.unlock()
    }

    func stopTurboAutoShootEarly() {
        guard isAutoShooting else { return }
        frameBridge.lock.lock()
        frameBridge.turboAutoShooting = false
        let frames = frameBridge.turboCapturedFrames
        frameBridge.turboCapturedFrames = []
        frameBridge.lock.unlock()

        finishTurboAutoShoot(frames: frames)
    }

    private func finishTurboAutoShoot(frames: [UIImage]) {
        isAutoShooting = false
        isCapturing = false
        guard !frames.isEmpty else { return }

        captureFeedback = "AI đang chấm điểm nét & chọn ảnh đẹp nhất..."
        let formula = effectiveLiveFormula
        let cropRatio = aspectMask.cropRatio

        Task.detached(priority: .userInitiated) {
            var built: [CapturedAutoShot] = []
            built.reserveCapacity(frames.count)

            for (idx, rawUI) in frames.enumerated() {
                var img = rawUI
                if let r = cropRatio {
                    img = ImageProcessingEngine.shared.cropImage(img, toAspectRatio: r)
                }
                if let f = formula, !f.isIdentity {
                    img = ImageProcessingEngine.shared.render(sourceImage: img, formula: f, transform: .identity, applyTransform: false)
                }
                let score = SmartPhotoScoringService.scoreImage(img)
                let thumb = ImageUtilities.downscale(img, maxDimension: 420)
                let data = img.jpegData(compressionQuality: 0.92) ?? Data()
                built.append(CapturedAutoShot(index: idx + 1, imageData: data, thumbnail: thumb, qualityScore: score, isBestRecommended: false))
            }

            // Mark top 1..2 highest AI-scored shots as "★ Đẹp nhất"
            let maxScore = built.map { $0.qualityScore }.max() ?? 0
            let bestThreshold = max(60, maxScore - 4)
            let marked = built.map { shot in
                CapturedAutoShot(
                    index: shot.index,
                    imageData: shot.imageData,
                    thumbnail: shot.thumbnail,
                    qualityScore: shot.qualityScore,
                    isBestRecommended: shot.qualityScore >= bestThreshold
                )
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.captureFeedback = nil
                self.autoShootReviewShots = marked
                self.showAutoShootReview = true
            }
        }
    }

    func confirmAutoShootSelection(keptShots: [CapturedAutoShot]) {
        let total = autoShootReviewShots.count
        let discarded = max(0, total - keptShots.count)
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
                    if case .success = await library.saveNewPhotoData(shot.imageData) { saved += 1 }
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

    // MARK: - Pack 11: Time-Lapse Cinema Capture

    private func startTimeLapse() {
        guard isSessionRunning, !isRecordingTimeLapse else { return }
        isRecordingTimeLapse = true
        timeLapseFrameCount = 0
        captureFeedback = "Đang quay Time-Lapse (\(timeLapseIntervalSeconds)s/khung) · Bấm lại để xuất"

        frameBridge.lock.lock()
        frameBridge.timeLapseFrames = []
        frameBridge.timeLapseInterval = TimeInterval(max(1, timeLapseIntervalSeconds))
        frameBridge.timeLapseLastFrameTime = .distantPast
        frameBridge.recordingTimeLapse = true
        frameBridge.lock.unlock()
    }

    private func stopAndExportTimeLapse() {
        guard isRecordingTimeLapse else { return }
        isRecordingTimeLapse = false

        frameBridge.lock.lock()
        frameBridge.recordingTimeLapse = false
        let frames = frameBridge.timeLapseFrames
        frameBridge.timeLapseFrames = []
        frameBridge.lock.unlock()

        guard frames.count >= 2 else {
            captureFeedback = "Cần ít nhất 2 khung hình để ghép video Time-Lapse."
            return
        }

        captureFeedback = "Đang ghép \(frames.count) khung thành video Time-Lapse 30fps..."
        let formula = effectiveLiveFormula
        Task {
            let gradedFrames: [UIImage] = await Task.detached(priority: .userInitiated) {
                guard let f = formula, !f.isIdentity else { return frames }
                return frames.map { ImageProcessingEngine.shared.render(sourceImage: $0, formula: f, transform: .identity, applyTransform: false) }
            }.value

            let res = await MovieSequenceWriter.exportSequenceToPhotos(frames: gradedFrames, fps: 18, boomerang: false)
            switch res {
            case .success:
                captureFeedback = "Đã xuất video Time-Lapse (\(frames.count) khung) vào Thư viện!"
            case .failure(let err):
                captureFeedback = "Lỗi Time-Lapse: \(err.localizedDescription)"
            }
        }
    }

    // MARK: - Pack 11: Real HDR 3-Frame Bracketing (-1.5 / 0 / +1.5 EV)

    private func fireHDR3FrameBracketShot() {
        guard isSessionRunning else { return }
        isCapturing = true
        isCapturingHDRBracket = true
        hdrBracketBuffer = []
        captureFeedback = "Đang chụp HDR 3 mức sáng (-1.5 / 0 / +1.5 EV)..."

        let output = photoOutput
        let rotAngle = physicalOrientation.videoRotationAngle
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if let conn = output.connection(with: .video), conn.isVideoRotationAngleSupported(rotAngle) {
                conn.videoRotationAngle = rotAngle
            }
            let evs: [Float] = [-1.5, 0.0, 1.5]
            let bracketed = evs.map { AVCaptureAutoExposureBracketedStillImageSettings.autoExposureSettings(exposureTargetBias: $0) }
            let settings = AVCapturePhotoBracketSettings(
                rawPixelFormatType: 0,
                processedFormat: [AVVideoCodecKey: AVVideoCodecType.jpeg],
                bracketedSettings: bracketed
            )
            settings.maxPhotoDimensions = output.maxPhotoDimensions
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    // MARK: - Video Recording, Long Exposure & Standard Capture

    private func startVideoRecording() {
        guard isSessionRunning, !isRecordingVideo else { return }
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("CamID_Video_\(UUID().uuidString.prefix(6)).mov")
        try? FileManager.default.removeItem(at: outURL)

        isRecordingVideo = true
        videoRecordingSeconds = 0
        captureFeedback = "Đang quay \(videoIs4K ? "4K" : "1080p") · \(videoFPS.rawValue)fps"

        videoDurationTimer?.invalidate()
        videoDurationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.videoRecordingSeconds += 1 }
        }

        let mOut = movieFileOutput
        let rotAngle = physicalOrientation.videoRotationAngle
        sessionQueue.async {
            if let conn = mOut.connection(with: .video), conn.isVideoRotationAngleSupported(rotAngle) {
                conn.videoRotationAngle = rotAngle
            }
            if !mOut.isRecording { mOut.startRecording(to: outURL, recordingDelegate: self) }
        }
    }

    private func stopVideoRecording() {
        videoDurationTimer?.invalidate(); videoDurationTimer = nil
        let mOut = movieFileOutput
        sessionQueue.async { if mOut.isRecording { mOut.stopRecording() } }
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
        let front = isFrontCamera, formula = effectiveLiveFormula, maskRatio = aspectMask.cropRatio, library = photoLibrary
        Task.detached(priority: .userInitiated) {
            guard var merged = ImageProcessingEngine.shared.synthesizeLongExposure(from: buffers, isFrontCamera: front) else {
                await MainActor.run { [weak self] in self?.isRecordingLongExposure = false }
                return
            }
            if let r = maskRatio { merged = ImageProcessingEngine.shared.cropImage(merged, toAspectRatio: r) }
            if let f = formula, !f.isIdentity {
                merged = ImageProcessingEngine.shared.render(sourceImage: merged, formula: f, transform: .identity, applyTransform: false)
            }
            let jpgData = merged.jpegData(compressionQuality: 0.94)
            await MainActor.run { [weak self] in
                self?.isRecordingLongExposure = false; self?.longExposureProgress = 1.0
                self?.lastCapturedImage = merged; self?.lastCapturedData = jpgData
            }
            if let jpgData, let library {
                let res = await library.saveNewPhotoData(jpgData)
                await MainActor.run { [weak self] in
                    if case .success = res { self?.captureFeedback = "Đã lưu ảnh Phơi sáng lâu (\(buffers.count) khung)!" }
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
                    timer.invalidate(); self.isCountingDown = false; self.beginActualPhotoCapture()
                }
            }
        }
    }

    func cancelCountdown() {
        countdownTimer?.invalidate(); countdownTimer = nil; isCountingDown = false; remainingCountdown = 0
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
        let rotAngle = physicalOrientation.videoRotationAngle

        sessionQueue.async { [weak self] in
            guard let self else { return }
            if let conn = output.connection(with: .video), conn.isVideoRotationAngleSupported(rotAngle) {
                conn.videoRotationAngle = rotAngle
            }
            let settings: AVCapturePhotoSettings
            if formatChoice == .raw, let rawType = output.availableRawPhotoPixelFormatTypes.first {
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawType)
            } else if formatChoice == .heif && output.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            }
            if output.supportedFlashModes.contains(flashChoice) { settings.flashMode = flashChoice }
            settings.maxPhotoDimensions = output.maxPhotoDimensions
            settings.photoQualityPrioritization = .quality
            output.capturePhoto(with: settings, delegate: self)
        }
    }

    private func applyDetectedLiveAIScene(label: String, presetID: String, isPortrait: Bool, isDark: Bool) {
        guard aiAutoBeautifyEnabled else { return }
        let basePreset = PresetLibrary.builtInPresets.first(where: { $0.id == presetID })
        var formula = basePreset?.formula.scaled(by: 0.72) ?? .identity
        formula.autoEnhance = true
        if isPortrait { formula.portraitRetouch = PortraitRetouchSettings(skinSmooth: 0.35, eyeBrighten: 0.25, rosySkin: 0.18) }
        if isDark { formula.noiseReduction = 0.28 }
        aiDetectedSceneLabel = "AI: \(label) · \(basePreset?.name ?? "Tối ưu")"
        aiActiveBeautyFormula = formula
        syncLiveOverlaySettings()
    }
}

// MARK: - Live Video Output Delegate (Turbo Auto-Shoot + Time-Lapse + AI Beautify + Live GPU Overlay)

extension CameraService: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let bridge = frameBridge
        let now = Date()

        bridge.lock.lock()
        let isLongExp = bridge.capturingLongExp
        let isTurbo = bridge.turboAutoShooting
        let isNightStack = bridge.capturingNightStack
        let isCrowd = bridge.capturingCrowdEraser
        let isLightPaint = bridge.capturingLightPainting
        let isPreCap = bridge.activePreCapture
        let isTL = bridge.recordingTimeLapse
        let livePreset = bridge.activeLivePresetFormula
        let zebra = bridge.activeShowZebra
        let peaking = bridge.activeShowPeaking
        let falseColor = bridge.activeShowFalseColor
        let showHist = bridge.activeShowHistogram
        let front = bridge.activeIsFront
        let physOrient = bridge.activePhysicalOrientation
        let aiEnabled = bridge.activeAIAutoBeautify
        let shouldRunAI = aiEnabled && !bridge.isAnalyzingAIScene && now.timeIntervalSince(bridge.lastAISceneTime) > 1.25
        let shouldCheckHand = bridge.activeHandGestureShutter && !bridge.isDetectingHand && now.timeIntervalSince(bridge.lastHandCheckTime) > 0.55 && now.timeIntervalSince(bridge.lastHandTriggerTime) > 5.0
        let shouldRunCoach = bridge.activeFramingCoach && !bridge.isAnalyzingFraming && now.timeIntervalSince(bridge.lastFramingCheckTime) > 0.85
        let horizonAbs = bridge.currentHorizonAbsRad
        let spotDevPt = bridge.pendingSpotDevicePoint
        let spotViewPt = bridge.pendingSpotViewPoint
        if spotDevPt != nil {
            bridge.pendingSpotDevicePoint = nil
            bridge.pendingSpotViewPoint = nil
        }
        if shouldRunCoach {
            bridge.isAnalyzingFraming = true
            bridge.lastFramingCheckTime = now
        }
        let wantLoupe = bridge.activeFocusLoupe
        bridge.frameCounter += 1
        let fc = bridge.frameCounter

        // 0A. #37 Crowd Eraser Frame Collector (every 0.32s)
        if isCrowd && now.timeIntervalSince(bridge.crowdEraserLastTime) >= 0.32 {
            bridge.crowdEraserLastTime = now
            let target = bridge.crowdEraserTargetFrames
            bridge.lock.unlock()
            let ci = CIImage(cvPixelBuffer: pixelBuffer).oriented(physOrient.cgOrientation(isFront: front))
            if let cg = ImageProcessingEngine.shared.ciContext.createCGImage(ci, from: ci.extent) {
                let ui = ImageUtilities.downscale(UIImage(cgImage: cg, scale: 1.0, orientation: .up), maxDimension: 1280)
                bridge.lock.lock()
                if bridge.capturingCrowdEraser {
                    bridge.crowdEraserFrames.append(ui)
                    let cur = bridge.crowdEraserFrames.count
                    if cur >= target {
                        let all = bridge.crowdEraserFrames
                        bridge.crowdEraserFrames = []
                        bridge.capturingCrowdEraser = false
                        bridge.lock.unlock()
                        Task { @MainActor [weak self] in self?.finishCrowdEraser(frames: all) }
                        return
                    } else {
                        bridge.lock.unlock()
                        Task { @MainActor [weak self] in self?.captureFeedback = "Xóa Đám Đông: \(cur)/\(target)..." }
                        return
                    }
                } else { bridge.lock.unlock() }
            }
            return
        }

        // 0B. #29 Light Painting / Star Trails Collector (every 0.16s, max 45 frames)
        if isLightPaint && now.timeIntervalSince(bridge.lightPaintingLastTime) >= 0.16 {
            bridge.lightPaintingLastTime = now
            bridge.lock.unlock()
            let ci = CIImage(cvPixelBuffer: pixelBuffer).oriented(physOrient.cgOrientation(isFront: front))
            if let cg = ImageProcessingEngine.shared.ciContext.createCGImage(ci, from: ci.extent) {
                let ui = ImageUtilities.downscale(UIImage(cgImage: cg, scale: 1.0, orientation: .up), maxDimension: 1440)
                bridge.lock.lock()
                if bridge.capturingLightPainting {
                    bridge.lightPaintingFrames.append(ui)
                    let cur = bridge.lightPaintingFrames.count
                    if cur >= 45 {
                        bridge.lock.unlock()
                        Task { @MainActor [weak self] in self?.stopAndFinishLightPainting() }
                        return
                    } else {
                        bridge.lock.unlock()
                        Task { @MainActor [weak self] in
                            self?.lightPaintingFrameCount = cur
                            self?.captureFeedback = "Vẽ Ánh Sáng: \(cur) khung · Bấm chụp để hoàn tất"
                        }
                        return
                    }
                } else { bridge.lock.unlock() }
            }
            return
        }

        // 0C. #38 Pre-Capture Time-Travel Continuous Ring Buffer (15 frames @ 0.10s)
        let shouldBufferPreCap = isPreCap && now.timeIntervalSince(bridge.preCaptureLastTime) >= 0.10
        if shouldBufferPreCap { bridge.preCaptureLastTime = now }

        // 0. Night Stack Pro 6-Frame Burst Collector (Honors Landscape Orientation!)
        if isNightStack && fc % 2 == 0 {
            let target = bridge.nightStackTargetFrames
            bridge.lock.unlock()
            let ci = CIImage(cvPixelBuffer: pixelBuffer).oriented(physOrient.cgOrientation(isFront: front))
            if let cg = ImageProcessingEngine.shared.ciContext.createCGImage(ci, from: ci.extent) {
                let ui = UIImage(cgImage: cg, scale: 1.0, orientation: .up)
                bridge.lock.lock()
                if bridge.capturingNightStack {
                    bridge.nightStackFrames.append(ui)
                    let cur = bridge.nightStackFrames.count
                    if cur >= target {
                        let all = bridge.nightStackFrames
                        bridge.nightStackFrames = []
                        bridge.capturingNightStack = false
                        bridge.lock.unlock()
                        Task { @MainActor [weak self] in self?.finishNightStack(frames: all) }
                        return
                    } else {
                        bridge.lock.unlock()
                        Task { @MainActor [weak self] in self?.captureFeedback = "Chụp Đêm Chồng Khung: \(cur)/\(target)..." }
                        return
                    }
                } else {
                    bridge.lock.unlock()
                }
            }
            return
        }

        // 1. TURBO Auto-Shoot: Capture crisp frames directly (Honors Landscape Orientation & Memory-Safe for up to 100 shots!)
        if isTurbo && now.timeIntervalSince(bridge.turboLastShotTime) >= bridge.turboMinInterval {
            bridge.turboLastShotTime = now
            let target = bridge.turboTargetCount
            bridge.lock.unlock()

            let ci = CIImage(cvPixelBuffer: pixelBuffer).oriented(physOrient.cgOrientation(isFront: front))
            if let cg = ImageProcessingEngine.shared.ciContext.createCGImage(ci, from: ci.extent) {
                var ui = UIImage(cgImage: cg, scale: 1.0, orientation: .up)
                if target > 20 {
                    ui = ImageUtilities.downscale(ui, maxDimension: 1440)
                }
                bridge.lock.lock()
                if bridge.turboAutoShooting {
                    bridge.turboCapturedFrames.append(ui)
                    let cur = bridge.turboCapturedFrames.count
                    if cur >= target {
                        let all = bridge.turboCapturedFrames
                        bridge.turboCapturedFrames = []
                        bridge.turboAutoShooting = false
                        bridge.lock.unlock()
                        Task { @MainActor [weak self] in self?.finishTurboAutoShoot(frames: all) }
                        return
                    } else {
                        bridge.lock.unlock()
                        Task { @MainActor [weak self] in
                            self?.autoShootProgressCount = cur
                            self?.captureFeedback = "Auto Chụp Siêu Tốc: \(cur)/\(target)..."
                        }
                        return
                    }
                } else {
                    bridge.lock.unlock()
                }
            }
            return
        }

        // 2. Time-Lapse Interval Grab (Honors Landscape Orientation!)
        if isTL && now.timeIntervalSince(bridge.timeLapseLastFrameTime) >= bridge.timeLapseInterval {
            bridge.timeLapseLastFrameTime = now
            bridge.lock.unlock()

            let ci = CIImage(cvPixelBuffer: pixelBuffer).oriented(physOrient.cgOrientation(isFront: front))
            if let cg = ImageProcessingEngine.shared.ciContext.createCGImage(ci, from: ci.extent) {
                let ui = ImageUtilities.downscale(UIImage(cgImage: cg, scale: 1.0, orientation: .up), maxDimension: 1280)
                bridge.lock.lock()
                if bridge.recordingTimeLapse {
                    bridge.timeLapseFrames.append(ui)
                    let cnt = bridge.timeLapseFrames.count
                    bridge.lock.unlock()
                    Task { @MainActor [weak self] in
                        self?.timeLapseFrameCount = cnt
                        self?.captureFeedback = "Time-Lapse · Đã ghi \(cnt) khung hình"
                    }
                } else {
                    bridge.lock.unlock()
                }
            }
            return
        }

        // 3. Long Exposure Frame Collector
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
            bridge.lastAISceneTime = now
        }
        if shouldCheckHand {
            bridge.isDetectingHand = true
            bridge.lastHandCheckTime = now
        }

        let needFrameRender = (livePreset != nil || zebra || peaking || falseColor)
        let shouldProcessFrame = (needFrameRender || (showHist && fc % 6 == 0)) && !bridge.isProcessingFrame
        if shouldProcessFrame { bridge.isProcessingFrame = true }
        let shouldGrabLoupe = wantLoupe && (fc % 3 == 0)
        bridge.lock.unlock()

        // 3A. Push frame into Pre-Capture Ring Buffer (non-blocking)
        if shouldBufferPreCap {
            let ci = CIImage(cvPixelBuffer: pixelBuffer).oriented(physOrient.cgOrientation(isFront: front))
            if let cg = ImageProcessingEngine.shared.ciContext.createCGImage(ci, from: ci.extent) {
                let ui = ImageUtilities.downscale(UIImage(cgImage: cg, scale: 1.0, orientation: .up), maxDimension: 1080)
                bridge.lock.lock()
                if bridge.activePreCapture {
                    bridge.preCaptureRing.append(ui)
                    if bridge.preCaptureRing.count > 15 {
                        bridge.preCaptureRing.removeFirst(bridge.preCaptureRing.count - 15)
                    }
                }
                bridge.lock.unlock()
            }
        }

        // 3B. 3x Focus Loupe Center Crop
        if shouldGrabLoupe {
            let fullCI = CIImage(cvPixelBuffer: pixelBuffer).oriented(front ? .leftMirrored : .right)
            let ext = fullCI.extent
            let cropSide = min(ext.width, ext.height) * 0.30
            let cropRect = CGRect(x: ext.midX - cropSide / 2, y: ext.midY - cropSide / 2, width: cropSide, height: cropSide)
            let cropped = fullCI.cropped(to: cropRect)
            if let cg = ImageProcessingEngine.shared.ciContext.createCGImage(cropped, from: cropped.extent) {
                let loupeUI = UIImage(cgImage: cg, scale: 1.0, orientation: .up)
                Task { @MainActor [weak self] in self?.focusLoupeImage = loupeUI }
            }
        }

        // 3C. Vision Open-Palm Hand Gesture Shutter (✋)
        if shouldCheckHand {
            let handReq = VNDetectHumanHandPoseRequest()
            handReq.maximumHandCount = 1
            try? VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: front ? .leftMirrored : .right, options: [:]).perform([handReq])
            var openPalmDetected = false
            if let obs = handReq.results?.first {
                if let wrist = try? obs.recognizedPoint(.wrist), wrist.confidence > 0.35 {
                    let tips: [VNHumanHandPoseObservation.JointName] = [.indexTip, .middleTip, .ringTip, .littleTip]
                    var raisedCount = 0
                    for tipName in tips {
                        if let pt = try? obs.recognizedPoint(tipName), pt.confidence > 0.35 {
                            let dist = hypot(pt.location.x - wrist.location.x, pt.location.y - wrist.location.y)
                            if dist > 0.16 && pt.location.y > wrist.location.y + 0.08 {
                                raisedCount += 1
                            }
                        }
                    }
                    if raisedCount >= 4 { openPalmDetected = true }
                }
            }
            bridge.lock.lock()
            bridge.isDetectingHand = false
            if openPalmDetected { bridge.lastHandTriggerTime = Date() }
            bridge.lock.unlock()

            if openPalmDetected {
                Task { @MainActor [weak self] in
                    guard let self, !self.isCountingDown, !self.isCapturing, !self.isRecordingVideo else { return }
                    self.captureFeedback = "Đã nhận diện giơ tay ✋ · Tự đếm ngược 3 giây!"
                    self.startCountdown(seconds: 3)
                }
            }
        }

        // 3D. #46 Real Spot Light EV & Estimated Kelvin Meter at Tapped Point
        if let devPt = spotDevPt, let viewPt = spotViewPt {
            CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
            var rSum = 0.0, gSum = 0.0, bSum = 0.0, cnt = 0.0
            if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
                let w = CVPixelBufferGetWidth(pixelBuffer)
                let h = CVPixelBufferGetHeight(pixelBuffer)
                let bpr = CVPixelBufferGetBytesPerRow(pixelBuffer)
                let cx = max(6, min(w - 7, Int(devPt.x * CGFloat(w))))
                let cy = max(6, min(h - 7, Int(devPt.y * CGFloat(h))))
                for y in (cy - 5)...(cy + 5) {
                    let row = base.advanced(by: y * bpr).assumingMemoryBound(to: UInt8.self)
                    for x in (cx - 5)...(cx + 5) {
                        let o = x * 4
                        bSum += Double(row[o]) / 255.0
                        gSum += Double(row[o + 1]) / 255.0
                        rSum += Double(row[o + 2]) / 255.0
                        cnt += 1.0
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)
            if cnt > 0 {
                let rm = rSum / cnt, gm = gSum / cnt, bm = bSum / cnt
                let luma = max(0.01, 0.2126 * rm + 0.7152 * gm + 0.0722 * bm)
                let relEV = log2(luma / 0.18) // Relative to 18% middle gray
                let rbRatio = max(0.4, min(2.2, rm / max(0.05, bm)))
                let estK = Int(max(2600, min(8500, (5500.0 / rbRatio).rounded())))
                let evStr = String(format: "%+.1f EV", relEV)
                let kStr = "\(estK)K"
                Task { @MainActor [weak self] in
                    self?.spotMeterViewPoint = viewPt
                    self?.spotMeterEVText = evStr
                    self?.spotMeterKelvinText = kStr
                }
            }
        }

        // 3E. #44 Live AI Framing & Composition Coach Score (Horizon + Exposure + Vision Subject Rule-of-Thirds)
        if shouldRunCoach {
            var score = 100
            var tip = "Bố cục đẹp · Bấm chụp ngay!"
            // 1. Check Horizon levelness
            let tiltDeg = horizonAbs * 180.0 / .pi
            let modTilt = min(tiltDeg, abs(tiltDeg - 90.0))
            if modTilt > 4.5 {
                score -= min(22, Int(modTilt * 2.2))
                tip = String(format: "Nghiêng %.0f° · Cân lại đường chân trời", modTilt)
            }
            // 2. Check frame brightness balance
            CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
            var lSum = 0.0, lCnt = 0.0
            if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
                let w = CVPixelBufferGetWidth(pixelBuffer), h = CVPixelBufferGetHeight(pixelBuffer), bpr = CVPixelBufferGetBytesPerRow(pixelBuffer)
                for y in stride(from: h / 5, to: h * 4 / 5, by: max(1, h / 10)) {
                    let row = base.advanced(by: y * bpr).assumingMemoryBound(to: UInt8.self)
                    for x in stride(from: 0, to: w * 4, by: 48) {
                        lSum += (0.2126 * Double(row[x + 2]) + 0.7152 * Double(row[x + 1]) + 0.0722 * Double(row[x])) / 255.0
                        lCnt += 1.0
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)
            let meanL = lCnt > 0 ? lSum / lCnt : 0.45
            if meanL < 0.16 {
                score -= 16
                tip = "Khung hình hơi tối · Tăng nhẹ EV hoặc bật Chụp Đêm"
            } else if meanL > 0.84 {
                score -= 14
                tip = "Hơi cháy sáng · Kéo giảm nhẹ EV"
            }
            // 3. Vision Face / Saliency placement check
            let faceReq = VNDetectFaceRectanglesRequest()
            try? VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: front ? .leftMirrored : .right, options: [:]).perform([faceReq])
            if let face = faceReq.results?.first {
                let fy = face.boundingBox.midY
                if fy > 0.88 {
                    score -= 15
                    tip = "Hạ nhẹ máy xuống để không cắt sát đỉnh đầu"
                } else if abs(face.boundingBox.midX - 0.33) < 0.14 || abs(face.boundingBox.midX - 0.67) < 0.14 {
                    score = min(99, score + 4)
                    if score >= 88 { tip = "Đúng quy tắc 1/3 · Góc chụp tuyệt đẹp!" }
                }
            }
            let clampedScore = max(45, min(99, score))
            bridge.lock.lock(); bridge.isAnalyzingFraming = false; bridge.lock.unlock()
            Task { @MainActor [weak self] in
                self?.framingCoachScore = clampedScore
                self?.framingCoachTip = tip
            }
        }

        // 4. Live Vision AI Auto-Beautify
        if shouldRunAI {
            let faceReq = VNDetectFaceRectanglesRequest()
            let classifyReq = VNClassifyImageRequest()
            try? VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: front ? .leftMirrored : .right, options: [:]).perform([faceReq, classifyReq])
            let faces = faceReq.results?.count ?? 0
            let labels = (classifyReq.results ?? []).filter { $0.confidence >= 0.25 }.prefix(6).map { $0.identifier.lowercased() }.joined(separator: " ")

            CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
            var avgLuma = 0.5
            if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
                let w = CVPixelBufferGetWidth(pixelBuffer), h = CVPixelBufferGetHeight(pixelBuffer), bpr = CVPixelBufferGetBytesPerRow(pixelBuffer)
                let row = base.advanced(by: (h / 2) * bpr).assumingMemoryBound(to: UInt8.self)
                var sum = 0.0, samples = 0
                for x in stride(from: 0, to: w * 4, by: 32) {
                    sum += (0.2126 * Double(row[x + 2]) + 0.7152 * Double(row[x + 1]) + 0.0722 * Double(row[x])) / 255.0
                    samples += 1
                }
                if samples > 0 { avgLuma = sum / Double(samples) }
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly)

            let isPortrait = faces > 0 || labels.contains("portrait") || labels.contains("person")
            let isDark = avgLuma < 0.28 || labels.contains("night")
            let (sceneLabel, presetID): (String, String) = {
                if isPortrait { return (isDark ? "Chân dung đêm" : "Chân dung", isDark ? "warm_portrait" : "portrait_pro") }
                if isDark { return ("Phố đêm", "urban_night") }
                if labels.contains("sunset") || labels.contains("sunrise") { return ("Hoàng hôn", "golden_hour") }
                if labels.contains("sky") || labels.contains("ocean") || labels.contains("water") { return ("Biển & Trời", "ocean_blue") }
                if labels.contains("forest") || labels.contains("tree") || labels.contains("plant") || labels.contains("nature") { return ("Thiên nhiên", "green_forest") }
                if labels.contains("food") || labels.contains("coffee") || labels.contains("indoor") { return ("Trong nhà", "milky_white") }
                return ("Tối ưu sáng", "pure_light")
            }()

            bridge.lock.lock(); bridge.isAnalyzingAIScene = false; bridge.lock.unlock()
            Task { @MainActor [weak self] in self?.applyDetectedLiveAIScene(label: sceneLabel, presetID: presetID, isPortrait: isPortrait, isDark: isDark) }
        }

        // 5. Crisp 1440px Live GPU Overlay
        if shouldProcessFrame {
            let shouldComputeHist = showHist && (fc % 5 == 0)
            let result = ImageProcessingEngine.shared.processLiveCameraFrame(
                pixelBuffer: pixelBuffer,
                isFrontCamera: front,
                livePreset: livePreset,
                showZebra: zebra,
                showFocusPeaking: peaking,
                showFalseColor: falseColor,
                computeHistogram: shouldComputeHist
            )
            bridge.lock.lock(); bridge.isProcessingFrame = false; bridge.lock.unlock()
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
    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isRecordingVideo = false
            self.videoDurationTimer?.invalidate(); self.videoDurationTimer = nil
            if let error { self.captureFeedback = "Lỗi quay video: \(error.localizedDescription)"; return }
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

// MARK: - Still Photo & HDR 3-Frame Bracketing Delegate

extension CameraService: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let rawData = photo.fileDataRepresentation()
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let error {
                self.captureFeedback = "Lỗi chụp ảnh: \(error.localizedDescription)"
                self.isCapturing = false; self.isCapturingHDRBracket = false
                return
            }

            // HDR 3-Frame Exposure Bracketing Collector
            if self.isCapturingHDRBracket {
                if let rawData, let ui = UIImage(data: rawData) {
                    self.hdrBracketBuffer.append(ui)
                }
                if self.hdrBracketBuffer.count >= 3 {
                    let frames = self.hdrBracketBuffer
                    self.hdrBracketBuffer = []
                    self.isCapturingHDRBracket = false
                    let formula = self.effectiveLiveFormula
                    let cropRatio = self.aspectMask.cropRatio
                    let library = self.photoLibrary

                    Task.detached(priority: .userInitiated) {
                        var fused = ExposureFusionHDR.merge(dark: frames[0], normal: frames[1], bright: frames[2])
                        if let r = cropRatio { fused = ImageProcessingEngine.shared.cropImage(fused, toAspectRatio: r) }
                        if let f = formula, !f.isIdentity {
                            fused = ImageProcessingEngine.shared.render(sourceImage: fused, formula: f, transform: .identity, applyTransform: false)
                        }
                        let data = fused.jpegData(compressionQuality: 0.95)
                        await MainActor.run { [weak self] in
                            self?.isCapturing = false
                            self?.lastCapturedImage = fused
                            self?.lastCapturedData = data
                        }
                        if let data, let library {
                            let res = await library.saveNewPhotoData(data)
                            await MainActor.run { [weak self] in
                                if case .success = res { self?.captureFeedback = "Đã trộn & lưu ảnh HDR 3 mức sáng sắc nét!" }
                            }
                        }
                    }
                }
                return
            }

            // Standard / Burst / Film Roll / Clone / Mirror / Document Scan High-Res Capture
            if let rawData {
                // #17 Disposable Film Roll Unrevealed Shot
                let filmStore = DisposableFilmRollStore.shared
                if filmStore.roll.isActive && !self.documentScanEnabled && !self.cloneModeEnabled {
                    let count = filmStore.recordUnrevealedShot(imageData: rawData)
                    let cap = filmStore.roll.capacity
                    self.captureFeedback = count >= cap
                        ? "Đã chụp đủ cuộn \(count)/\(cap)! Mở Máy Phim để Tráng phim ngay!"
                        : "Cuộn phim \(filmStore.roll.stock.rawValue): \(count)/\(cap) kiểu (đã giấu kín)"
                    self.isCapturing = false
                    return
                }

                // #18 Clone Photo 2-Half Capture
                if self.cloneModeEnabled, let capturedUI = UIImage(data: rawData) {
                    if let firstHalf = self.cloneFirstHalfImage {
                        self.cloneFirstHalfImage = nil
                        let merged = await Task.detached(priority: .userInitiated) {
                            CloneMirrorComposer.mergeClone(leftHalfShot: firstHalf, rightHalfShot: capturedUI)
                        }.value
                        if let merged, let data = merged.jpegData(compressionQuality: 0.95) {
                            self.lastCapturedData = data
                            self.lastCapturedImage = merged
                            if let library = self.photoLibrary, case .success = await library.saveNewPhotoData(data) {
                                self.captureFeedback = "Đã ghép xong Ảnh Nhân Bản (2 bạn trong 1 khung)!"
                            }
                        }
                    } else {
                        self.cloneFirstHalfImage = ImageUtilities.normalizedOrientation(capturedUI)
                        self.captureFeedback = "Đã chụp nửa TRÁI! Giờ hãy di chuyển sang nửa PHẢI rồi bấm chụp!"
                    }
                    self.isCapturing = false
                    return
                }

                var finalData = rawData
                let liveFormula = self.effectiveLiveFormula
                let cropRatio = self.aspectMask.cropRatio
                let wantDocScan = self.documentScanEnabled
                let wantMirror = self.mirrorCamEnabled

                if liveFormula != nil || cropRatio != nil || wantDocScan || wantMirror {
                    let processed: Data? = await Task.detached(priority: .userInitiated) {
                        guard var fullUI = UIImage(data: rawData) else { return nil }
                        if wantDocScan {
                            fullUI = DocumentScanProcessor.scanAndFlatten(fullUI)
                        } else {
                            if wantMirror {
                                fullUI = CloneMirrorComposer.createMirrorSymmetry(from: fullUI, vertical: false)
                            }
                            if let r = cropRatio { fullUI = ImageProcessingEngine.shared.cropImage(fullUI, toAspectRatio: r) }
                            if let f = liveFormula, !f.isIdentity {
                                fullUI = ImageProcessingEngine.shared.render(sourceImage: fullUI, formula: f, transform: .identity, applyTransform: false)
                            }
                        }
                        return fullUI.jpegData(compressionQuality: 0.95)
                    }.value
                    if let processed { finalData = processed }
                }

                self.lastCapturedData = finalData
                if let img = ImageUtilities.downsample(data: finalData, maxPixelSize: 1200) { self.lastCapturedImage = img }
                if let library = self.photoLibrary {
                    let saveRes = await library.saveNewPhotoData(finalData)
                    switch saveRes {
                    case .success:
                        if wantDocScan {
                            self.captureFeedback = "Đã quét & kéo phẳng tài liệu vào Thư viện!"
                        } else if self.aiAutoBeautifyEnabled, let label = self.aiDetectedSceneLabel {
                            self.captureFeedback = "Đã chụp & lưu (\(label))"
                        } else if let preset = self.liveFilterPreset {
                            self.captureFeedback = "Đã chụp & lưu màu \(preset.name)"
                        } else if self.physicalOrientation.isLandscape {
                            self.captureFeedback = "Đã lưu ảnh Khổ Ngang sắc nét vào Thư viện"
                        } else {
                            self.captureFeedback = "Đã lưu ảnh độ phân giải tối đa vào Thư viện"
                        }
                    case .failure(let saveErr):
                        self.captureFeedback = saveErr.localizedDescription
                    }
                }
            }

            self.burstRemaining -= 1
            if self.burstRemaining > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in self?.fireSingleShot() }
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
