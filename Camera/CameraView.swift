import SwiftUI
import PhotosUI

struct CameraView: View {
    @ObservedObject var camera: CameraService
    @ObservedObject var photoLibrary: PhotoLibraryService
    @ObservedObject var preferences: PreferencesStore
    let onOpenGallery: () -> Void
    let onEditCapturedData: (Data) -> Void

    @StateObject private var volumeShutter = VolumeShutterService()
    @StateObject private var voiceShutter = VoiceShutterService()
    @ObservedObject private var filmRollStore = DisposableFilmRollStore.shared
    @State private var guides = CompositionGuidesState()
    @State private var showProControls = false
    @State private var showLiveFilterStrip = false
    @State private var showAutoShootConfig = false
    @State private var showGuidesPopover = false
    @State private var showDualCamSheet = false
    @State private var showFilmRollSheet = false
    @State private var showGhostPicker = false
    @State private var ghostPickerItem: PhotosPickerItem? = nil
    @State private var isTimeLapseBlackout = false
    @State private var customAutoCountText: String = "8"
    @State private var floatingShutterPos: CGPoint = CGPoint(x: 0.84, y: 0.68)
    @State private var activeProTab: ProControlTab = .exposure
    @State private var pinchStartZoom: CGFloat? = nil

    enum ProControlTab: String, CaseIterable {
        case exposure = "Phơi sáng"
        case focus = "Lấy nét"
        case whiteBalance = "Cân bằng"
        case assist = "Trợ lý Pro"
    }

    private let liveCameraPresets: [ColorPreset] = {
        let ids = ["cinema_pro", "teal_orange", "fuji_mood", "tokyo_film", "seoul_soft", "vintage_soul", "street_pro", "classic_noir", "golden_hour", "urban_night"]
        return ids.compactMap { id in PresetLibrary.builtInPresets.first(where: { $0.id == id }) }
    }()

