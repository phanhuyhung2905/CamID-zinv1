import SwiftUI

struct CameraView: View {
    @ObservedObject var camera: CameraService
    @ObservedObject var photoLibrary: PhotoLibraryService
    @ObservedObject var preferences: PreferencesStore
    let onOpenGallery: () -> Void
    let onEditCapturedData: (Data) -> Void

    @State private var guides = CompositionGuidesState()
    @State private var showProControls = false
    @State private var showGuidesPopover = false
    @State private var showScheduleSheet = false
    @State private var activeProTab: ProControlTab = .exposure

    enum ProControlTab: String, CaseIterable {
        case exposure = "Phơi sáng"
        case focus = "Lấy nét"
        case whiteBalance = "Cân bằng trắng"
        case capture = "Chụp nâng cao"
    }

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
                                    Button("Hủy đếm ngược") {
                                        camera.cancelCountdown()
                                    }
                                    .font(.caption.bold())
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 7)
                                    .background(Color.black.opacity(0.65), in: Capsule())
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }

                        // Real Hardware Telemetry HUD + Lens Switcher at bottom of viewfinder
                        VStack {
                            liveTelemetryBar
                            Spacer()
                            if let feedback = camera.captureFeedback {
                                Text(feedback)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.black.opacity(0.72), in: Capsule())
                                    .padding(.bottom, 6)
                            }
                            lensAndQuickControlsBar
                        }
                        .padding(12)
                    } else {
                        permissionFallbackCard
                    }
                }
                .padding(.horizontal, 8)
                .frame(maxHeight: .infinity)

                // Expandable Pro Control Drawer
                if showProControls {
                    proControlDrawer
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Bottom Shutter & Navigation Strip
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
        .sheet(isPresented: $showGuidesPopover) {
            compositionAssistantSheet
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 12) {
            // Flash button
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
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(CamIDTheme.surfaceElevated, in: Capsule())
            }
            .disabled(!camera.supportsFlash)

            // Format selector (Only real device-supported formats)
            Menu {
                ForEach(camera.supportedFormats) { fmt in
                    Button {
                        camera.captureFormat = fmt
                    } label: {
                        HStack {
                            Text(fmt.rawValue)
                            if camera.captureFormat == fmt {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                Text(camera.captureFormat.rawValue)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(CamIDTheme.champagneGold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(CamIDTheme.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.4), lineWidth: 0.8))
            }

            Spacer()

            // Countdown Toggle (0 / 3 / 5 / 10s)
            Button {
                let steps = [0, 3, 5, 10]
                if let i = steps.firstIndex(of: camera.countdownSeconds) {
                    camera.countdownSeconds = steps[(i + 1) % steps.count]
                } else {
                    camera.countdownSeconds = 3
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                    Text(camera.countdownSeconds == 0 ? "Tắt" : "\(camera.countdownSeconds)s")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(camera.countdownSeconds > 0 ? CamIDTheme.champagneGold : CamIDTheme.pureWhite)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(CamIDTheme.surfaceElevated, in: Capsule())
            }

            // Composition Assistant Button
            Button {
                showGuidesPopover = true
            } label: {
                Image(systemName: "grid")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CamIDTheme.pureWhite)
                    .frame(width: 32, height: 32)
                    .background(CamIDTheme.surfaceElevated, in: Circle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: - Real Hardware Telemetry HUD

    private var liveTelemetryBar: some View {
        HStack(spacing: 12) {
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
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(camera.isAEAFlocked ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(camera.isAEAFlocked ? CamIDTheme.champagneGold : Color.black.opacity(0.55), in: Capsule())
            }
        }
    }

    private func telemetryBadge(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(CamIDTheme.textSecondary)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(CamIDTheme.pureWhite)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Lens Switcher + Pro Toggle

    private var lensAndQuickControlsBar: some View {
        HStack {
            if !camera.isFrontCamera && camera.availableBackLenses.count > 1 {
                HStack(spacing: 6) {
                    ForEach(camera.availableBackLenses) { lens in
                        let selected = (lens.id == camera.activeLensID)
                        Button {
                            camera.selectLens(lens)
                            preferences.triggerHaptic(.light)
                        } label: {
                            Text(lens.label)
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(selected ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(selected ? CamIDTheme.champagneGold : Color.black.opacity(0.6), in: Capsule())
                        }
                    }
                }
            }

            Spacer()

            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                    showProControls.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "dial.medium.fill")
                    Text("Chuyên sâu")
                }
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(showProControls ? CamIDTheme.deepBlack : CamIDTheme.champagneGold)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(showProControls ? CamIDTheme.champagneGold : Color.black.opacity(0.68), in: Capsule())
                .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.55), lineWidth: 0.9))
            }
        }
    }

    // MARK: - Pro Manual Controls Drawer

    private var proControlDrawer: some View {
        VStack(spacing: 10) {
            // Sub-tabs
            HStack(spacing: 6) {
                ForEach(ProControlTab.allCases, id: \.self) { tab in
                    Button {
                        activeProTab = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(activeProTab == tab ? CamIDTheme.deepBlack : CamIDTheme.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(activeProTab == tab ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                    }
                }
            }

            switch activeProTab {
            case .exposure:
                VStack(spacing: 8) {
                    // EV Bias
                    HStack {
                        Text("Bù sáng EV")
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.pureWhite)
                        Spacer()
                        Text(String(format: "%+.1f EV", camera.evBias))
                            .font(.caption.monospaced())
                            .foregroundStyle(CamIDTheme.champagneGold)
                        Button("Tự động") { camera.resetAutoExposure() }
                            .font(.caption2.bold())
                            .foregroundStyle(CamIDTheme.textSecondary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(camera.evBias) },
                            set: { camera.applyEVBias(Float($0)) }
                        ),
                        in: Double(camera.minEV)...Double(camera.maxEV)
                    )
                    .tint(CamIDTheme.champagneGold)

                    if camera.supportsManualExposure {
                        HStack {
                            Text("ISO (\(Int(camera.minISO))–\(Int(camera.maxISO)))")
                                .font(.caption)
                                .foregroundStyle(CamIDTheme.textSecondary)
                            Spacer()
                            Text("\(Int(camera.manualISO))")
                                .font(.caption.monospaced())
                                .foregroundStyle(CamIDTheme.pureWhite)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(camera.manualISO) },
                                set: { camera.applyManualExposure(iso: Float($0), shutterSeconds: camera.manualShutterSeconds) }
                            ),
                            in: Double(camera.minISO)...Double(camera.maxISO)
                        )
                        .tint(CamIDTheme.champagneGold)

                        HStack {
                            Text("Màn trập")
                                .font(.caption)
                                .foregroundStyle(CamIDTheme.textSecondary)
                            Spacer()
                            Text(camera.formatShutter(camera.manualShutterSeconds))
                                .font(.caption.monospaced())
                                .foregroundStyle(CamIDTheme.pureWhite)
                        }
                        Slider(
                            value: Binding(
                                get: { camera.manualShutterSeconds },
                                set: { camera.applyManualExposure(iso: camera.manualISO, shutterSeconds: $0) }
                            ),
                            in: camera.minShutterSeconds...min(0.25, camera.maxShutterSeconds)
                        )
                        .tint(CamIDTheme.champagneGold)
                    } else {
                        Text("Ống kính hiện tại không hỗ trợ chỉnh ISO/màn trập thủ công.")
                            .font(.caption2)
                            .foregroundStyle(CamIDTheme.textSecondary)
                    }
                }

            case .focus:
                if camera.supportsManualFocus {
                    VStack(spacing: 8) {
                        HStack {
                            Text("Lấy nét thủ công (Cận ↔ Vô cực)")
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Spacer()
                            Text(String(format: "%.2f", camera.manualFocusPosition))
                                .font(.caption.monospaced())
                                .foregroundStyle(CamIDTheme.champagneGold)
                            Button("Tự động") { camera.resetAutoFocus() }
                                .font(.caption2.bold())
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(camera.manualFocusPosition) },
                                set: { camera.applyManualFocus(Float($0)) }
                            ),
                            in: 0.0...1.0
                        )
                        .tint(CamIDTheme.champagneGold)
                    }
                } else {
                    Text("Cảm biến hiện tại không hỗ trợ khóa nét thủ công theo vị trí thấu kính.")
                        .font(.caption)
                        .foregroundStyle(CamIDTheme.textSecondary)
                        .padding(.vertical, 8)
                }

            case .whiteBalance:
                if camera.supportsManualWhiteBalance {
                    VStack(spacing: 8) {
                        HStack {
                            Text("Nhiệt độ màu (Kelvin)")
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Spacer()
                            Text("\(Int(camera.whiteBalanceKelvin))K")
                                .font(.caption.monospaced())
                                .foregroundStyle(CamIDTheme.champagneGold)
                            Button("Tự động") { camera.resetAutoWhiteBalance() }
                                .font(.caption2.bold())
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(camera.whiteBalanceKelvin) },
                                set: { camera.applyWhiteBalance(kelvin: Float($0), tint: camera.whiteBalanceTint) }
                            ),
                            in: 2500...8500
                        )
                        .tint(CamIDTheme.champagneGold)

                        HStack {
                            Text("Sắc độ cân bằng (Tint)")
                                .font(.caption)
                                .foregroundStyle(CamIDTheme.textSecondary)
                            Spacer()
                            Text("\(Int(camera.whiteBalanceTint))")
                                .font(.caption.monospaced())
                                .foregroundStyle(CamIDTheme.pureWhite)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(camera.whiteBalanceTint) },
                                set: { camera.applyWhiteBalance(kelvin: camera.whiteBalanceKelvin, tint: Float($0)) }
                            ),
                            in: -100...100
                        )
                        .tint(CamIDTheme.champagneGold)
                    }
                } else {
                    Text("Camera hiện tại không hỗ trợ khóa cân bằng trắng thủ công.")
                        .font(.caption)
                        .foregroundStyle(CamIDTheme.textSecondary)
                        .padding(.vertical, 8)
                }

            case .capture:
                VStack(spacing: 10) {
                    Toggle("Chụp liên tục (5 ảnh liên tiếp)", isOn: $camera.isBurstModeEnabled)
                        .font(.caption.bold())
                        .foregroundStyle(CamIDTheme.pureWhite)
                        .tint(CamIDTheme.champagneGold)

                    HStack {
                        Text("Hẹn giờ chụp trễ")
                            .font(.caption)
                            .foregroundStyle(CamIDTheme.pureWhite)
                        Spacer()
                        Picker("Hẹn giờ", selection: $camera.scheduledDelayMinutes) {
                            Text("Tắt").tag(0)
                            Text("1 phút").tag(1)
                            Text("2 phút").tag(2)
                            Text("5 phút").tag(5)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 210)
                    }
                }
            }
        }
        .padding(14)
        .background(CamIDTheme.charcoalBlack)
        .overlay(Rectangle().frame(height: 0.8).foregroundStyle(Color.white.opacity(0.08)), alignment: .top)
    }

    // MARK: - Bottom Shutter Row

    private var bottomShutterBar: some View {
        HStack {
            // Last Captured / Open Gallery or Instant Edit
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
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(CamIDTheme.champagneGold.opacity(0.5), lineWidth: 1)
                )
            }

            Spacer()

            // Big Luxury Shutter Button
            Button {
                preferences.triggerHaptic(.heavy)
                camera.triggerShutter()
            } label: {
                ZStack {
                    Circle()
                        .strokeBorder(CamIDTheme.champagneGold, lineWidth: 3.5)
                        .frame(width: 72, height: 72)

                    Circle()
                        .fill(camera.isCountingDown ? CamIDTheme.dangerRed : CamIDTheme.pureWhite)
                        .frame(width: camera.isCapturing ? 52 : 60, height: camera.isCapturing ? 52 : 60)
                        .animation(.spring(response: 0.2), value: camera.isCapturing)
                }
            }

            Spacer()

            // Flip Front / Back Camera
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
        .padding(.vertical, 14)
        .background(CamIDTheme.deepBlack)
    }

    // MARK: - Composition Guides Sheet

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
                    Button("Xong") { showGuidesPopover = false }
                        .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }

    // MARK: - Permission Fallback

    private var permissionFallbackCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 48))
                .foregroundStyle(CamIDTheme.champagneGold)

            Text("Cho phép quyền Máy ảnh")
                .font(.title3.bold())
                .foregroundStyle(CamIDTheme.pureWhite)

            Text(camera.hardwareNotice ?? "CamID cần quyền truy cập máy ảnh để chụp ảnh chuyên nghiệp với đầy đủ thông số phần cứng.")
                .font(.subheadline)
                .foregroundStyle(CamIDTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            ChampagnePrimaryButton(title: "Mở Cài đặt iPhone", icon: "gearshape") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .frame(maxWidth: 240)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CamIDTheme.charcoalBlack, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
