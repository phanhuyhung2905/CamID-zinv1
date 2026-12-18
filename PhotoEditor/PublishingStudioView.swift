import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Inline Framing, Date Stamp & Watermark Editor Panel

struct FramingAndWatermarkPanel: View {
    @ObservedObject var vm: PhotoEditorViewModel

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 14) {
                // 1. Khung viền Leica / Polaroid / 35mm EXIF
                VStack(alignment: .leading, spacing: 10) {
                    Text("KHUNG VIỀN NGHỆ THUẬT & IN THÔNG SỐ EXIF THẬT")
                        .font(.caption2.bold())
                        .foregroundStyle(CamIDTheme.champagneGold)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(PhotoFrameStyle.allCases) { style in
                                let selected = (vm.recipe.framing.frameStyle == style)
                                Button {
                                    vm.pushUndoCheckpoint()
                                    vm.recipe.framing.frameStyle = style
                                    vm.commitCurrentState()
                                    vm.scheduleRender(immediate: true)
                                } label: {
                                    Text(style.rawValue)
                                        .font(.caption.bold())
                                        .foregroundStyle(selected ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(selected ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                                }
                            }
                        }
                    }

                    if vm.recipe.framing.frameStyle != .none {
                        Toggle("Tự động in thông số EXIF thật (Tiêu cự · f/ · ISO)", isOn: $vm.recipe.framing.showEXIFInFrame)
                            .font(.caption)
                            .foregroundStyle(CamIDTheme.pureWhite)
                            .tint(CamIDTheme.champagneGold)
                            .onChange(of: vm.recipe.framing.showEXIFInFrame) { _, _ in vm.scheduleRender(immediate: true) }

                        TextField("Chú thích tùy chọn dưới khung ảnh...", text: $vm.recipe.framing.customCaption)
                            .font(.caption)
                            .padding(10)
                            .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(CamIDTheme.pureWhite)
                            .onChange(of: vm.recipe.framing.customCaption) { _, _ in vm.scheduleRender() }
                    }
                }
                .padding(12)
                .camIDCard(cornerRadius: 14)

                // 2. Film Date Stamp
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Đóng dấu ngày kiểu máy phim ('26 12 18)", isOn: $vm.recipe.framing.dateStampEnabled)
                        .font(.caption.bold())
                        .foregroundStyle(CamIDTheme.pureWhite)
                        .tint(CamIDTheme.champagneGold)
                        .onChange(of: vm.recipe.framing.dateStampEnabled) { _, _ in vm.scheduleRender(immediate: true) }

                    if vm.recipe.framing.dateStampEnabled {
                        TextField("Để trống = lấy ngày chụp EXIF / hôm nay", text: $vm.recipe.framing.dateStampCustomText)
                            .font(.caption)
                            .padding(10)
                            .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(CamIDTheme.pureWhite)
                            .onChange(of: vm.recipe.framing.dateStampCustomText) { _, _ in vm.scheduleRender() }
                    }
                }
                .padding(12)
                .camIDCard(cornerRadius: 14)

                // 3. Photographer Watermark (Chữ ký nhiếp ảnh gia)
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Chữ ký nhiếp ảnh gia (Watermark)", isOn: $vm.recipe.framing.watermark.isEnabled)
                        .font(.caption.bold())
                        .foregroundStyle(CamIDTheme.pureWhite)
                        .tint(CamIDTheme.champagneGold)
                        .onChange(of: vm.recipe.framing.watermark.isEnabled) { _, _ in vm.scheduleRender(immediate: true) }

                    if vm.recipe.framing.watermark.isEnabled {
                        TextField("Tên chữ ký (VD: CamID · ZIN)", text: $vm.recipe.framing.watermark.text)
                            .font(.caption)
                            .padding(10)
                            .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(CamIDTheme.pureWhite)
                            .onChange(of: vm.recipe.framing.watermark.text) { _, _ in vm.scheduleRender() }

                        Toggle("Kèm biểu tượng logo ZIN", isOn: $vm.recipe.framing.watermark.showLogo)
                            .font(.caption)
                            .foregroundStyle(CamIDTheme.pureWhite)
                            .tint(CamIDTheme.champagneGold)
                            .onChange(of: vm.recipe.framing.watermark.showLogo) { _, _ in vm.scheduleRender(immediate: true) }

                        Picker("Vị trí chữ ký", selection: $vm.recipe.framing.watermark.position) {
                            ForEach(WatermarkPosition.allCases) { pos in
                                Text(pos.rawValue).tag(pos)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(CamIDTheme.champagneGold)
                        .onChange(of: vm.recipe.framing.watermark.position) { _, _ in vm.scheduleRender(immediate: true) }

                        ParameterSliderRow(
                            title: "Độ rõ chữ ký",
                            value: $vm.recipe.framing.watermark.opacity,
                            range: 0.15...1.0,
                            defaultValue: 0.78,
                            unitSuffix: "%"
                        ) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.framing.watermark.opacity) { _, _ in vm.scheduleRender() }

                        ParameterSliderRow(
                            title: "Kích thước chữ ký",
                            value: $vm.recipe.framing.watermark.sizeScale,
                            range: 0.6...1.8,
                            defaultValue: 1.0,
                            unitSuffix: "%"
                        ) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.framing.watermark.sizeScale) { _, _ in vm.scheduleRender() }
                    }
                }
                .padding(12)
                .camIDCard(cornerRadius: 14)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
    }
}

