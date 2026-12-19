import SwiftUI

struct AdvancedColorRoomView: View {
    @ObservedObject var vm: PhotoEditorViewModel

    @State private var activeSection: RoomSection = .curves
    @State private var activeCurveChannel: CurveChannel = .master
    @State private var activeHSLChannel: HSLColorChannel = .red

    enum RoomSection: String, CaseIterable {
        case curves = "Đường cong"
        case hsl = "HSL"
        case splitTone = "Chia tông"
        case portraitRepair = "Chân dung & Phục hồi"
        case optics = "Quang học & Splash"
        case masking = "Mặt nạ vùng"
        case selective = "Chọn lọc"
        case effects = "Phim & Hiệu ứng"
    }

    enum CurveChannel: String, CaseIterable {
        case master = "RGB"
        case red = "Đỏ"
        case green = "Lục"
        case blue = "Lam"

        var color: Color {
            switch self {
            case .master: return CamIDTheme.champagneGold
            case .red: return Color(hex: "EF4444")
            case .green: return Color(hex: "22C55E")
            case .blue: return Color(hex: "3B82F6")
            }
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            // Section Selector
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RoomSection.allCases, id: \.self) { sec in
                        Button {
                            activeSection = sec
                        } label: {
                            Text(sec.rawValue)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(activeSection == sec ? CamIDTheme.deepBlack : CamIDTheme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(activeSection == sec ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                        }
                    }
                }
                .padding(.horizontal, 14)
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    switch activeSection {
                    case .curves:
                        curvesSection
                    case .hsl:
                        hslSection
                    case .splitTone:
                        splitToneSection
                    case .portraitRepair:
                        portraitAndRepairSection
                    case .optics:
                        creativeOpticsSection
                    case .masking:
                        localMaskingSection
                    case .selective:
                        selectiveColorSection
                    case .effects:
                        effectsSection
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
    }

    // MARK: - 1 & 2. RGB + Individual Channel Tone Curves

    private var curvesSection: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(CurveChannel.allCases, id: \.self) { ch in
                    Button {
                        activeCurveChannel = ch
                    } label: {
                        Text(ch.rawValue)
                            .font(.caption.bold())
                            .foregroundStyle(activeCurveChannel == ch ? CamIDTheme.deepBlack : ch.color)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(activeCurveChannel == ch ? ch.color : CamIDTheme.surfaceElevated, in: Capsule())
                    }
                }

                Button("Đặt lại") {
                    vm.pushUndoCheckpoint()
                    switch activeCurveChannel {
                    case .master: vm.recipe.manualFormula.curves.master = .identity
                    case .red: vm.recipe.manualFormula.curves.red = .identity
                    case .green: vm.recipe.manualFormula.curves.green = .identity
                    case .blue: vm.recipe.manualFormula.curves.blue = .identity
                    }
                    vm.commitCurrentState()
                    vm.scheduleRender(immediate: true)
                }
                .font(.caption.bold())
                .foregroundStyle(CamIDTheme.textSecondary)
            }

            InteractiveCurveCanvas(
                curve: bindingForCurve(activeCurveChannel),
                lineColor: activeCurveChannel.color
            ) {
                vm.commitCurrentState()
                vm.scheduleRender(immediate: true)
            }
            .onChange(of: vm.recipe.manualFormula.curves) { _, _ in
                vm.scheduleRender(immediate: false)
            }