    var body: some View {
        ZStack {
            CamIDTheme.deepBlack.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar

                // Strictly Bounded Viewfinder Container (NEVER expands or jumps layout!)
                GeometryReader { geo in
                    let vfSize = geo.size
                    ZStack {
                        if camera.authorizationStatus == .authorized {
                            CameraPreviewRepresentable(session: camera.session) { devPt, viewPt in
                                camera.focusAndExpose(at: devPt, viewPoint: viewPt, lock: camera.isAEAFlocked)
                                preferences.triggerHaptic(.light)
                            }
                            .frame(width: vfSize.width, height: vfSize.height)

                            // Strictly constrained crisp 1440px live GPU overlay (cannot deform layout!)
                            if camera.needsLiveProcessedOverlay, let liveImg = camera.liveProcessedFrame {
                                Image(uiImage: liveImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: vfSize.width, height: vfSize.height)
                                    .clipped()
                                    .allowsHitTesting(false)
                            }

                            // Cinema Aspect Ratio Mask
                            if camera.captureMode == .photo, let ratio = camera.aspectMask.cropRatio {
                                cinemaAspectMaskOverlay(targetRatio: ratio, in: vfSize)
                                    .allowsHitTesting(false)
                            }

                            // Soft Ring Light for Front Camera Selfie Night Mode
                            if camera.isFrontCamera && camera.selfieRingLight != .off {
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .strokeBorder(camera.selfieRingLight.color, lineWidth: 26)
                                    .shadow(color: camera.selfieRingLight.color.opacity(0.85), radius: 18)
                                    .allowsHitTesting(false)
                            }

                            // #28 Ghost Overlay (Before/After Time Match)
                            if let ghostImg = camera.ghostOverlayImage {
                                Image(uiImage: ghostImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: vfSize.width, height: vfSize.height)
                                    .clipped()
                                    .opacity(camera.ghostOverlayOpacity)
                                    .allowsHitTesting(false)
                            }

                            // #18 Clone Photo Left-Half Ghost Guide
                            if camera.cloneModeEnabled {
                                ZStack {
                                    if let leftHalf = camera.cloneFirstHalfImage {
                                        Image(uiImage: leftHalf)
                                            .resizable().scaledToFill()
                                            .frame(width: vfSize.width, height: vfSize.height)
                                            .clipped()
                                            .mask(HStack(spacing: 0) { Color.white; Color.clear })
                                            .opacity(0.65)
                                    }
                                    Rectangle()
                                        .fill(CamIDTheme.champagneGold)
                                        .frame(width: 1.5, height: vfSize.height)
                                }
                                .allowsHitTesting(false)
                            }

                            // #48 Leica M Rangefinder Framelines (35mm / 50mm / 85mm)
                            if camera.rangefinderFrame != .off {
                                LeicaRangefinderOverlayView(frameline: camera.rangefinderFrame)
                                    .frame(width: vfSize.width, height: vfSize.height)
                            }

                            // #46 Spot Light EV & Kelvin Reticle Readout
                            if camera.spotMeterEnabled, let sp = camera.spotMeterViewPoint {
                                VStack(spacing: 4) {
                                    Circle()
                                        .strokeBorder(CamIDTheme.champagneGold, lineWidth: 1.8)
                                        .frame(width: 26, height: 26)
                                        .overlay(Circle().fill(CamIDTheme.champagneGold).frame(width: 4, height: 4))
                                    Text("\(camera.spotMeterEVText) · \(camera.spotMeterKelvinText)")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(CamIDTheme.deepBlack)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(CamIDTheme.champagneGold, in: Capsule())
                                }
                                .position(x: max(62, min(vfSize.width - 62, sp.x)), y: max(40, min(vfSize.height - 40, sp.y)))
                                .allowsHitTesting(false)
                            }

                            CompositionOverlayView(state: guides, rollRadians: camera.horizonRollRadians)
                                .frame(width: vfSize.width, height: vfSize.height)

                            // Live Pose Guide Overlay
                            if camera.activePoseGuide != .none {
                                PoseGuideOverlayView(pose: camera.activePoseGuide)
                                    .frame(width: vfSize.width, height: vfSize.height)
                            }

                            // 3D Top-Down Flatlay Level (auto appears when pointing phone straight down!)
                            if camera.isFlatlayLevelActive {
                                Flatlay3DLevelView(gravityX: camera.flatlayGravityX, gravityY: camera.flatlayGravityY)
                            }

                            // 3x Focus Loupe (for Macro / Manual Focus precision)
                            if camera.focusLoupeEnabled {
                                FocusLoupeOverlayView(loupeImage: camera.focusLoupeImage)
                                    .position(x: vfSize.width * 0.5, y: vfSize.height * 0.42)
                            }

                            // Floating Movable Shutter Orb (ideal for 1-handed landscape shooting!)
                            if camera.floatingShutterEnabled {
                                Button {
                                    preferences.triggerHaptic(.heavy)
                                    camera.triggerShutter()
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(Color.black.opacity(0.45))
                                            .frame(width: 58, height: 58)
                                        Circle()
                                            .strokeBorder(CamIDTheme.champagneGold, lineWidth: 2.8)
                                            .frame(width: 58, height: 58)
                                        Circle()
                                            .fill(camera.isCapturing ? CamIDTheme.dangerRed : CamIDTheme.pureWhite)
                                            .frame(width: 42, height: 42)
                                    }
                                    .shadow(color: .black.opacity(0.6), radius: 8)
                                }
                                .position(
                                    x: floatingShutterPos.x * vfSize.width,
                                    y: floatingShutterPos.y * vfSize.height
                                )
                                .gesture(
                                    DragGesture()
                                        .onChanged { val in
                                            let nx = max(0.10, min(0.90, val.location.x / max(1, vfSize.width)))
                                            let ny = max(0.14, min(0.84, val.location.y / max(1, vfSize.height)))
                                            floatingShutterPos = CGPoint(x: nx, y: ny)
                                        }
                                )
                            }

                            // Tap-to-focus box
                            if let pt = camera.focusIndicatorPoint {
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(CamIDTheme.champagneGold, lineWidth: 1.6)
                                    .frame(width: 68, height: 68)
                                    .overlay(alignment: .top) {
                                        if camera.isAEAFlocked {
                                            Text("KHÓA AE/AF")
                                                .font(.system(size: 8.5, weight: .bold))
                                                .foregroundStyle(CamIDTheme.deepBlack)
                                                .padding(.horizontal, 5).padding(.vertical, 2)
                                                .background(CamIDTheme.champagneGold, in: Capsule())
                                                .offset(y: -16)
                                        }
                                    }
                                    .position(pt)
                                    .allowsHitTesting(false)
                            }

                            // Countdown & Long Exposure Overlays
                            if camera.isCountingDown {
                                ZStack {
                                    Color.black.opacity(0.35)
                                    VStack(spacing: 8) {
                                        Text("\(camera.remainingCountdown)")
                                            .font(.system(size: 74, weight: .bold, design: .rounded))
                                            .foregroundStyle(CamIDTheme.champagneGold)
                                        Button("Hủy đếm ngược") { camera.cancelCountdown() }
                                            .font(.caption.bold()).foregroundStyle(.white)
                                            .padding(.horizontal, 14).padding(.vertical, 7)
                                            .background(Color.black.opacity(0.65), in: Capsule())
                                    }
                                }
                            }

                            if camera.isRecordingLongExposure {
                                ZStack {
                                    Color.black.opacity(0.28)
                                    VStack(spacing: 10) {
                                        ProgressView(value: camera.longExposureProgress)
                                            .tint(CamIDTheme.champagneGold).frame(width: 180)
                                        Text("Đang phơi sáng lâu · Giữ vững tay...")
                                            .font(.caption.bold()).foregroundStyle(.white)
                                            .padding(.horizontal, 12).padding(.vertical, 6)
                                            .background(Color.black.opacity(0.7), in: Capsule())
                                    }
                                }
                            }

                            // Fixed Top + Bottom HUD inside Viewfinder
                            VStack(spacing: 6) {
                                liveTelemetryBar

                                HStack(spacing: 8) {
                                    if camera.isRecordingVideo {
                                        HStack(spacing: 6) {
                                            Circle().fill(CamIDTheme.dangerRed).frame(width: 8, height: 8)
                                            Text(camera.formattedVideoDuration)
                                                .font(.caption.monospaced().bold()).foregroundStyle(.white)
                                        }
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Color.black.opacity(0.74), in: Capsule())
                                    }

                                    if camera.showFalseColorIRE {
                                        HStack(spacing: 4) {
                                            Circle().fill(Color.purple).frame(width: 6, height: 6)
                                            Circle().fill(Color.green).frame(width: 6, height: 6)
                                            Circle().fill(Color.pink).frame(width: 6, height: 6)
                                            Circle().fill(Color.red).frame(width: 6, height: 6)
                                            Text("IRE")
                                        }
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(Color.black.opacity(0.76), in: Capsule())
                                    }

                                    if voiceShutter.isListening {
                                        HStack(spacing: 4) {
                                            Image(systemName: "waveform")
                                            Text("Giọng nói")
                                        }
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(CamIDTheme.deepBlack)
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(CamIDTheme.champagneGold, in: Capsule())
                                    }

                                    if filmRollStore.roll.isActive {
                                        Button { showFilmRollSheet = true } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "film")
                                                Text("Phim \(filmRollStore.roll.shotFileNames.count)/\(filmRollStore.roll.capacity)")
                                            }
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(CamIDTheme.deepBlack)
                                            .padding(.horizontal, 8).padding(.vertical, 4)
                                            .background(CamIDTheme.champagneGold, in: Capsule())
                                        }
                                    }

                                    if camera.physicalOrientation.isLandscape {
                                        HStack(spacing: 4) {
                                            Image(systemName: "rectangle.landscape.rotate")
                                            Text("NGANG")
                                        }
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(CamIDTheme.deepBlack)
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(CamIDTheme.champagneGold, in: Capsule())
                                    }

                                    if camera.handGestureShutterEnabled {
                                        HStack(spacing: 4) {
                                            Image(systemName: "hand.raised.fill")
                                            Text("Giơ tay ✋")
                                        }
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(CamIDTheme.champagneGold)
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(Color.black.opacity(0.72), in: Capsule())
                                    }

                                    if camera.isRecordingTimeLapse {
                                        HStack(spacing: 6) {
                                            Circle().fill(CamIDTheme.champagneGold).frame(width: 8, height: 8)
                                            Text("Time-Lapse: \(camera.timeLapseFrameCount) khung")
                                                .font(.caption.bold()).foregroundStyle(.white)
                                        }
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(Color.black.opacity(0.74), in: Capsule())

                                        Button {
                                            isTimeLapseBlackout = true
                                        } label: {
                                            Label("Tối màn", systemImage: "moon.zzz.fill")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(CamIDTheme.champagneGold)
                                                .padding(.horizontal, 8).padding(.vertical, 5)
                                                .background(Color.black.opacity(0.78), in: Capsule())
                                        }
                                    }

                                    if camera.aiAutoBeautifyEnabled {
                                        HStack(spacing: 4) {
                                            Image(systemName: "sparkles").foregroundStyle(CamIDTheme.champagneGold)
                                            Text(camera.aiDetectedSceneLabel ?? "AI đang phân tích...")
                                                .font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
                                        }
                                        .padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(Color.black.opacity(0.72), in: Capsule())
                                        .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.55), lineWidth: 0.8))
                                    }

                                    if camera.isAutoShooting {
                                        HStack(spacing: 5) {
                                            Circle().fill(CamIDTheme.deepBlack).frame(width: 7, height: 7)
                                            Text("Auto \(camera.autoShootProgressCount)/\(camera.autoShootTargetCount)")
                                                .font(.system(size: 11, weight: .bold)).foregroundStyle(CamIDTheme.deepBlack)
                                        }
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(CamIDTheme.champagneGold, in: Capsule())
                                    }

                                    Spacer()

                                    if camera.captureMode == .video || camera.clapTriggerEnabled {
                                        micLevelMeterPill
                                    }
                                }

                                if camera.showLiveHistogram {
                                    HStack {
                                        RealHistogramView(histogram: camera.liveHistogram)
                                            .frame(width: 140, height: 56).opacity(0.88)
                                        Spacer()
                                    }
                                }

                                Spacer(minLength: 4)

                                if camera.framingCoachEnabled {
                                    HStack(spacing: 6) {
                                        Text("\(camera.framingCoachScore)/100")
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundStyle(CamIDTheme.deepBlack)
                                            .padding(.horizontal, 7).padding(.vertical, 3)
                                            .background(camera.framingCoachScore >= 85 ? CamIDTheme.champagneGold : Color.white, in: Capsule())
                                        Text(camera.framingCoachTip)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Color.black.opacity(0.72), in: Capsule())
                                }

                                if let feedback = camera.captureFeedback {
                                    Text(feedback)
                                        .font(.caption.weight(.medium)).foregroundStyle(CamIDTheme.pureWhite)
                                        .padding(.horizontal, 12).padding(.vertical, 5)
                                        .background(Color.black.opacity(0.76), in: Capsule())
                                }

                                // Sleek Non-Overlapping Precision Zoom Dial
                                ZoomDialView(
                                    currentZoom: camera.currentDisplayZoom,
                                    minZoom: camera.minDisplayZoom,
                                    maxZoom: camera.maxDisplayZoom,
                                    quickStops: camera.quickZoomStops
                                ) { newZoom in
                                    camera.setDisplayZoom(newZoom)
                                }
                                .padding(.bottom, 4)
                            }
                            .padding(11)
                            .frame(width: vfSize.width, height: vfSize.height)
                        } else {
                            permissionFallbackCard
                        }
                    }
                    .frame(width: vfSize.width, height: vfSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .contentShape(Rectangle())
                    .gesture(
                        MagnificationGesture()
                            .onChanged { val in
                                if pinchStartZoom == nil { pinchStartZoom = camera.currentDisplayZoom }
                                if let base = pinchStartZoom { camera.setDisplayZoom(base * val) }
                            }
                            .onEnded { _ in pinchStartZoom = nil }
                    )
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Dedicated Stable Feature Strip OUTSIDE viewfinder (zero overlap with Zoom Dial!)
                cameraFeaturePillStrip

                if showAutoShootConfig {
                    autoShootConfigDrawer.transition(.opacity)
                }
                if showLiveFilterStrip {
                    liveFilterPickerStrip.transition(.opacity)
                }
                if showProControls {
                    proControlDrawer.transition(.opacity)
                }

                modeSwitcherStrip
                bottomShutterBar
            }

            // OLED Power-Saving Blackout Overlay while recording long Time-Lapse
            if isTimeLapseBlackout && camera.isRecordingTimeLapse {
                Color.black
                    .ignoresSafeArea()
                    .overlay {
                        VStack(spacing: 14) {
                            Circle()
                                .fill(CamIDTheme.dangerRed.opacity(0.75))
                                .frame(width: 10, height: 10)
                            Text("Đang quay Time-Lapse · \(camera.timeLapseFrameCount) khung")
                                .font(.caption.monospaced())
                                .foregroundStyle(Color.white.opacity(0.45))
                            Text("Chạm màn hình để đánh thức")
                                .font(.caption2)
                                .foregroundStyle(Color.white.opacity(0.30))
                        }
                    }
                    .onTapGesture {
                        isTimeLapseBlackout = false
                    }
            }
        }
        .onAppear {
            guides.ruleOfThirds = preferences.defaultShowRuleOfThirds
            guides.horizon = preferences.defaultShowHorizon
            customAutoCountText = "\(camera.autoShootTargetCount)"
            camera.bind(photoLibrary: photoLibrary)
            camera.checkPermissionAndStart()
            volumeShutter.onVolumeShutter = { [weak camera] in
                camera?.triggerShutter()
            }
            voiceShutter.onTriggerShutter = { [weak camera] in
                camera?.captureFeedback = "Đã nghe lệnh giọng nói · Chụp!"
                camera?.triggerShutter()
            }
            if camera.volumeShutterEnabled { volumeShutter.start() }
        }
        .onDisappear {
            volumeShutter.stop()
            voiceShutter.stopListening()
            camera.stopSession()
        }
        .onChange(of: ghostPickerItem) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self),
                   let ui = ImageUtilities.downsample(data: d, maxPixelSize: 1200) {
                    camera.ghostOverlayImage = ui
                    camera.captureFeedback = "Đã bật lớp chồng Bóng Ma · Căn khớp góc rồi chụp!"
                }
                ghostPickerItem = nil
            }
        }
        .onChange(of: camera.volumeShutterEnabled) { _, enabled in
            if enabled { volumeShutter.start() } else { volumeShutter.stop() }
        }
        .onChange(of: camera.isRecordingTimeLapse) { _, rec in
            if !rec { isTimeLapseBlackout = false }
        }
        .onChange(of: camera.liveFilterPreset) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.liveCameraProfile) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.showZebraStripes) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.showFocusPeaking) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.showFalseColorIRE) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.showLiveHistogram) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.handGestureShutterEnabled) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.focusLoupeEnabled) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.framingCoachEnabled) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.spotMeterEnabled) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.preCaptureEnabled) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.clapTriggerEnabled) { _, _ in camera.updateAudioMonitorState() }
        .onChange(of: camera.selfieRingLight) { _, _ in camera.updateRingLightBrightness() }
        .photosPicker(isPresented: $showGhostPicker, selection: $ghostPickerItem, matching: .images)
        .sheet(isPresented: $showGuidesPopover) { compositionAssistantSheet }
        .sheet(isPresented: $showFilmRollSheet) {
            DisposableFilmRollSheet(store: filmRollStore, photoLibrary: photoLibrary)
        }
        .sheet(isPresented: $camera.showPreCapturePicker) {
            PreCapturePickerSheet(frames: camera.preCaptureCapturedFrames, photoLibrary: photoLibrary, onEditImage: onEditCapturedData)
        }
        .sheet(isPresented: $showDualCamSheet, onDismiss: {
            camera.checkPermissionAndStart()
        }) {
            DualCamSheetView(photoLibrary: photoLibrary)
        }
        .sheet(isPresented: $camera.showAutoShootReview) {
            AutoShootReviewSheet(
                shots: camera.autoShootReviewShots,
                onConfirmKeep: { kept in camera.confirmAutoShootSelection(keptShots: kept) },
                onDiscardAll: { camera.discardAllAutoShootShots() }
            )
        }
    }

    // MARK: - Stable Feature Pill Strip (Below Viewfinder — Never Covers Zoom!)

    private var cameraFeaturePillStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    camera.aiAutoBeautifyEnabled.toggle()
                    camera.syncLiveOverlaySettings()
                    preferences.triggerHaptic(.medium)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                        Text("AI Tự Đẹp")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(camera.aiAutoBeautifyEnabled ? CamIDTheme.deepBlack : CamIDTheme.champagneGold)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(camera.aiAutoBeautifyEnabled ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.45), lineWidth: 0.8))
                }

                if camera.captureMode == .photo {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showAutoShootConfig.toggle()
                            if showAutoShootConfig { showLiveFilterStrip = false; showProControls = false }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bolt.circle.fill")
                            Text(camera.autoShootEnabled ? "Auto \(camera.autoShootTargetCount) ảnh" : "Auto Chụp")
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(camera.autoShootEnabled || showAutoShootConfig ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(camera.autoShootEnabled || showAutoShootConfig ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                    }

                    // Night Stack Pro Toggle
                    Button {
                        camera.nightStackEnabled.toggle()
                        if camera.nightStackEnabled { camera.documentScanEnabled = false }
                        preferences.triggerHaptic(.light)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "moon.stars.fill")
                            Text("Chụp Đêm")
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(camera.nightStackEnabled ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(camera.nightStackEnabled ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                    }

                    // Vision Document Scan Toggle
                    Button {
                        camera.documentScanEnabled.toggle()
                        if camera.documentScanEnabled { camera.nightStackEnabled = false }
                        preferences.triggerHaptic(.light)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.viewfinder.fill")
                            Text("Quét Tài Liệu")
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(camera.documentScanEnabled ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(camera.documentScanEnabled ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                    }
                }

                // Live Pose Guide Picker
                Menu {
                    ForEach(CameraPoseGuide.allCases) { pose in
                        Button(pose.rawValue) { camera.activePoseGuide = pose }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "figure.stand")
                        Text(camera.activePoseGuide == .none ? "Tạo dáng" : camera.activePoseGuide.rawValue)
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(camera.activePoseGuide != .none ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(camera.activePoseGuide != .none ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                }

                // Flagship Modes Menu (#37 Crowd Eraser, #38 Pre-Capture, #29 Light Trails, #17 Film Roll, #18 Clone/Mirror, #28 Ghost)
                Menu {
                    Button {
                        camera.crowdEraserEnabled.toggle()
                        if camera.crowdEraserEnabled { camera.preCaptureEnabled = false; camera.lightPaintingEnabled = false }
                    } label: {
                        Label(camera.crowdEraserEnabled ? "✓ Xóa Đám Đông (Đang bật)" : "Xóa Đám Đông Du Lịch", systemImage: "person.2.slash")
                    }
                    Button {
                        camera.preCaptureEnabled.toggle()
                        if camera.preCaptureEnabled { camera.crowdEraserEnabled = false; camera.lightPaintingEnabled = false }
                    } label: {
                        Label(camera.preCaptureEnabled ? "✓ Quay Ngược Thời Gian (15 khung)" : "Quay Ngược Thời Gian (Pre-Capture)", systemImage: "clock.arrow.circlepath")
                    }
                    Button {
                        camera.lightPaintingEnabled.toggle()
                        if camera.lightPaintingEnabled { camera.crowdEraserEnabled = false; camera.preCaptureEnabled = false }
                    } label: {
                        Label(camera.lightPaintingEnabled ? "✓ Vẽ Ánh Sáng / Vệt Sao (Đang bật)" : "Vẽ Ánh Sáng & Vệt Sao Đêm", systemImage: "sparkles")
                    }
                    Divider()
                    Button { showFilmRollSheet = true } label: {
                        Label(filmRollStore.roll.isActive ? "Cuộn Phim (\(filmRollStore.roll.shotFileNames.count)/\(filmRollStore.roll.capacity)) · Tráng phim" : "Máy Phim Cổ Điển (12/24/36 kiểu)", systemImage: "film.stack")
                    }
                    Button {
                        camera.cloneModeEnabled.toggle()
                        camera.cloneFirstHalfImage = nil
                    } label: {
                        Label(camera.cloneModeEnabled ? "✓ Chụp Nhân Bản 2 Nửa (Đang bật)" : "Chụp Ảnh Nhân Bản (Clone 2 nửa)", systemImage: "person.2.fill")
                    }
                    Button { camera.mirrorCamEnabled.toggle() } label: {
                        Label(camera.mirrorCamEnabled ? "✓ Chụp Phản Chiếu Gương (Đang bật)" : "Chụp Phản Chiếu Gương (Mirror)", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                    }
                    Divider()
                    Menu("Khung ngắm Leica Rangefinder (\(camera.rangefinderFrame.rawValue))") {
                        ForEach(RangefinderFrameline.allCases) { rf in
                            Button(rf.rawValue) { camera.rangefinderFrame = rf }
                        }
                    }
                    if camera.ghostOverlayImage != nil {
                        Button("Tắt lớp Bóng Ma (Ghost Overlay)", role: .destructive) { camera.ghostOverlayImage = nil }
                    } else {
                        Button { showGhostPicker = true } label: {
                            Label("Chồng Ảnh Bóng Ma (Ngày ấy - Bây giờ)", systemImage: "square.on.square.dashed")
                        }
                    }
                } label: {
                    let anyFlagship = camera.crowdEraserEnabled || camera.preCaptureEnabled || camera.lightPaintingEnabled || camera.cloneModeEnabled || camera.mirrorCamEnabled || camera.ghostOverlayImage != nil || filmRollStore.roll.isActive
                    HStack(spacing: 4) {
                        Image(systemName: "crown.fill")
                        Text("Flagship")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(anyFlagship ? CamIDTheme.deepBlack : CamIDTheme.champagneGold)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(anyFlagship ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.5), lineWidth: 0.9))
                }

                // Dual-Cam PiP Button
                Button {
                    camera.stopSession()
                    showDualCamSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.inset.filled.and.person.filled")
                        Text("2 Cam")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(CamIDTheme.pureWhite)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(CamIDTheme.surfaceElevated, in: Capsule())
                }

                if camera.isFrontCamera {
                    Button {
                        let all = SelfieRingLightStyle.allCases
                        if let i = all.firstIndex(of: camera.selfieRingLight) {
                            camera.selfieRingLight = all[(i + 1) % all.count]
                        }
                        preferences.triggerHaptic(.light)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "light.max")
                            Text(camera.selfieRingLight == .off ? "Đèn Selfie" : camera.selfieRingLight.rawValue)
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(camera.selfieRingLight != .off ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(camera.selfieRingLight != .off ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                    }
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showLiveFilterStrip.toggle()
                        if showLiveFilterStrip { showProControls = false; showAutoShootConfig = false }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "camera.filters")
                        Text(camera.liveFilterPreset?.name ?? "Màu trực tiếp")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(camera.liveFilterPreset != nil || showLiveFilterStrip ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(camera.liveFilterPreset != nil || showLiveFilterStrip ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showProControls.toggle()
                        if showProControls { showLiveFilterStrip = false; showAutoShootConfig = false }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "dial.medium.fill")
                        Text("Chuyên sâu")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(showProControls ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(showProControls ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .background(CamIDTheme.deepBlack)
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 7) {
            Button {
                let all = CameraFlashOption.allCases
                if let idx = all.firstIndex(of: camera.flashOption) {
                    camera.flashOption = all[(idx + 1) % all.count]
                }
                preferences.triggerHaptic(.light)
            } label: {
                Image(systemName: camera.flashOption.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(camera.supportsFlash ? (camera.flashOption == .on ? CamIDTheme.champagneGold : CamIDTheme.pureWhite) : CamIDTheme.textMuted)
                    .frame(width: 31, height: 31)
                    .background(CamIDTheme.surfaceElevated, in: Circle())
            }
            .disabled(!camera.supportsFlash)

            if camera.captureMode == .video {
                Button {
                    camera.videoIs4K.toggle()
                    camera.applyVideoFormatSettings()
                } label: {
                    Text(camera.videoIs4K ? "4K" : "1080p")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(CamIDTheme.champagneGold)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(CamIDTheme.surfaceElevated, in: Capsule())
                }

                Menu {
                    ForEach(CameraVideoFPS.allCases) { fps in
                        Button(fps.label) { camera.videoFPS = fps; camera.applyVideoFormatSettings() }
                    }
                } label: {
                    Text("\(camera.videoFPS.rawValue)fps")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(CamIDTheme.pureWhite)
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .background(CamIDTheme.surfaceElevated, in: Capsule())
                }
            } else if camera.captureMode == .timelapse {
                Menu {
                    ForEach([1, 2, 5, 10], id: \.self) { sec in
                        Button("Mỗi \(sec) giây 1 khung") { camera.timeLapseIntervalSeconds = sec }
                    }
                } label: {
                    Text("Nhịp \(camera.timeLapseIntervalSeconds)s")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(CamIDTheme.champagneGold)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(CamIDTheme.surfaceElevated, in: Capsule())
                }
            } else {
                // HDR 3-Frame Bracketing Toggle
                if camera.supportsHDRBracketing {
                    Button {
                        camera.hdrBracketingEnabled.toggle()
                        preferences.triggerHaptic(.light)
                    } label: {
                        Text("HDR")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(camera.hdrBracketingEnabled ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(camera.hdrBracketingEnabled ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                    }
                }

                Menu {
                    ForEach(camera.supportedFormats) { fmt in Button(fmt.rawValue) { camera.captureFormat = fmt } }
                } label: {
                    Text(camera.captureFormat.rawValue)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(CamIDTheme.champagneGold)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(CamIDTheme.surfaceElevated, in: Capsule())
                }

                Menu {
                    ForEach(CameraAspectMask.allCases) { mask in Button(mask.rawValue) { camera.aspectMask = mask } }
                } label: {
                    Text(camera.aspectMask.rawValue)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(camera.aspectMask == .standard43 ? CamIDTheme.pureWhite : CamIDTheme.champagneGold)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(CamIDTheme.surfaceElevated, in: Capsule())
                }

                Button {
                    let opts = [0, 2, 4]
                    if let i = opts.firstIndex(of: camera.longExposureSeconds) {
                        camera.longExposureSeconds = opts[(i + 1) % opts.count]
                    } else { camera.longExposureSeconds = 2 }
                } label: {
                    Text(camera.longExposureSeconds == 0 ? "Phơi" : "\(camera.longExposureSeconds)s")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(camera.longExposureSeconds > 0 ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(camera.longExposureSeconds > 0 ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                }
            }

            Spacer()

            Button {
                let steps = [0, 3, 5, 10]
                if let i = steps.firstIndex(of: camera.countdownSeconds) {
                    camera.countdownSeconds = steps[(i + 1) % steps.count]
                } else { camera.countdownSeconds = 3 }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "timer")
                    Text(camera.countdownSeconds == 0 ? "0s" : "\(camera.countdownSeconds)s")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(camera.countdownSeconds > 0 ? CamIDTheme.champagneGold : CamIDTheme.pureWhite)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(CamIDTheme.surfaceElevated, in: Capsule())
            }

            Button { showGuidesPopover = true } label: {
                Image(systemName: "grid")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(CamIDTheme.pureWhite)
                    .frame(width: 31, height: 31)
                    .background(CamIDTheme.surfaceElevated, in: Circle())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    // MARK: - Turbo Auto-Shoot Drawer

    private var autoShootConfigDrawer: some View {
        VStack(spacing: 10) {
            Toggle(isOn: $camera.autoShootEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto Chụp Siêu Tốc (AI Chấm Điểm Ảnh Đẹp Nhất)")
                        .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                    Text("Chụp liên tục cực nhanh → tự chấm điểm chọn ảnh đẹp nhất & xóa sạch ảnh thừa")
                        .font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                }
            }
            .tint(CamIDTheme.champagneGold)

            if camera.autoShootEnabled {
                HStack(spacing: 8) {
                    Text("Số ảnh (tự nhập 1–100):").font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                    Spacer()
                    TextField("Số ảnh", text: $customAutoCountText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .font(.caption.monospaced().bold())
                        .foregroundStyle(CamIDTheme.champagneGold)
                        .frame(width: 56, height: 30)
                        .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(CamIDTheme.champagneGold.opacity(0.45), lineWidth: 1))
                        .onChange(of: customAutoCountText) { _, newVal in
                            let digits = newVal.filter { $0.isNumber }
                            if digits != newVal { customAutoCountText = digits }
                            if let n = Int(digits) {
                                camera.autoShootTargetCount = max(1, min(100, n))
                            }
                        }
                    Stepper("", value: Binding(
                        get: { camera.autoShootTargetCount },
                        set: { val in
                            let clamped = max(1, min(100, val))
                            camera.autoShootTargetCount = clamped
                            customAutoCountText = "\(clamped)"
                        }
                    ), in: 1...100).labelsHidden()
                }

                HStack(spacing: 6) {
                    ForEach([5, 10, 15, 25, 40, 60], id: \.self) { cnt in
                        Button("\(cnt)") {
                            camera.autoShootTargetCount = cnt
                            customAutoCountText = "\(cnt)"
                        }
                        .font(.caption.bold())
                        .foregroundStyle(camera.autoShootTargetCount == cnt ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                        .background(camera.autoShootTargetCount == cnt ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                    }
                }

                HStack {
                    Text("Tốc độ chụp:").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                    Spacer()
                    Picker("Tốc độ", selection: $camera.autoShootInterval) {
                        Text("Siêu tốc").tag(0.14)
                        Text("Nhanh").tag(0.28)
                        Text("Vừa").tag(0.55)
                    }
                    .pickerStyle(.segmented).frame(width: 215)
                }
            }
        }
        .padding(12)
        .background(CamIDTheme.charcoalBlack)
        .overlay(Rectangle().frame(height: 0.8).foregroundStyle(Color.white.opacity(0.08)), alignment: .top)
    }

    // MARK: - Mode Switcher (Ảnh ↔ Video ↔ Time-Lapse)

    private var modeSwitcherStrip: some View {
        HStack(spacing: 20) {
            ForEach(CameraCaptureMode.allCases) { mode in
                Button {
                    camera.switchCaptureMode(to: mode)
                    preferences.triggerHaptic(.light)
                } label: {
                    Text(mode.rawValue.uppercased())
                        .font(.system(size: 11, weight: camera.captureMode == mode ? .bold : .medium))
                        .tracking(0.8)
                        .foregroundStyle(camera.captureMode == mode ? CamIDTheme.champagneGold : CamIDTheme.textSecondary)
                }
            }
        }
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
        .background(CamIDTheme.deepBlack)
    }

    private func cinemaAspectMaskOverlay(targetRatio: CGFloat, in size: CGSize) -> some View {
        let frameH = min(size.height, size.width / targetRatio)
        let barH = max(0, (size.height - frameH) / 2)
        return VStack(spacing: 0) {
            Color.black.opacity(0.68).frame(height: barH)
            Rectangle().stroke(CamIDTheme.champagneGold.opacity(0.45), lineWidth: 0.8)
            Color.black.opacity(0.68).frame(height: barH)
        }
        .frame(width: size.width, height: size.height)
    }

    private var micLevelMeterPill: some View {
        HStack(spacing: 4) {
            Image(systemName: camera.clapTriggerEnabled ? "hands.clap.fill" : "mic.fill")
                .font(.system(size: 10)).foregroundStyle(CamIDTheme.champagneGold)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2))
                    Capsule().fill(camera.liveMicLevel > 0.78 ? CamIDTheme.dangerRed : CamIDTheme.champagneGold)
                        .frame(width: max(3, g.size.width * CGFloat(camera.liveMicLevel)))
                }
            }
            .frame(width: 42, height: 6)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color.black.opacity(0.68), in: Capsule())
    }

    private var liveTelemetryBar: some View {
        HStack(spacing: 7) {
            telemetryBadge(label: "ISO", value: camera.liveISO > 0 ? "\(Int(camera.liveISO.rounded()))" : "--")
            telemetryBadge(label: "TỐC ĐỘ", value: camera.formattedLiveShutter)
            telemetryBadge(label: "EV", value: String(format: "%+.1f", camera.liveEV))
            Spacer()
            Button {
                camera.toggleAEAFLock()
                preferences.triggerHaptic(.medium)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: camera.isAEAFlocked ? "lock.fill" : "lock.open")
                    Text("Khóa sáng")
                }
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(camera.isAEAFlocked ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(camera.isAEAFlocked ? CamIDTheme.champagneGold : Color.black.opacity(0.55), in: Capsule())
            }
        }
    }

    private func telemetryBadge(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 8, weight: .bold)).foregroundStyle(CamIDTheme.textSecondary)
            Text(value).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(CamIDTheme.pureWhite)
        }
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(Color.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var liveFilterPickerStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("XEM TRƯỚC BỘ MÀU & HỆ MÀU MÁY ẢNH (LIVE 3D LUT)")
                    .font(.caption2.bold()).foregroundStyle(CamIDTheme.champagneGold)
                Spacer()
                Button("Đóng") { showLiveFilterStrip = false }.font(.caption2.bold()).foregroundStyle(CamIDTheme.textSecondary)
            }
            .padding(.horizontal, 14)

            // #41 Flagship Camera Science Live Row (Fuji / Leica / Ricoh / Hasselblad / Portra)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(FlagshipCameraProfile.allCases) { prof in
                        let sel = camera.liveCameraProfile == prof
                        Button { camera.liveCameraProfile = prof } label: {
                            Text(prof == .none ? "Hệ màu: Tắt" : prof.shortLabel)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(sel ? CamIDTheme.deepBlack : CamIDTheme.champagneGold)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(sel ? CamIDTheme.champagneGold : CamIDTheme.deepBlack, in: Capsule())
                                .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.4), lineWidth: 0.8))
                        }
                    }
                }
                .padding(.horizontal, 14)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { camera.liveFilterPreset = nil } label: {
                        Text("Nguyên bản")
                            .font(.caption.bold())
                            .foregroundStyle(camera.liveFilterPreset == nil ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(camera.liveFilterPreset == nil ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                    }
                    ForEach(liveCameraPresets) { preset in
                        let selected = (camera.liveFilterPreset?.id == preset.id)
                        Button { camera.liveFilterPreset = preset } label: {
                            HStack(spacing: 6) {
                                Circle().fill(preset.accentColor).frame(width: 8, height: 8)
                                Text(preset.name).font(.caption.bold())
                            }
                            .foregroundStyle(selected ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(selected ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                        }
                    }
                }
                .padding(.horizontal, 14)
            }
        }
        .padding(.vertical, 9)
        .background(CamIDTheme.charcoalBlack)
    }

    private var proControlDrawer: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                ForEach(ProControlTab.allCases, id: \.self) { tab in
                    Button { activeProTab = tab } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(activeProTab == tab ? CamIDTheme.deepBlack : CamIDTheme.textSecondary)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(activeProTab == tab ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                    }
                }
            }

            switch activeProTab {
            case .exposure:
                VStack(spacing: 7) {
                    HStack {
                        Text("Bù sáng EV").font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                        Spacer()
                        Text(String(format: "%+.1f EV", camera.evBias)).font(.caption.monospaced()).foregroundStyle(CamIDTheme.champagneGold)
                        Button("Tự động") { camera.resetAutoExposure() }.font(.caption2.bold()).foregroundStyle(CamIDTheme.textSecondary)
                    }
                    Slider(value: Binding(get: { Double(camera.evBias) }, set: { camera.applyEVBias(Float($0)) }), in: Double(camera.minEV)...Double(camera.maxEV))
                        .tint(CamIDTheme.champagneGold)
                    if camera.supportsManualExposure {
                        HStack {
                            Text("ISO (\(Int(camera.minISO))–\(Int(camera.maxISO)))").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                            Spacer()
                            Text("\(Int(camera.manualISO))").font(.caption.monospaced()).foregroundStyle(CamIDTheme.pureWhite)
                        }
                        Slider(value: Binding(get: { Double(camera.manualISO) }, set: { camera.applyManualExposure(iso: Float($0), shutterSeconds: camera.manualShutterSeconds) }), in: Double(camera.minISO)...Double(camera.maxISO))
                            .tint(CamIDTheme.champagneGold)
                        HStack {
                            Text("Màn trập").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                            Spacer()
                            Text(camera.formatShutter(camera.manualShutterSeconds)).font(.caption.monospaced()).foregroundStyle(CamIDTheme.pureWhite)
                        }
                        Slider(value: Binding(get: { camera.manualShutterSeconds }, set: { camera.applyManualExposure(iso: camera.manualISO, shutterSeconds: $0) }), in: camera.minShutterSeconds...min(0.25, camera.maxShutterSeconds))
                            .tint(CamIDTheme.champagneGold)
                    }
                }
            case .focus:
                if camera.supportsManualFocus {
                    VStack(spacing: 7) {
                        HStack {
                            Text("Lấy nét thủ công").font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                            Spacer()
                            Text(String(format: "%.2f", camera.manualFocusPosition)).font(.caption.monospaced()).foregroundStyle(CamIDTheme.champagneGold)
                            Button("Tự động") { camera.resetAutoFocus() }.font(.caption2.bold()).foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Slider(value: Binding(get: { Double(camera.manualFocusPosition) }, set: { camera.applyManualFocus(Float($0)) }), in: 0.0...1.0).tint(CamIDTheme.champagneGold)
                        Toggle("Viền báo đúng nét (Focus Peaking)", isOn: $camera.showFocusPeaking)
                            .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite).tint(CamIDTheme.champagneGold)
                    }
                } else {
                    Text("Cảm biến hiện tại không hỗ trợ khóa nét thủ công.").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                }
            case .whiteBalance:
                if camera.supportsManualWhiteBalance {
                    VStack(spacing: 7) {
                        HStack {
                            Text("Nhiệt độ màu (Kelvin)").font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                            Spacer()
                            Text("\(Int(camera.whiteBalanceKelvin))K").font(.caption.monospaced()).foregroundStyle(CamIDTheme.champagneGold)
                            Button("Tự động") { camera.resetAutoWhiteBalance() }.font(.caption2.bold()).foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Slider(value: Binding(get: { Double(camera.whiteBalanceKelvin) }, set: { camera.applyWhiteBalance(kelvin: Float($0), tint: camera.whiteBalanceTint) }), in: 2500...8500).tint(CamIDTheme.champagneGold)
                        HStack {
                            Text("Sắc độ (Tint)").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                            Spacer()
                            Text("\(Int(camera.whiteBalanceTint))").font(.caption.monospaced()).foregroundStyle(CamIDTheme.pureWhite)
                        }
                        Slider(value: Binding(get: { Double(camera.whiteBalanceTint) }, set: { camera.applyWhiteBalance(kelvin: camera.whiteBalanceKelvin, tint: Float($0)) }), in: -100...100).tint(CamIDTheme.champagneGold)
                    }
                } else {
                    Text("Camera hiện tại không hỗ trợ cân bằng trắng thủ công.").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                }
            case .assist:
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        Toggle("Chụp bằng Giọng nói TV (\"Chụp đi\")", isOn: Binding(
                            get: { voiceShutter.isListening },
                            set: { on in if on { voiceShutter.startListening() } else { voiceShutter.stopListening() } }
                        ))
                        Toggle("Trợ lý chấm điểm bố cục AI (Live Coach)", isOn: $camera.framingCoachEnabled)
                        Toggle("Đo sáng điểm EV & Độ K tại điểm chạm", isOn: $camera.spotMeterEnabled)
                        Toggle("Bản đồ sáng ARRI/RED (False Color IRE)", isOn: $camera.showFalseColorIRE)
                        Toggle("Chụp bằng Giơ Tay ✋ (Vision)", isOn: $camera.handGestureShutterEnabled)
                        Toggle("Kính lúp lấy nét 3× (Focus Loupe)", isOn: $camera.focusLoupeEnabled)
                        Toggle("Nút chụp nổi di chuyển (1 tay)", isOn: $camera.floatingShutterEnabled)
                        Toggle("Chụp bằng phím Âm lượng iPhone", isOn: $camera.volumeShutterEnabled)
                        Toggle("Biểu đồ ánh sáng trực tiếp (Histogram)", isOn: $camera.showLiveHistogram)
                        Toggle("Cảnh báo vùng cháy sáng (Zebra)", isOn: $camera.showZebraStripes)
                        Toggle("Viền nổi vùng nét (Focus Peaking)", isOn: $camera.showFocusPeaking)
                        Toggle("Chống rung thông minh (Gyro Anti-Shake)", isOn: $camera.antiShakeEnabled)
                        Toggle("Chụp bằng tiếng vỗ tay (Audio Trigger)", isOn: $camera.clapTriggerEnabled)
                    }
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite).tint(CamIDTheme.champagneGold)
                }
                .frame(maxHeight: 165)
            }
        }
        .padding(12)
        .background(CamIDTheme.charcoalBlack)
        .overlay(Rectangle().frame(height: 0.8).foregroundStyle(Color.white.opacity(0.08)), alignment: .top)
    }

    private var bottomShutterBar: some View {
        HStack {
            Button {
                if let data = camera.lastCapturedData { onEditCapturedData(data) } else { onOpenGallery() }
            } label: {
                ZStack {
                    if let thumb = camera.lastCapturedImage ?? photoLibrary.lastCapturedThumbnail {
                        Image(uiImage: thumb).resizable().scaledToFill()
                            .frame(width: 46, height: 46).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CamIDTheme.surfaceElevated)
                            .frame(width: 46, height: 46).overlay(Image(systemName: "photo").foregroundStyle(CamIDTheme.textSecondary))
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CamIDTheme.champagneGold.opacity(0.5), lineWidth: 1))
            }

            Spacer()

            Button {
                preferences.triggerHaptic(.heavy)
                camera.triggerShutter()
            } label: {
                ZStack {
                    Circle().strokeBorder(CamIDTheme.champagneGold, lineWidth: 3.5).frame(width: 68, height: 68)

                    if camera.captureMode == .video || camera.captureMode == .timelapse {
                        let recording = camera.isRecordingVideo || camera.isRecordingTimeLapse
                        RoundedRectangle(cornerRadius: recording ? 8 : 28)
                            .fill(CamIDTheme.dangerRed)
                            .frame(width: recording ? 28 : 54, height: recording ? 28 : 54)
                            .animation(.spring(response: 0.25), value: recording)
                    } else {
                        Circle()
                            .fill((camera.isCountingDown || camera.isRecordingLongExposure || camera.isAutoShooting) ? CamIDTheme.dangerRed : CamIDTheme.pureWhite)
                            .frame(width: camera.isCapturing ? 48 : 56, height: camera.isCapturing ? 48 : 56)
                            .animation(.spring(response: 0.2), value: camera.isCapturing)
                    }
                }
            }

            Spacer()

            Button {
                preferences.triggerHaptic(.medium)
                camera.flipCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(CamIDTheme.pureWhite)
                    .rotationEffect(.degrees(camera.hudRotationDegrees))
                    .animation(.easeInOut(duration: 0.25), value: camera.hudRotationDegrees)
                    .frame(width: 46, height: 46)
                    .background(CamIDTheme.surfaceElevated, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            }
            .disabled(camera.isRecordingVideo || camera.isRecordingTimeLapse)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 8)
        .background(CamIDTheme.deepBlack)
    }

    private var compositionAssistantSheet: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                List {
                    Section("Trợ lý bố cục trên khung ngắm") {
                        Toggle("Quy tắc 1/3", isOn: $guides.ruleOfThirds)
                        Toggle("Đường chân trời (Cảm biến nghiêng)", isOn: $guides.horizon)
                        Toggle("Đường chéo động", isOn: $guides.diagonals)
                        Toggle("Tỷ lệ vàng (Phi)", isOn: $guides.goldenRatio)
                        Toggle("Khung hình trung tâm", isOn: $guides.centerFrame)
                        Toggle("Đường dẫn thị giác", isOn: $guides.leadingLines)
                    }
                    .listRowBackground(CamIDTheme.surfaceElevated)
                    .tint(CamIDTheme.champagneGold)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Trợ lý bố cục")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { showGuidesPopover = false }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }

    private var permissionFallbackCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.viewfinder").font(.system(size: 48)).foregroundStyle(CamIDTheme.champagneGold)
            Text("Cho phép quyền Máy ảnh").font(.title3.bold()).foregroundStyle(CamIDTheme.pureWhite)
            Text(camera.hardwareNotice ?? "CamID cần quyền truy cập máy ảnh để chụp ảnh & quay phim chuyên nghiệp.")
                .font(.subheadline).foregroundStyle(CamIDTheme.textSecondary).multilineTextAlignment(.center).padding(.horizontal, 24)
            ChampagnePrimaryButton(title: "Mở Cài đặt iPhone", icon: "gearshape") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .frame(maxWidth: 240)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CamIDTheme.charcoalBlack)
    }
}