// MARK: - Publishing, .cube LUT, QR Recipe & Collage Studio Sheet

struct PublishingAndLUTStudioSheet: View {
    @ObservedObject var vm: PhotoEditorViewModel
    @ObservedObject var photoLibrary: PhotoLibraryService
    @ObservedObject var preferences: PreferencesStore

    @Environment(\.dismiss) private var dismiss
    @State private var activeTab: StudioTab = .lutAndQR
    @State private var showCubeImporter = false
    @State private var qrPhotoPickerItem: PhotosPickerItem? = nil
    @State private var studioStatus: String? = nil

    // Collage Studio State
    @State private var collagePickerItems: [PhotosPickerItem] = []
    @State private var collageImages: [UIImage] = []
    @State private var collageLayout: CollageLayout = .twoHorizontal
    @State private var collageSpacing: CGFloat = 14
    @State private var collageBackground: CollageBackground = .dark

    enum StudioTab: String, CaseIterable {
        case lutAndQR = "LUT & Mã QR"
        case carousel = "Tách Carousel"
        case collage = "Ghép khung"
    }

    enum CollageLayout: String, CaseIterable, Identifiable {
        case twoHorizontal = "2 Ảnh Ngang"
        case twoVertical = "2 Ảnh Dọc"
        case threeFilm = "3 Khung Phim"
        case fourGrid = "4 Ảnh Vuông"
        var id: String { rawValue }
    }

    enum CollageBackground: String, CaseIterable, Identifiable {
        case dark = "Đen than"
        case white = "Trắng sữa"
        case champagne = "Vàng nhạt"
        var id: String { rawValue }