            Text("Kéo trực tiếp 5 điểm trên đường cong (Đen · Tối · Trung tính · Sáng · Trắng) để tinh chỉnh tương phản theo từng kênh màu.")
                .font(.caption2)
                .foregroundStyle(CamIDTheme.textSecondary)
        }
    }

    private func bindingForCurve(_ channel: CurveChannel) -> Binding<ToneCurvePoints> {
        switch channel {
        case .master: return $vm.recipe.manualFormula.curves.master
        case .red: return $vm.recipe.manualFormula.curves.red
        case .green: return $vm.recipe.manualFormula.curves.green
        case .blue: return $vm.recipe.manualFormula.curves.blue
        }
    }

    // MARK: - 3. 8-Band HSL Tuner

    private var hslSection: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(HSLColorChannel.allCases) { ch in
                        let selected = (activeHSLChannel == ch)
                        Button {
                            activeHSLChannel = ch
                        } label: {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(Color(hex: ch.swatchHex))
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(selected ? CamIDTheme.pureWhite : Color.clear, lineWidth: 2)
                                    )
                                Text(ch.vietnameseName)
                                    .font(.system(size: 10, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? CamIDTheme.pureWhite : CamIDTheme.textSecondary)
                            }
                            .padding(.horizontal, 6)
                        }
                    }
                }
            }

            let adjBinding = Binding<HSLAdjustment>(
                get: { vm.recipe.manualFormula.hsl[activeHSLChannel] },
                set: {
                    vm.recipe.manualFormula.hsl[activeHSLChannel] = $0
                    vm.scheduleRender(immediate: false)
                }
            )

            VStack(spacing: 10) {
                ParameterSliderRow(
                    title: "Sắc độ (\(activeHSLChannel.vietnameseName))",
                    value: Binding(get: { adjBinding.wrappedValue.hue }, set: { var v = adjBinding.wrappedValue; v.hue = $0; adjBinding.wrappedValue = v }),
                    range: -1.0...1.0
                ) { vm.commitCurrentState() }

                ParameterSliderRow(
                    title: "Độ bão hòa (\(activeHSLChannel.vietnameseName))",
                    value: Binding(get: { adjBinding.wrappedValue.saturation }, set: { var v = adjBinding.wrappedValue; v.saturation = $0; adjBinding.wrappedValue = v }),
                    range: -1.0...1.0
                ) { vm.commitCurrentState() }

                ParameterSliderRow(
                    title: "Độ sáng (\(activeHSLChannel.vietnameseName))",
                    value: Binding(get: { adjBinding.wrappedValue.luminance }, set: { var v = adjBinding.wrappedValue; v.luminance = $0; adjBinding.wrappedValue = v }),
                    range: -1.0...1.0
                ) { vm.commitCurrentState() }
            }
            .padding(12)
            .camIDCard(cornerRadius: 14)
        }
    }

    // MARK: - 4. Split Toning (Highlights & Shadows)

    private var splitToneSection: some View {
        VStack(spacing: 12) {
            VStack(spacing: 10) {
                Text("VÙNG SÁNG (HIGHLIGHTS)")
                    .font(.caption2.bold())
                    .foregroundStyle(CamIDTheme.champagneGold)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ParameterSliderRow(
                    title: "Sắc màu vùng sáng",
                    value: $vm.recipe.manualFormula.splitToning.highlightHue,
                    range: 0...360,
                    defaultValue: 40,
                    unitSuffix: "°",
                    displayMultiplier: 1.0
                ) { vm.commitCurrentState() }
                .onChange(of: vm.recipe.manualFormula.splitToning.highlightHue) { _, _ in vm.scheduleRender() }

                ParameterSliderRow(
                    title: "Độ mạnh vùng sáng",
                    value: $vm.recipe.manualFormula.splitToning.highlightSaturation,
                    range: 0...1.0
                ) { vm.commitCurrentState() }
                .onChange(of: vm.recipe.manualFormula.splitToning.highlightSaturation) { _, _ in vm.scheduleRender() }
            }
            .padding(12)
            .camIDCard(cornerRadius: 14)

            VStack(spacing: 10) {
                Text("VÙNG TỐI (SHADOWS)")
                    .font(.caption2.bold())
                    .foregroundStyle(Color(hex: "60A5FA"))
                    .frame(maxWidth: .infinity, alignment: .leading)

                ParameterSliderRow(
                    title: "Sắc màu vùng tối",
                    value: $vm.recipe.manualFormula.splitToning.shadowHue,
                    range: 0...360,
                    defaultValue: 210,
                    unitSuffix: "°",
                    displayMultiplier: 1.0
                ) { vm.commitCurrentState() }
                .onChange(of: vm.recipe.manualFormula.splitToning.shadowHue) { _, _ in vm.scheduleRender() }

                ParameterSliderRow(
                    title: "Độ mạnh vùng tối",
                    value: $vm.recipe.manualFormula.splitToning.shadowSaturation,
                    range: 0...1.0
                ) { vm.commitCurrentState() }
                .onChange(of: vm.recipe.manualFormula.splitToning.shadowSaturation) { _, _ in vm.scheduleRender() }

                ParameterSliderRow(
                    title: "Cân bằng sáng / tối",
                    value: $vm.recipe.manualFormula.splitToning.balance,
                    range: -1.0...1.0
                ) { vm.commitCurrentState() }
                .onChange(of: vm.recipe.manualFormula.splitToning.balance) { _, _ in vm.scheduleRender() }
            }
            .padding(12)
            .camIDCard(cornerRadius: 14)
        }
    }

    // MARK: - 5. Selective Color

    private var selectiveColorSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Màu đang chọn lọc")
                    .font(.caption.bold())
                    .foregroundStyle(CamIDTheme.pureWhite)
                Spacer()
                Circle()
                    .fill(Color(hue: vm.recipe.manualFormula.selectiveColor.targetHueDegrees / 360.0, saturation: 0.85, brightness: 0.95))
                    .frame(width: 22, height: 22)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 1.2))
            }

            ParameterSliderRow(
                title: "Góc màu mục tiêu",
                value: $vm.recipe.manualFormula.selectiveColor.targetHueDegrees,
                range: 0...360,
                defaultValue: 30,
                unitSuffix: "°",
                displayMultiplier: 1.0
            ) { vm.commitCurrentState() }
            .onChange(of: vm.recipe.manualFormula.selectiveColor.targetHueDegrees) { _, _ in vm.scheduleRender() }

            ParameterSliderRow(
                title: "Độ rộng vùng màu",
                value: $vm.recipe.manualFormula.selectiveColor.hueRange,
                range: 12...90,
                defaultValue: 36,
                unitSuffix: "°",
                displayMultiplier: 1.0
            ) { vm.commitCurrentState() }
            .onChange(of: vm.recipe.manualFormula.selectiveColor.hueRange) { _, _ in vm.scheduleRender() }

            ParameterSliderRow(
                title: "Dịch chuyển sắc độ",
                value: $vm.recipe.manualFormula.selectiveColor.hueShift,
                range: -1.0...1.0
            ) { vm.commitCurrentState() }
            .onChange(of: vm.recipe.manualFormula.selectiveColor.hueShift) { _, _ in vm.scheduleRender() }

            ParameterSliderRow(
                title: "Bão hòa chọn lọc",
                value: $vm.recipe.manualFormula.selectiveColor.saturationShift,
                range: -1.0...1.0
            ) { vm.commitCurrentState() }
            .onChange(of: vm.recipe.manualFormula.selectiveColor.saturationShift) { _, _ in vm.scheduleRender() }

            ParameterSliderRow(
                title: "Độ sáng chọn lọc",
                value: $vm.recipe.manualFormula.selectiveColor.luminanceShift,
                range: -1.0...1.0
            ) { vm.commitCurrentState() }
            .onChange(of: vm.recipe.manualFormula.selectiveColor.luminanceShift) { _, _ in vm.scheduleRender() }
        }
        .padding(12)
        .camIDCard(cornerRadius: 14)
    }

    // MARK: - Portrait AI Retouch, Dehaze, Noise Reduction & Perspective Correction

    private var portraitAndRepairSection: some View {
        VStack(spacing: 12) {
            VStack(spacing: 10) {
                Text("CHÂN DUNG TỰ NHIÊN (VISION AI)")
                    .font(.caption2.bold()).foregroundStyle(CamIDTheme.champagneGold)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ParameterSliderRow(title: "Mịn da giữ chi tiết", value: $vm.recipe.manualFormula.portraitRetouch.skinSmooth, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.portraitRetouch.skinSmooth) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Làm sáng ánh mắt", value: $vm.recipe.manualFormula.portraitRetouch.eyeBrighten, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.portraitRetouch.eyeBrighten) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Tôn sắc da hồng hào", value: $vm.recipe.manualFormula.portraitRetouch.rosySkin, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.portraitRetouch.rosySkin) { _, _ in vm.scheduleRender() }
            }
            .padding(12).camIDCard(cornerRadius: 14)

            VStack(spacing: 10) {
                Text("KHỬ SƯƠNG MÙ · KHỬ NHIỄU · NẮN PHỐI CẢNH")
                    .font(.caption2.bold()).foregroundStyle(CamIDTheme.champagneGold)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ParameterSliderRow(title: "Khử sương mù (Dehaze)", value: $vm.recipe.manualFormula.dehaze, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.dehaze) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Khử nhiễu đêm (Denoise)", value: $vm.recipe.manualFormula.noiseReduction, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.noiseReduction) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Nắn phối cảnh dọc (Tòa nhà)", value: $vm.recipe.manualFormula.perspectiveVertical, range: -1...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.perspectiveVertical) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Nắn phối cảnh ngang", value: $vm.recipe.manualFormula.perspectiveHorizontal, range: -1...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.perspectiveHorizontal) { _, _ in vm.scheduleRender() }
            }
            .padding(12).camIDCard(cornerRadius: 14)
        }
    }

    // MARK: - Creative Optics (Vintage Lens Lab, Motion/Zoom Blur, Color Splash, Tilt-Shift, Bokeh/Sunlight/Rain)

    private var creativeOpticsSection: some View {
        VStack(spacing: 12) {
            // #41 Flagship Camera Science 3D LUTs (Fuji, Leica, Ricoh, Hasselblad, Kodak Portra)
            VStack(alignment: .leading, spacing: 10) {
                Text("HỆ MÀU MÁY ẢNH HUYỀN THOẠI 3D LUT (CAMERA SCIENCE)")
                    .font(.caption2.bold()).foregroundStyle(CamIDTheme.champagneGold)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(FlagshipCameraProfile.allCases) { prof in
                            let selected = vm.recipe.manualFormula.cameraProfile == prof
                            Button {
                                vm.pushUndoCheckpoint()
                                vm.recipe.manualFormula.cameraProfile = prof
                                vm.commitCurrentState()
                                vm.scheduleRender(immediate: true)
                            } label: {
                                Text(prof.rawValue)
                                    .font(.caption.bold())
                                    .foregroundStyle(selected ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                    .padding(.horizontal, 11).padding(.vertical, 6)
                                    .background(selected ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                            }
                        }
                    }
                }

                if vm.recipe.manualFormula.cameraProfile != .none {
                    ParameterSliderRow(title: "Cường độ hệ màu máy ảnh", value: $vm.recipe.manualFormula.cameraProfileIntensity, range: 0...1, defaultValue: 1.0) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.manualFormula.cameraProfileIntensity) { _, _ in vm.scheduleRender() }
                }
            }
            .padding(12).camIDCard(cornerRadius: 14)

            // #43 Physical Volumetric God Rays & Rainbow Prism Lens Flare
            VStack(alignment: .leading, spacing: 10) {
                Text("TIA NẮNG XIÊN (GOD RAYS) & LĂNG KÍNH PHA LÊ")
                    .font(.caption2.bold()).foregroundStyle(CamIDTheme.champagneGold)

                ParameterSliderRow(title: "Tia nắng xiên (God Rays)", value: $vm.recipe.manualFormula.godRaysIntensity, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.godRaysIntensity) { _, _ in vm.scheduleRender() }
                if vm.recipe.manualFormula.godRaysIntensity > 0.01 {
                    ParameterSliderRow(title: "Vị trí nguồn nắng ngang", value: $vm.recipe.manualFormula.godRaysX, range: 0.05...0.95, defaultValue: 0.78) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.manualFormula.godRaysX) { _, _ in vm.scheduleRender() }
                    ParameterSliderRow(title: "Độ cao nguồn nắng", value: $vm.recipe.manualFormula.godRaysY, range: 0.10...0.98, defaultValue: 0.85) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.manualFormula.godRaysY) { _, _ in vm.scheduleRender() }
                }
                ParameterSliderRow(title: "Cầu vồng lăng kính pha lê (Prism)", value: $vm.recipe.manualFormula.prismFlareIntensity, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.prismFlareIntensity) { _, _ in vm.scheduleRender() }
            }
            .padding(12).camIDCard(cornerRadius: 14)

            // Vintage Lens Lab
            VStack(alignment: .leading, spacing: 10) {
                Text("GIẢ LẬP ỐNG KÍNH HUYỀN THOẠI (VINTAGE LENS)")
                    .font(.caption2.bold()).foregroundStyle(CamIDTheme.champagneGold)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(VintageLensStyle.allCases) { lens in
                            let selected = vm.recipe.manualFormula.vintageLensStyle == lens
                            Button {
                                vm.pushUndoCheckpoint()
                                vm.recipe.manualFormula.vintageLensStyle = lens
                                if lens != .none && vm.recipe.manualFormula.vintageLensIntensity < 0.1 {
                                    vm.recipe.manualFormula.vintageLensIntensity = 0.65
                                }
                                vm.commitCurrentState()
                                vm.scheduleRender(immediate: true)
                            } label: {
                                Text(lens.rawValue)
                                    .font(.caption.bold())
                                    .foregroundStyle(selected ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                    .padding(.horizontal, 11).padding(.vertical, 6)
                                    .background(selected ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                            }
                        }
                    }
                }

                if vm.recipe.manualFormula.vintageLensStyle != .none {
                    ParameterSliderRow(title: "Cường độ ống kính", value: $vm.recipe.manualFormula.vintageLensIntensity, range: 0...1) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.manualFormula.vintageLensIntensity) { _, _ in vm.scheduleRender() }
                }
            }
            .padding(12).camIDCard(cornerRadius: 14)

            // Motion Panning & Radial Zoom Blur
            VStack(alignment: .leading, spacing: 10) {
                Text("HIỆU ỨNG LIA MÁY & PHÓNG TỐC ĐỘ")
                    .font(.caption2.bold()).foregroundStyle(CamIDTheme.champagneGold)

                ParameterSliderRow(title: "Nhòe lia máy (Motion Blur)", value: $vm.recipe.manualFormula.motionBlurAmount, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.motionBlurAmount) { _, _ in vm.scheduleRender() }
                if vm.recipe.manualFormula.motionBlurAmount > 0.01 {
                    ParameterSliderRow(title: "Góc lia chuyển động", value: $vm.recipe.manualFormula.motionBlurAngle, range: 0...180, defaultValue: 0, unitSuffix: "°", displayMultiplier: 1) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.manualFormula.motionBlurAngle) { _, _ in vm.scheduleRender() }
                }
                ParameterSliderRow(title: "Nhòe phóng tâm (Zoom Blur)", value: $vm.recipe.manualFormula.zoomBlurAmount, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.zoomBlurAmount) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Băng từ VHS 90s / Glitch RGB", value: $vm.recipe.manualFormula.vhsRetroAmount, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.vhsRetroAmount) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Phục hồi ảnh cũ mờ ố (Restore)", value: $vm.recipe.manualFormula.photoRestoreAmount, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.photoRestoreAmount) { _, _ in vm.scheduleRender() }
            }
            .padding(12).camIDCard(cornerRadius: 14)

            VStack(spacing: 10) {
                Toggle("Giữ 1 Màu Duy Nhất (Color Splash)", isOn: $vm.recipe.manualFormula.colorSplash.isEnabled)
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite).tint(CamIDTheme.champagneGold)
                    .onChange(of: vm.recipe.manualFormula.colorSplash.isEnabled) { _, _ in vm.scheduleRender(immediate: true) }

                if vm.recipe.manualFormula.colorSplash.isEnabled {
                    HStack {
                        Text("Màu được giữ lại").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                        Spacer()
                        Circle()
                            .fill(Color(hue: vm.recipe.manualFormula.colorSplash.targetHueDegrees / 360.0, saturation: 0.9, brightness: 0.95))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 1.2))
                    }
                    ParameterSliderRow(title: "Góc màu giữ lại", value: $vm.recipe.manualFormula.colorSplash.targetHueDegrees, range: 0...360, defaultValue: 0, unitSuffix: "°", displayMultiplier: 1) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.manualFormula.colorSplash.targetHueDegrees) { _, _ in vm.scheduleRender() }
                    ParameterSliderRow(title: "Độ rộng dải màu", value: $vm.recipe.manualFormula.colorSplash.toleranceDegrees, range: 10...70, defaultValue: 32, unitSuffix: "°", displayMultiplier: 1) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.manualFormula.colorSplash.toleranceDegrees) { _, _ in vm.scheduleRender() }
                }
            }
            .padding(12).camIDCard(cornerRadius: 14)

            VStack(spacing: 10) {
                Text("ỐNG KÍNH TILT-SHIFT & PHỦ ÁNH SÁNG")
                    .font(.caption2.bold()).foregroundStyle(CamIDTheme.champagneGold)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ParameterSliderRow(title: "Tilt-Shift (Thu nhỏ mô hình)", value: $vm.recipe.manualFormula.tiltShift.strength, range: 0...1) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.tiltShift.strength) { _, _ in vm.scheduleRender() }
                if vm.recipe.manualFormula.tiltShift.strength > 0.01 {
                    ParameterSliderRow(title: "Vị trí dải nét Tilt-Shift", value: $vm.recipe.manualFormula.tiltShift.focusY, range: 0.15...0.85, defaultValue: 0.5, unitSuffix: "%") { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.manualFormula.tiltShift.focusY) { _, _ in vm.scheduleRender() }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(TextureOverlayStyle.allCases) { st in
                            let sel = (vm.recipe.manualFormula.textureOverlayStyle == st)
                            Button {
                                vm.recipe.manualFormula.textureOverlayStyle = st
                                if st != .none && vm.recipe.manualFormula.textureOverlayIntensity < 0.1 {
                                    vm.recipe.manualFormula.textureOverlayIntensity = 0.65
                                }
                                vm.commitCurrentState()
                                vm.scheduleRender(immediate: true)
                            } label: {
                                Text(st.rawValue)
                                    .font(.caption2.bold())
                                    .foregroundStyle(sel ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(sel ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                            }
                        }
                    }
                }
                if vm.recipe.manualFormula.textureOverlayStyle != .none {
                    ParameterSliderRow(title: "Cường độ ánh sáng phủ", value: $vm.recipe.manualFormula.textureOverlayIntensity, range: 0...1) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.manualFormula.textureOverlayIntensity) { _, _ in vm.scheduleRender() }
                }
            }
            .padding(12).camIDCard(cornerRadius: 14)
        }
    }

    // MARK: - Local Masking (Subject + Sky Gradient)

    private var localMaskingSection: some View {
        VStack(spacing: 12) {
            VStack(spacing: 10) {
                HStack {
                    Text("MẶT NẠ CHỦ THỂ (TÁCH VISION)")
                        .font(.caption2.bold())
                        .foregroundStyle(CamIDTheme.champagneGold)
                    Spacer()
                    Button("Đặt lại") {
                        vm.recipe.manualFormula.masking.subject = .identity
                        vm.commitCurrentState()
                        vm.scheduleRender(immediate: true)
                    }
                    .font(.caption2.bold())
                    .foregroundStyle(CamIDTheme.textSecondary)
                }

                ParameterSliderRow(title: "Phơi sáng chủ thể", value: $vm.recipe.manualFormula.masking.subject.exposure, range: -1.5...1.5, displayMultiplier: 66) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.masking.subject.exposure) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Tương phản chủ thể", value: $vm.recipe.manualFormula.masking.subject.contrast, range: -0.6...0.6) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.masking.subject.contrast) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Bão hòa chủ thể", value: $vm.recipe.manualFormula.masking.subject.saturation, range: -0.8...0.8) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.masking.subject.saturation) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Nhiệt độ chủ thể", value: $vm.recipe.manualFormula.masking.subject.temperature, range: -0.8...0.8) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.masking.subject.temperature) { _, _ in vm.scheduleRender() }
            }
            .padding(12)
            .camIDCard(cornerRadius: 14)

            VStack(spacing: 10) {
                HStack {
                    Text("MẶT NẠ BẦU TRỜI / NỀN TRÊN (GRADIENT)")
                        .font(.caption2.bold())
                        .foregroundStyle(Color(hex: "60A5FA"))
                    Spacer()
                    Button("Đặt lại") {
                        vm.recipe.manualFormula.masking.skyGradient = .identity
                        vm.commitCurrentState()
                        vm.scheduleRender(immediate: true)
                    }
                    .font(.caption2.bold())
                    .foregroundStyle(CamIDTheme.textSecondary)
                }

                ParameterSliderRow(title: "Phơi sáng bầu trời", value: $vm.recipe.manualFormula.masking.skyGradient.exposure, range: -1.5...1.5, displayMultiplier: 66) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.masking.skyGradient.exposure) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Bão hòa bầu trời", value: $vm.recipe.manualFormula.masking.skyGradient.saturation, range: -0.8...0.8) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.masking.skyGradient.saturation) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Nhiệt độ bầu trời", value: $vm.recipe.manualFormula.masking.skyGradient.temperature, range: -0.8...0.8) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.masking.skyGradient.temperature) { _, _ in vm.scheduleRender() }
                ParameterSliderRow(title: "Độ phủ vùng trời", value: $vm.recipe.manualFormula.masking.skyFeather, range: 0.15...0.85, defaultValue: 0.45, unitSuffix: "%") { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.masking.skyFeather) { _, _ in vm.scheduleRender() }
            }
            .padding(12)
            .camIDCard(cornerRadius: 14)
        }
    }

    // MARK: - 6, 7, 8. Film FX (Halation, Light Leak, Dust, Grain, Vignette, Bokeh Blur)

    private var effectsSection: some View {
        VStack(spacing: 12) {
            Text("HIỆU ỨNG PHIM ĐIỆN ẢNH")
                .font(.caption2.bold())
                .foregroundStyle(CamIDTheme.champagneGold)
                .frame(maxWidth: .infinity, alignment: .leading)

            ParameterSliderRow(
                title: "Halation (Quầng đỏ ánh đèn phim 800T)",
                value: $vm.recipe.manualFormula.halation,
                range: 0...1.0
            ) { vm.commitCurrentState() }
            .onChange(of: vm.recipe.manualFormula.halation) { _, _ in vm.scheduleRender() }

            VStack(alignment: .leading, spacing: 6) {
                Text("Lọt sáng phim (Light Leak)")
                    .font(.caption.bold())
                    .foregroundStyle(CamIDTheme.pureWhite)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(LightLeakStyle.allCases) { style in
                            let selected = (vm.recipe.manualFormula.lightLeakStyle == style)
                            Button {
                                vm.recipe.manualFormula.lightLeakStyle = style
                                if style != .none && vm.recipe.manualFormula.lightLeakIntensity < 0.1 {
                                    vm.recipe.manualFormula.lightLeakIntensity = 0.6
                                }
                                vm.commitCurrentState()
                                vm.scheduleRender(immediate: true)
                            } label: {
                                Text(style.rawValue)
                                    .font(.caption2.bold())
                                    .foregroundStyle(selected ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(selected ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                            }
                        }
                    }
                }
                if vm.recipe.manualFormula.lightLeakStyle != .none {
                    ParameterSliderRow(
                        title: "Cường độ lọt sáng",
                        value: $vm.recipe.manualFormula.lightLeakIntensity,
                        range: 0...1.0
                    ) { vm.commitCurrentState() }
                    .onChange(of: vm.recipe.manualFormula.lightLeakIntensity) { _, _ in vm.scheduleRender() }
                }
            }

            ParameterSliderRow(
                title: "Bụi phim cổ điển (Film Dust)",
                value: $vm.recipe.manualFormula.filmDust,
                range: 0...1.0
            ) { vm.commitCurrentState() }
            .onChange(of: vm.recipe.manualFormula.filmDust) { _, _ in vm.scheduleRender() }

            ParameterSliderRow(
                title: "Hiệu ứng hạt phim",
                value: $vm.recipe.manualFormula.grain,
                range: 0...1.0
            ) { vm.commitCurrentState() }
            .onChange(of: vm.recipe.manualFormula.grain) { _, _ in vm.scheduleRender() }

            ParameterSliderRow(
                title: "Hiệu ứng tối góc",
                value: $vm.recipe.manualFormula.vignette,
                range: 0...1.0
            ) { vm.commitCurrentState() }
            .onChange(of: vm.recipe.manualFormula.vignette) { _, _ in vm.scheduleRender() }

            ParameterSliderRow(
                title: "Làm mờ nhẹ (Ánh mơ màng)",
                value: $vm.recipe.manualFormula.softBlur,
                range: 0...1.0
            ) { vm.commitCurrentState() }
            .onChange(of: vm.recipe.manualFormula.softBlur) { _, _ in vm.scheduleRender() }

            Divider().overlay(Color.white.opacity(0.1))

            VStack(alignment: .leading, spacing: 6) {
                ParameterSliderRow(
                    title: "Làm mờ hậu cảnh (Chiều sâu / Chủ thể)",
                    value: $vm.recipe.manualFormula.backgroundBlur,
                    range: 0...1.0
                ) { vm.commitCurrentState() }
                .onChange(of: vm.recipe.manualFormula.backgroundBlur) { _, _ in vm.scheduleRender() }

                Text("Tự động sử dụng dữ liệu chiều sâu chân dung nếu ảnh có, hoặc tách chủ thể thông minh bằng Vision.")
                    .font(.caption2)
                    .foregroundStyle(CamIDTheme.textSecondary)
            }
        }
        .padding(12)
        .camIDCard(cornerRadius: 14)
    }
}
