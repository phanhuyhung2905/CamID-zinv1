import SwiftUI

struct CameraView: View {
    @ObservedObject var camera: CameraService
    @ObservedObject var photoLibrary: PhotoLibraryService
    @ObservedObject var preferences: PreferencesStore
    let onOpenGallery: () -> Void
    let onEditCapturedData: (Data) -> Void

    @State private var guides = CompositionGuidesState()
    @State private var showProControls = false
    @State private var showLiveFilterStrip = false
    @State private var showGuidesPopover = false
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

                // Main Camera Viewfinder
                ZStack {
                    if camera.authorizationStatus == .authorized {
                        CameraPreviewRepresentable(session: camera.session) { devPt, viewPt in
                            camera.focusAndExpose(at: devPt, viewPoint: viewPt, lock: camera.isAEAFlocked)
                            preferences.triggerHaptic(.light)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

                        // Live GPU Overlay (Live Preset LUT / Focus Peaking / Zebra Stripes)
                        if camera.needsLiveProcessedOverlay, let liveImg = camera.liveProcessedFrame {
                            Image(uiImage: liveImg)
                                .resizable()
                                .scaledToFill()
                                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .allowsHitTesting(false)
                        }

                        CompositionOverlayView(state: guides, rollRadians: camera.horizonRollRadians)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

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
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(CamIDTheme.champagneGold, in: Capsule())
                                            .offset(y: -16)
                                    }
                                }
                                .position(pt)
                                .allowsHitTesting(false)
                        }