        var uiColor: UIColor {
            switch self {
            case .dark: return UIColor(red: 0.06, green: 0.065, blue: 0.08, alpha: 1.0)
            case .white: return UIColor(red: 0.97, green: 0.97, blue: 0.96, alpha: 1.0)
            case .champagne: return UIColor(red: 0.92, green: 0.87, blue: 0.76, alpha: 1.0)
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                VStack(spacing: 14) {
                    Picker("Công cụ", selection: $activeTab) {
                        ForEach(StudioTab.allCases, id: \.self) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)

                    if let status = studioStatus {
                        Text(status)
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .padding(.horizontal, 14)
                            .multilineTextAlignment(.center)
                    }

                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 16) {
                            switch activeTab {
                            case .lutAndQR:
                                lutAndQRSection
                            case .carousel:
                                carouselSplitSection
                            case .collage:
                                collageStudioSection
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle("Phòng Xuất Bản & LUT")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
            .fileImporter(
                isPresented: $showCubeImporter,
                allowedContentTypes: [.data, .plainText, .item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    do {
                        let lut = try LUTAndQRService.parseCubeFile(from: url)
                        vm.applyImportedLUT(lut)
                        studioStatus = "Đã nhập và áp dụng 3D LUT “\(lut.name)” (\(lut.dimension)³)!"
                    } catch {
                        studioStatus = error.localizedDescription
                    }
                case .failure(let err):
                    studioStatus = "Không thể mở tệp: \(err.localizedDescription)"
                }
            }
            .onChange(of: qrPhotoPickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let ui = UIImage(data: data),
                       let decoded = LUTAndQRService.scanQRCodeFromImage(ui) {
                        vm.applyDecodedQRRecipe(decoded)
                        studioStatus = "Đã quét và áp dụng công thức màu “\(decoded.name)”!"
                    } else {
                        studioStatus = "Không tìm thấy mã QR công thức CamID hợp lệ trong ảnh đã chọn."
                    }
                    qrPhotoPickerItem = nil
                }
            }
            .onChange(of: collagePickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    var loaded: [UIImage] = []
                    for it in items {
                        if let data = try? await it.loadTransferable(type: Data.self),
                           let ui = ImageUtilities.downsample(data: data, maxPixelSize: 1600) {
                            loaded.append(ui)
                        }
                    }
                    collageImages = loaded
                    collagePickerItems = []
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 1. .cube 3D LUT & QR Code Recipe Section

    private var lutAndQRSection: some View {
        VStack(spacing: 16) {
            // Import / Export .cube 3D LUT
            VStack(alignment: .leading, spacing: 12) {
                Text("NHẬP / XUẤT 3D LUT (.CUBE)")
                    .font(.caption.bold())
                    .foregroundStyle(CamIDTheme.champagneGold)

                Text("Nhập trực tiếp tệp .cube điện ảnh (DaVinci, Lightroom, Premiere) hoặc xuất công thức màu hiện tại thành tệp .cube chuẩn 17×17×17.")
                    .font(.caption)
                    .foregroundStyle(CamIDTheme.textSecondary)

                if let lut = vm.loadedCustomLUT {
                    VStack(spacing: 8) {
                        HStack {
                            Text("Đang dùng LUT: \(lut.name) (\(lut.dimension)³)")
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Spacer()
                            Button("Gỡ LUT") {
                                vm.clearImportedLUT()
                                studioStatus = "Đã gỡ 3D LUT bên ngoài."
                            }
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.dangerRed)
                        }

                        ParameterSliderRow(
                            title: "Cường độ 3D LUT",
                            value: $vm.recipe.importedLUTIntensity,
                            range: 0.0...1.0,
                            defaultValue: 1.0,
                            unitSuffix: "%"
                        ) { vm.commitCurrentState() }
                        .onChange(of: vm.recipe.importedLUTIntensity) { _, _ in vm.scheduleRender() }
                    }
                    .padding(10)
                    .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 12))
                }

                HStack(spacing: 10) {
                    Button {
                        showCubeImporter = true
                    } label: {
                        Label("Nhập tệp .cube", systemImage: "square.and.arrow.down")
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.deepBlack)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
                    }

                    let exportedCube = LUTAndQRService.exportFormulaAsCube(
                        formula: vm.effectiveFormula,
                        name: vm.activePreset?.name ?? "CamID_Custom"
                    )
                    ShareLink(item: exportedCube, preview: SharePreview(exportedCube.fileName)) {
                        Label("Xuất tệp .cube", systemImage: "square.and.arrow.up")
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.pureWhite)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(CamIDTheme.surfaceGray, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(14)
            .camIDCard()

            // QR Code Recipe Share & Scan
            VStack(alignment: .leading, spacing: 12) {
                Text("CHIA SẺ & NHẬP CÔNG THỨC BẰNG MÃ QR")
                    .font(.caption.bold())
                    .foregroundStyle(CamIDTheme.champagneGold)

                if let qrImage = LUTAndQRService.generateQRCodeImage(
                    for: vm.recipe,
                    name: vm.activePreset?.name ?? "Công thức CamID"
                ) {
                    HStack(spacing: 14) {
                        Image(uiImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 112, height: 112)
                            .padding(8)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 12))

                        VStack(alignment: .leading, spacing: 6) {
                            Text(vm.activePreset?.name ?? "Công thức cá nhân")
                                .font(.subheadline.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("Lưu mã QR này hoặc gửi bạn bè để nhập nhanh công thức màu vào CamID chỉ bằng 1 chạm.")
                                .font(.caption2)
                                .foregroundStyle(CamIDTheme.textSecondary)

                            Button("Lưu thẻ QR về Ảnh") {
                                Task {
                                    if let png = qrImage.pngData() {
                                        let res = await photoLibrary.saveNewPhotoData(png)
                                        if case .success = res {
                                            studioStatus = "Đã lưu mã QR công thức vào Thư viện Ảnh!"
                                        }
                                    }
                                }
                            }
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.champagneGold)
                        }
                    }
                }

                PhotosPicker(selection: $qrPhotoPickerItem, matching: .images) {
                    HStack(spacing: 8) {
                        Image(systemName: "qrcode.viewfinder")
                        Text("Quét mã QR công thức từ ảnh trong Thư viện")
                            .font(.caption.bold())
                    }
                    .foregroundStyle(CamIDTheme.pureWhite)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(CamIDTheme.surfaceGray, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(14)
            .camIDCard()
        }
    }

    // MARK: - 2. Seamless Carousel Split (2 or 3 Frames for Instagram / Threads)

    private var carouselSplitSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("TÁCH ẢNH LIỀN MẠCH (CAROUSEL PANORAMA)")
                .font(.caption.bold())
                .foregroundStyle(CamIDTheme.champagneGold)

            Text("Tự động cắt ảnh đang chỉnh thành 2 hoặc 3 khung liền mạch chuẩn đăng Instagram / Threads / Facebook mà không lệch đường nối.")
                .font(.caption)
                .foregroundStyle(CamIDTheme.textSecondary)

            if let preview = vm.renderedPreviewImage ?? vm.previewSourceImage {
                ZStack {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    HStack(spacing: 0) {
                        Spacer()
                        Rectangle().fill(CamIDTheme.champagneGold).frame(width: 1.5)
                        Spacer()
                        Rectangle().fill(CamIDTheme.champagneGold).frame(width: 1.5)
                        Spacer()
                    }
                }
                .frame(maxHeight: 200)
            }

            HStack(spacing: 12) {
                ChampagnePrimaryButton(title: "Tách 2 khung", icon: "rectangle.split.2x1", isDisabled: !vm.hasImage) {
                    Task {
                        let ok = await vm.exportCarouselSplit(slices: 2, photoLibrary: photoLibrary, preferences: preferences)
                        studioStatus = ok ? "Đã xuất 2 ảnh Carousel liền mạch vào Thư viện!" : "Chưa có ảnh để tách."
                    }
                }

                ChampagnePrimaryButton(title: "Tách 3 khung", icon: "rectangle.split.3x1", isDisabled: !vm.hasImage) {
                    Task {
                        let ok = await vm.exportCarouselSplit(slices: 3, photoLibrary: photoLibrary, preferences: preferences)
                        studioStatus = ok ? "Đã xuất 3 ảnh Carousel liền mạch vào Thư viện!" : "Chưa có ảnh để tách."
                    }
                }
            }
        }
        .padding(14)
        .camIDCard()
    }

    // MARK: - 3. Minimalist Collage Studio (2–4 Photos)

    private var collageStudioSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("GHÉP KHUNG ẢNH TỐI GIẢN (2 – 4 ẢNH)")
                .font(.caption.bold())
                .foregroundStyle(CamIDTheme.champagneGold)

            PhotosPicker(selection: $collagePickerItems, maxSelectionCount: 4, matching: .images) {
                HStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                    Text(collageImages.isEmpty ? "Chọn 2 đến 4 ảnh để ghép khung" : "Đổi ảnh ghép (đã chọn \(collageImages.count) ảnh)")
                        .font(.caption.bold())
                }
                .foregroundStyle(CamIDTheme.deepBlack)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
            }

            // Layout selector
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CollageLayout.allCases) { lay in
                        Button { collageLayout = lay } label: {
                            Text(lay.rawValue)
                                .font(.caption.bold())
                                .foregroundStyle(collageLayout == lay ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(collageLayout == lay ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                        }
                    }
                }
            }