                        // Live Countdown Overlay
                        if camera.isCountingDown {
                            ZStack {
                                Color.black.opacity(0.35)
                                VStack(spacing: 8) {
                                    Text("\(camera.remainingCountdown)")
                                        .font(.system(size: 78, weight: .bold, design: .rounded))
                                        .foregroundStyle(CamIDTheme.champagneGold)
                                    Button("Hủy đếm ngược") { camera.cancelCountdown() }
                                        .font(.caption.bold())
                                        .foregroundStyle(CamIDTheme.pureWhite)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                        .background(Color.black.opacity(0.65), in: Capsule())
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }

                        // Handheld Long Exposure Progress Overlay
                        if camera.isRecordingLongExposure {
                            ZStack {
                                Color.black.opacity(0.28)
                                VStack(spacing: 10) {
                                    ProgressView(value: camera.longExposureProgress)
                                        .tint(CamIDTheme.champagneGold)
                                        .frame(width: 180)
                                    Text("Đang phơi sáng lâu · Giữ vững tay...")
                                        .font(.caption.bold())
                                        .foregroundStyle(CamIDTheme.pureWhite)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Color.black.opacity(0.7), in: Capsule())
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }

                        // Viewfinder HUD (Top Telemetry + Live Histogram, Bottom Rotary Zoom Dial & Pro Toggles)
                        VStack(spacing: 8) {
                            liveTelemetryBar

                            // Floating Live RGB Histogram Widget
                            if camera.showLiveHistogram {
                                HStack {
                                    RealHistogramView(histogram: camera.liveHistogram)
                                        .frame(width: 148, height: 64)
                                        .opacity(0.88)
                                    Spacer()
                                }
                            }

                            Spacer()

                            if let feedback = camera.captureFeedback {
                                Text(feedback)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.black.opacity(0.75), in: Capsule())
                            }

                            // Rotary Zoom Wheel Dial (just like native iPhone Camera!)
                            ZoomDialView(
                                currentZoom: camera.currentDisplayZoom,
                                minZoom: camera.minDisplayZoom,
                                maxZoom: camera.maxDisplayZoom,
                                quickStops: camera.quickZoomStops
                            ) { newZoom in
                                camera.setDisplayZoom(newZoom)
                            }

                            // Quick Pro / Live Filter Strip Toggles
                            HStack(spacing: 8) {
                                Button {
                                    withAnimation(.spring(response: 0.28)) {
                                        showLiveFilterStrip.toggle()
                                        if showLiveFilterStrip { showProControls = false }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "camera.filters")
                                        Text(camera.liveFilterPreset?.name ?? "Màu trực tiếp")
                                            .lineLimit(1)
                                    }
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(camera.liveFilterPreset != nil || showLiveFilterStrip ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(camera.liveFilterPreset != nil || showLiveFilterStrip ? CamIDTheme.champagneGold : Color.black.opacity(0.65), in: Capsule())
                                }

                                Spacer()

                                Button {
                                    withAnimation(.spring(response: 0.28)) {
                                        showProControls.toggle()
                                        if showProControls { showLiveFilterStrip = false }
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "dial.medium.fill")
                                        Text("Chuyên sâu")
                                    }
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(showProControls ? CamIDTheme.deepBlack : CamIDTheme.champagneGold)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(showProControls ? CamIDTheme.champagneGold : Color.black.opacity(0.68), in: Capsule())
                                    .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.5), lineWidth: 0.9))
                                }
                            }
                        }
                        .padding(12)
                    } else {
                        permissionFallbackCard
                    }
                }
                .padding(.horizontal, 8)
                .frame(maxHeight: .infinity)
                .gesture(
                    MagnificationGesture()
                        .onChanged { val in
                            if pinchStartZoom == nil { pinchStartZoom = camera.currentDisplayZoom }
                            if let base = pinchStartZoom {
                                camera.setDisplayZoom(base * val)
                            }
                        }
                        .onEnded { _ in pinchStartZoom = nil }
                )

                if showLiveFilterStrip {
                    liveFilterPickerStrip
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if showProControls {
                    proControlDrawer
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                bottomShutterBar
            }
            .padding(.bottom, 76)
        }
        .onAppear {
            guides.ruleOfThirds = preferences.defaultShowRuleOfThirds
            guides.horizon = preferences.defaultShowHorizon
            camera.bind(photoLibrary: photoLibrary)
            camera.checkPermissionAndStart()
        }
        .onDisappear {
            camera.stopSession()
        }
        .onChange(of: camera.liveFilterPreset) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.showZebraStripes) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.showFocusPeaking) { _, _ in camera.syncLiveOverlaySettings() }
        .onChange(of: camera.showLiveHistogram) { _, _ in camera.syncLiveOverlaySettings() }
        .sheet(isPresented: $showGuidesPopover) {
            compositionAssistantSheet
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                let all = CameraFlashOption.allCases
                if let idx = all.firstIndex(of: camera.flashOption) {
                    camera.flashOption = all[(idx + 1) % all.count]
                }
                preferences.triggerHaptic(.light)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: camera.flashOption.icon)
                    Text(camera.flashOption.rawValue)
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(camera.supportsFlash ? (camera.flashOption == .on ? CamIDTheme.champagneGold : CamIDTheme.pureWhite) : CamIDTheme.textMuted)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(CamIDTheme.surfaceElevated, in: Capsule())
            }
            .disabled(!camera.supportsFlash)

            Menu {
                ForEach(camera.supportedFormats) { fmt in
                    Button {
                        camera.captureFormat = fmt
                    } label: {
                        HStack {
                            Text(fmt.rawValue)
                            if camera.captureFormat == fmt { Image(systemName: "checkmark") }
                        }
                    }
                }
            } label: {
                Text(camera.captureFormat.rawValue)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(CamIDTheme.champagneGold)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(CamIDTheme.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.4), lineWidth: 0.8))
            }

            // Long Exposure Quick Pill (Tắt / 2s / 4s)
            Button {
                let opts = [0, 2, 4]
                if let i = opts.firstIndex(of: camera.longExposureSeconds) {
                    camera.longExposureSeconds = opts[(i + 1) % opts.count]
                } else {
                    camera.longExposureSeconds = 2
                }
                preferences.triggerHaptic(.light)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "water.waves")
                    Text(camera.longExposureSeconds == 0 ? "Phơi lâu" : "\(camera.longExposureSeconds)s")
                        .font(.system(size: 10.5, weight: .bold))
                }
                .foregroundStyle(camera.longExposureSeconds > 0 ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(camera.longExposureSeconds > 0 ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
            }

            Spacer()

            Button {
                let steps = [0, 3, 5, 10]
                if let i = steps.firstIndex(of: camera.countdownSeconds) {
                    camera.countdownSeconds = steps[(i + 1) % steps.count]
                } else {
                    camera.countdownSeconds = 3
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "timer")
                    Text(camera.countdownSeconds == 0 ? "Tắt" : "\(camera.countdownSeconds)s")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(camera.countdownSeconds > 0 ? CamIDTheme.champagneGold : CamIDTheme.pureWhite)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(CamIDTheme.surfaceElevated, in: Capsule())
            }

            Button {
                showGuidesPopover = true
            } label: {
                Image(systemName: "grid")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CamIDTheme.pureWhite)
                    .frame(width: 31, height: 31)
                    .background(CamIDTheme.surfaceElevated, in: Circle())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    // MARK: - Live Telemetry HUD

    private var liveTelemetryBar: some View {
        HStack(spacing: 8) {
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
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(camera.isAEAFlocked ? CamIDTheme.champagneGold : Color.black.opacity(0.55), in: Capsule())
            }
        }
    }

    private func telemetryBadge(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(CamIDTheme.textSecondary)
            Text(value)
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(CamIDTheme.pureWhite)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Live LUT Filter Strip

    private var liveFilterPickerStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("XEM TRƯỚC BỘ MÀU TRỰC TIẾP (LIVE LUT)")
                    .font(.caption2.bold())
                    .foregroundStyle(CamIDTheme.champagneGold)
                Spacer()
                Button("Đóng") { showLiveFilterStrip = false }
                    .font(.caption2.bold())
                    .foregroundStyle(CamIDTheme.textSecondary)
            }
            .padding(.horizontal, 14)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        camera.liveFilterPreset = nil
                        preferences.triggerHaptic(.light)
                    } label: {
                        Text("Nguyên bản")
                            .font(.caption.bold())
                            .foregroundStyle(camera.liveFilterPreset == nil ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(camera.liveFilterPreset == nil ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                    }

                    ForEach(liveCameraPresets) { preset in
                        let selected = (camera.liveFilterPreset?.id == preset.id)
                        Button {
                            camera.liveFilterPreset = preset
                            preferences.triggerHaptic(.light)
                        } label: {
                            HStack(spacing: 6) {
                                Circle().fill(preset.accentColor).frame(width: 8, height: 8)
                                Text(preset.name)
                                    .font(.caption.bold())
                            }
                            .foregroundStyle(selected ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(selected ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                        }
                    }
                }
                .padding(.horizontal, 14)
            }
        }
        .padding(.vertical, 10)
        .background(CamIDTheme.charcoalBlack)
    }

    // MARK: - Pro Manual & Assist Drawer

    private var proControlDrawer: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(ProControlTab.allCases, id: \.self) { tab in
                    Button { activeProTab = tab } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(activeProTab == tab ? CamIDTheme.deepBlack : CamIDTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(activeProTab == tab ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                    }
                }
            }

            switch activeProTab {
            case .exposure:
                VStack(spacing: 8) {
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
                    VStack(spacing: 8) {
                        HStack {
                            Text("Lấy nét thủ công").font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                            Spacer()
                            Text(String(format: "%.2f", camera.manualFocusPosition)).font(.caption.monospaced()).foregroundStyle(CamIDTheme.champagneGold)
                            Button("Tự động") { camera.resetAutoFocus() }.font(.caption2.bold()).foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Slider(value: Binding(get: { Double(camera.manualFocusPosition) }, set: { camera.applyManualFocus(Float($0)) }), in: 0.0...1.0)
                            .tint(CamIDTheme.champagneGold)
                        Toggle("Viền báo đúng nét (Focus Peaking)", isOn: $camera.showFocusPeaking)
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.pureWhite)
                            .tint(CamIDTheme.champagneGold)
                    }
                } else {
                    Text("Cảm biến hiện tại không hỗ trợ khóa nét thủ công.").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                }

            case .whiteBalance:
                if camera.supportsManualWhiteBalance {
                    VStack(spacing: 8) {
                        HStack {
                            Text("Nhiệt độ màu (Kelvin)").font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                            Spacer()
                            Text("\(Int(camera.whiteBalanceKelvin))K").font(.caption.monospaced()).foregroundStyle(CamIDTheme.champagneGold)
                            Button("Tự động") { camera.resetAutoWhiteBalance() }.font(.caption2.bold()).foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Slider(value: Binding(get: { Double(camera.whiteBalanceKelvin) }, set: { camera.applyWhiteBalance(kelvin: Float($0), tint: camera.whiteBalanceTint) }), in: 2500...8500)
                            .tint(CamIDTheme.champagneGold)
                        HStack {
                            Text("Sắc độ (Tint)").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                            Spacer()
                            Text("\(Int(camera.whiteBalanceTint))").font(.caption.monospaced()).foregroundStyle(CamIDTheme.pureWhite)
                        }
                        Slider(value: Binding(get: { Double(camera.whiteBalanceTint) }, set: { camera.applyWhiteBalance(kelvin: camera.whiteBalanceKelvin, tint: Float($0)) }), in: -100...100)
                            .tint(CamIDTheme.champagneGold)
                    }
                } else {
                    Text("Camera hiện tại không hỗ trợ cân bằng trắng thủ công.").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                }

            case .assist:
                VStack(spacing: 8) {
                    Toggle("Biểu đồ ánh sáng trực tiếp (Histogram)", isOn: $camera.showLiveHistogram)
                    Toggle("Cảnh báo vùng cháy sáng (Zebra)", isOn: $camera.showZebraStripes)
                    Toggle("Viền nổi vùng nét (Focus Peaking)", isOn: $camera.showFocusPeaking)
                    Toggle("Chụp liên tục (5 ảnh liên tiếp)", isOn: $camera.isBurstModeEnabled)
                }
                .font(.caption.bold())
                .foregroundStyle(CamIDTheme.pureWhite)
                .tint(CamIDTheme.champagneGold)
            }
        }
        .padding(14)
        .background(CamIDTheme.charcoalBlack)
        .overlay(Rectangle().frame(height: 0.8).foregroundStyle(Color.white.opacity(0.08)), alignment: .top)
    }

    // MARK: - Bottom Shutter Row

    private var bottomShutterBar: some View {
        HStack {
            Button {
                if let data = camera.lastCapturedData {
                    onEditCapturedData(data)
                } else {
                    onOpenGallery()
                }
            } label: {
                ZStack {
                    if let thumb = camera.lastCapturedImage ?? photoLibrary.lastCapturedThumbnail {
                        Image(uiImage: thumb)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(CamIDTheme.surfaceElevated)
                            .frame(width: 48, height: 48)
                            .overlay(Image(systemName: "photo").foregroundStyle(CamIDTheme.textSecondary))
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
                    Circle()
                        .strokeBorder(CamIDTheme.champagneGold, lineWidth: 3.5)
                        .frame(width: 72, height: 72)

                    Circle()
                        .fill(camera.isCountingDown || camera.isRecordingLongExposure ? CamIDTheme.dangerRed : CamIDTheme.pureWhite)
                        .frame(width: camera.isCapturing || camera.isRecordingLongExposure ? 52 : 60, height: camera.isCapturing || camera.isRecordingLongExposure ? 52 : 60)
                        .animation(.spring(response: 0.2), value: camera.isCapturing)
                }
            }

            Spacer()

            Button {
                preferences.triggerHaptic(.medium)
                camera.flipCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(CamIDTheme.pureWhite)
                    .frame(width: 48, height: 48)
                    .background(CamIDTheme.surfaceElevated, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 12)
        .background(CamIDTheme.deepBlack)
    }

    // MARK: - Composition Assistant Sheet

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

    // MARK: - Permission Fallback

    private var permissionFallbackCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.viewfinder").font(.system(size: 48)).foregroundStyle(CamIDTheme.champagneGold)
            Text("Cho phép quyền Máy ảnh").font(.title3.bold()).foregroundStyle(CamIDTheme.pureWhite)
            Text(camera.hardwareNotice ?? "CamID cần quyền truy cập máy ảnh để chụp ảnh chuyên nghiệp với đầy đủ thông số phần cứng.")
                .font(.subheadline).foregroundStyle(CamIDTheme.textSecondary).multilineTextAlignment(.center).padding(.horizontal, 24)
            ChampagnePrimaryButton(title: "Mở Cài đặt iPhone", icon: "gearshape") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .frame(maxWidth: 240)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CamIDTheme.charcoalBlack, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