            // Frame background color
            Picker("Màu nền khung", selection: $collageBackground) {
                ForEach(CollageBackground.allCases) { bg in
                    Text(bg.rawValue).tag(bg)
                }
            }
            .pickerStyle(.segmented)

            if let previewCollage = renderCollageImage(canvasSide: 900) {
                Image(uiImage: previewCollage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 260)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                ChampagnePrimaryButton(title: "Lưu ảnh ghép độ phân giải cao", icon: "square.and.arrow.down") {
                    Task {
                        if let hiRes = renderCollageImage(canvasSide: 2160),
                           let data = ImageUtilities.encode(hiRes, format: preferences.exportFormat, quality: preferences.exportQuality) {
                            let res = await photoLibrary.saveNewPhotoData(data)
                            if case .success = res {
                                studioStatus = "Đã lưu ảnh ghép (2160px) vào Thư viện!"
                            }
                        }
                    }
                }
            } else {
                Text("Chọn ít nhất 2 ảnh để xem trước bố cục ghép khung.")
                    .font(.caption)
                    .foregroundStyle(CamIDTheme.textMuted)
            }
        }
        .padding(14)
        .camIDCard()
    }

    private func renderCollageImage(canvasSide: CGFloat) -> UIImage? {
        guard collageImages.count >= 2 else { return nil }
        let pad = collageSpacing * (canvasSide / 900.0)
        let size = CGSize(width: canvasSide, height: canvasSide)
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true

        func drawAspectFill(_ img: UIImage, in rect: CGRect, ctx: CGContext) {
            ctx.saveGState()
            UIBezierPath(roundedRect: rect, cornerRadius: pad * 0.45).addClip()
            let scale = max(rect.width / max(1, img.size.width), rect.height / max(1, img.size.height))
            let dw = img.size.width * scale
            let dh = img.size.height * scale
            let drawRect = CGRect(x: rect.midX - dw / 2, y: rect.midY - dh / 2, width: dw, height: dh)
            img.draw(in: drawRect)
            ctx.restoreGState()
        }

        return UIGraphicsImageRenderer(size: size, format: fmt).image { rendererCtx in
            let cg = rendererCtx.cgContext
            collageBackground.uiColor.setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            let innerW = canvasSide - pad * 2
            let innerH = canvasSide - pad * 2

            switch collageLayout {
            case .twoHorizontal:
                let cellW = (innerW - pad) / 2
                drawAspectFill(collageImages[0], in: CGRect(x: pad, y: pad, width: cellW, height: innerH), ctx: cg)
                drawAspectFill(collageImages[1], in: CGRect(x: pad + cellW + pad, y: pad, width: cellW, height: innerH), ctx: cg)
            case .twoVertical:
                let cellH = (innerH - pad) / 2
                drawAspectFill(collageImages[0], in: CGRect(x: pad, y: pad, width: innerW, height: cellH), ctx: cg)
                drawAspectFill(collageImages[1], in: CGRect(x: pad, y: pad + cellH + pad, width: innerW, height: cellH), ctx: cg)
            case .threeFilm:
                let cellH = (innerH - pad * 2) / 3
                for i in 0..<3 {
                    let img = collageImages[min(i, collageImages.count - 1)]
                    drawAspectFill(img, in: CGRect(x: pad, y: pad + CGFloat(i) * (cellH + pad), width: innerW, height: cellH), ctx: cg)
                }
            case .fourGrid:
                let cellW = (innerW - pad) / 2
                let cellH = (innerH - pad) / 2
                for i in 0..<4 {
                    let img = collageImages[min(i, collageImages.count - 1)]
                    let col = CGFloat(i % 2)
                    let row = CGFloat(i / 2)
                    drawAspectFill(img, in: CGRect(x: pad + col * (cellW + pad), y: pad + row * (cellH + pad), width: cellW, height: cellH), ctx: cg)
                }
            }
        }
    }
}
