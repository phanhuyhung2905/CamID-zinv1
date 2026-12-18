import SwiftUI
import PhotosUI

// MARK: - Unified AI Subject Cutout, ID Photo, Magazine Text, Video Frame, Privacy Brush, 35mm Strip & Album Sync Sheet

struct AIStudioAndToolsSheet: View {
    @ObservedObject var vm: PhotoEditorViewModel
    @ObservedObject var photoLibrary: PhotoLibraryService
    @ObservedObject var preferences: PreferencesStore

    @Environment(\.dismiss) private var dismiss
    @State private var activeTab: AIToolTab = .cutoutAndID
    @State private var statusBanner: String? = nil
    @State private var isBusy = false

    // 1. Cutout & ID Photo State
    @State private var cutoutMode: CutoutBackgroundMode = .transparentPNG
    @State private var cutoutBlurRadius: Double = 22.0
    @State private var cutoutResult: UIImage? = nil
    @State private var idSizePreset: IDPhotoSizePreset = .cm3x4
    @State private var idBgChoice: IDBackgroundChoice = .blue
    @State private var idPrint4Up: Bool = false

    // 2. Magazine Depth Text State
    @State private var magTitle: String = "CAMID"
    @State private var magSubtitle: String = "NHIẾP ẢNH TRONG TẦM TAY"
    @State private var magYPosition: Double = 0.28
    @State private var magFontScale: Double = 1.0
    @State private var magColorChoice: MagTextColorChoice = .champagne
    @State private var magResult: UIImage? = nil

    // 3. 4K Video Frame Extractor State
    @State private var videoPickerItem: PhotosPickerItem? = nil
    @State private var pickedVideoURL: URL? = nil
    @State private var videoDuration: Double = 1.0
    @State private var videoScrubSeconds: Double = 0.0
    @State private var extractedFrame: UIImage? = nil

    // 4. Privacy Smart Blur / Pixelate Brush State
    @State private var privacyStyle: PrivacyBlurStyle = .frostedBlur
    @State private var privacyBrushSize: Double = 0.08
    @State private var privacyStrokes: [PrivacyBrushStroke] = []
    @State private var activeStrokePoints: [CGPoint] = []
    @State private var privacyPreview: UIImage? = nil

    // 5. Classic 35mm Film Strip State
    @State private var stripPickerItems: [PhotosPickerItem] = []
    @State private var stripSourceImages: [UIImage] = []
    @State private var stripStock: FilmStripStock = .kodakPortra
    @State private var stripShowDate: Bool = true

    // 6. Album Color Sync State
    @State private var syncPickerItems: [PhotosPickerItem] = []
    @State private var syncSelectedPreset: ColorPreset = PresetLibrary.builtInPresets[0]
    @State private var syncProgress: String? = nil

    enum AIToolTab: String, CaseIterable {
        case cutoutAndID = "Tách nền & Thẻ"
        case depthText = "Chữ sau người"
        case videoFrame = "Tách ảnh Video"
        case privacyBrush = "Che riêng tư"
        case filmStrip = "Dải phim 35mm"
        case albumSync = "Đồng bộ bộ ảnh"
    }

    enum IDBackgroundChoice: String, CaseIterable, Identifiable {
        case blue = "Xanh thẻ"
        case white = "Trắng"
        case lightGray = "Xám sáng"
        var id: String { rawValue }
        var uiColor: UIColor {
            switch self {
            case .blue: return UIColor(red: 0.14, green: 0.48, blue: 0.85, alpha: 1)
            case .white: return UIColor(red: 0.98, green: 0.98, blue: 0.98, alpha: 1)
            case .lightGray: return UIColor(red: 0.88, green: 0.89, blue: 0.91, alpha: 1)
            }
        }
    }

    enum MagTextColorChoice: String, CaseIterable, Identifiable {
        case champagne = "Vàng Gold"
        case white = "Trắng"
        case crimson = "Đỏ Tạp Chí"
        var id: String { rawValue }
        var uiColor: UIColor {
            switch self {
            case .champagne: return UIColor(red: 0.86, green: 0.74, blue: 0.49, alpha: 1)
            case .white: return .white
            case .crimson: return UIColor(red: 0.90, green: 0.22, blue: 0.26, alpha: 1)
            }
        }
    }

    private var workingSourceImage: UIImage? {
        vm.renderedPreviewImage ?? vm.previewSourceImage
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                VStack(spacing: 10) {
                    // Horizontal Tool Selector
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(AIToolTab.allCases, id: \.self) { tab in
                                Button {
                                    activeTab = tab
                                    statusBanner = nil
                                } label: {
                                    Text(tab.rawValue)
                                        .font(.caption.bold())
                                        .foregroundStyle(activeTab == tab ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(activeTab == tab ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                    }

                    if let status = statusBanner {
                        Text(status)
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .padding(.horizontal, 14)
                            .multilineTextAlignment(.center)
                    }

                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 14) {
                            switch activeTab {
                            case .cutoutAndID: cutoutAndIDSection
                            case .depthText: depthTextSection
                            case .videoFrame: videoFrameSection
                            case .privacyBrush: privacyBrushSection
                            case .filmStrip: filmStripSection
                            case .albumSync: albumSyncSection
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle("Phòng AI & Công Cụ Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }
                        .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
            .onChange(of: videoPickerItem) { _, item in
                guard let item else { return }
                Task {
                    isBusy = true
                    statusBanner = "Đang nạp video để tách khung hình..."
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("CamID_Extract_\(UUID().uuidString.prefix(6)).mov")
                        try? data.write(to: tmp)
                        pickedVideoURL = tmp
                        let dur = await VideoFrameExtractorService.loadDurationSeconds(url: tmp)
                        videoDuration = dur
                        videoScrubSeconds = min(0.5, dur * 0.2)
                        extractedFrame = await VideoFrameExtractorService.extractFrame(url: tmp, at: videoScrubSeconds)
                        statusBanner = String(format: "Đã mở video dài %.1f giây · Kéo thanh trượt để chọn khung nét nhất!", dur)
                    }
                    isBusy = false
                    videoPickerItem = nil
                }
            }
            .onChange(of: stripPickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    var loaded: [UIImage] = []
                    for it in items {
                        if let data = try? await it.loadTransferable(type: Data.self),
                           let ui = ImageUtilities.downsample(data: data, maxPixelSize: 1200) {
                            loaded.append(ui)
                        }
                    }
                    stripSourceImages = loaded
                    stripPickerItems = []
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 1. AI Subject Cutout & ID Photo Studio

    private var cutoutAndIDSection: some View {
        VStack(spacing: 14) {
            if let img = cutoutResult ?? workingSourceImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 240)
                    .frame(maxWidth: .infinity)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                noPhotoNotice
            }

            // Part A: 1-Tap AI Cutout
            VStack(alignment: .leading, spacing: 10) {
                Text("TÁCH NỀN CHỦ THỂ 1 CHẠM (VISION AI)")
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(CutoutBackgroundMode.allCases) { m in
                            Button { cutoutMode = m } label: {
                                Text(m.rawValue)
                                    .font(.caption.bold())
                                    .foregroundStyle(cutoutMode == m ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                    .padding(.horizontal, 11).padding(.vertical, 6)
                                    .background(cutoutMode == m ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                            }
                        }
                    }
                }

                if cutoutMode == .dslrBlur {
                    HStack {
                        Text("Độ mờ hậu cảnh DSLR").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                        Spacer()
                        Text("\(Int(cutoutBlurRadius))px").font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                    }
                    Slider(value: $cutoutBlurRadius, in: 8...45).tint(CamIDTheme.champagneGold)
                }

                ChampagnePrimaryButton(title: isBusy ? "AI đang tách chủ thể..." : "Chạy AI Tách Nền Ngay", icon: "person.and.background.dotted", isDisabled: workingSourceImage == nil || isBusy) {
                    runCutout()
                }
            }
            .padding(14).camIDCard()

            // Part B: ID Photo 3x4 / 4x6 / Passport
            VStack(alignment: .leading, spacing: 10) {
                Text("STUDIO ẢNH THẺ CHUẨN (3×4 · 4×6 · HỘ CHIẾU)")
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

                Picker("Kích thước", selection: $idSizePreset) {
                    ForEach(IDPhotoSizePreset.allCases) { p in Text(p.rawValue).tag(p) }
                }.pickerStyle(.segmented)

                Picker("Màu nền ảnh thẻ", selection: $idBgChoice) {
                    ForEach(IDBackgroundChoice.allCases) { b in Text(b.rawValue).tag(b) }
                }.pickerStyle(.segmented)

                Toggle("Dàn sẵn tờ in 4 ảnh khổ 10×15cm", isOn: $idPrint4Up)
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite).tint(CamIDTheme.champagneGold)

                Button {
                    runIDPhoto()
                } label: {
                    Label("Tạo Ảnh Thẻ Chuẩn", systemImage: "person.text.rectangle.fill")
                        .font(.caption.bold())
                        .foregroundStyle(CamIDTheme.pureWhite)
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(CamIDTheme.surfaceGray, in: RoundedRectangle(cornerRadius: 12))
                }
                .disabled(workingSourceImage == nil || isBusy)
            }
            .padding(14).camIDCard()

            if let out = cutoutResult {
                HStack(spacing: 10) {
                    ChampagnePrimaryButton(title: cutoutMode == .transparentPNG ? "Lưu PNG Trong Suốt" : "Lưu vào Thư viện", icon: "square.and.arrow.down") {
                        saveImageResult(out, asPNG: cutoutMode == .transparentPNG)
                    }
                    Button("Chỉnh tiếp") {
                        if let d = out.jpegData(compressionQuality: 0.95) {
                            vm.loadImage(fromData: d, clearBatch: true)
                            dismiss()
                        }
                    }
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(CamIDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private func runCutout() {
        guard let src = workingSourceImage else { return }
        isBusy = true
        let mode = cutoutMode
        let blur = cutoutBlurRadius
        Task {
            let res = await Task.detached(priority: .userInitiated) {
                AISubjectMaskService.renderCutout(source: src, mode: mode, blurRadius: blur)
            }.value
            await MainActor.run {
                isBusy = false
                if let res {
                    cutoutResult = res
                    statusBanner = "Đã tách chủ thể thành công bằng AI Vision!"
                } else {
                    statusBanner = "Không nhận diện được chủ thể rõ nét trong ảnh này."
                }
            }
        }
    }

    private func runIDPhoto() {
        guard let src = workingSourceImage else { return }
        isBusy = true
        let preset = idSizePreset
        let bg = idBgChoice.uiColor
        let sheet4 = idPrint4Up
        Task {
            let res = await Task.detached(priority: .userInitiated) {
                AISubjectMaskService.renderIDPhoto(source: src, preset: preset, bgColor: bg, printSheet4Up: sheet4)
            }.value
            await MainActor.run {
                isBusy = false
                if let res {
                    cutoutResult = res
                    statusBanner = sheet4 ? "Đã tạo tờ in 4 ảnh thẻ \(preset.rawValue)!" : "Đã tạo ảnh thẻ \(preset.rawValue) chuẩn khuôn mặt!"
                }
            }
        }
    }

    // MARK: - 2. Magazine Cover Depth Text (Chữ Ẩn Sau Chủ Thể)

    private var depthTextSection: some View {
        VStack(spacing: 14) {
            if let img = magResult ?? workingSourceImage {
                Image(uiImage: img)
                    .resizable().scaledToFit()
                    .frame(maxHeight: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                noPhotoNotice
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("CHỮ ẨN SAU CHỦ THỂ (BÌA TẠP CHÍ / POSTER)")
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

                TextField("Tiêu đề lớn (VD: SAIGON, VOGUE, ZIN)", text: $magTitle)
                    .font(.subheadline.bold()).padding(10)
                    .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(CamIDTheme.pureWhite)

                TextField("Dòng phụ phía trên...", text: $magSubtitle)
                    .font(.caption).padding(10)
                    .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(CamIDTheme.pureWhite)

                Picker("Màu chữ", selection: $magColorChoice) {
                    ForEach(MagTextColorChoice.allCases) { c in Text(c.rawValue).tag(c) }
                }.pickerStyle(.segmented)

                HStack {
                    Text("Vị trí cao/thấp").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                    Slider(value: $magYPosition, in: 0.14...0.75).tint(CamIDTheme.champagneGold)
                }
                HStack {
                    Text("Cỡ chữ").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                    Slider(value: $magFontScale, in: 0.6...1.6).tint(CamIDTheme.champagneGold)
                }

                ChampagnePrimaryButton(title: isBusy ? "Đang tạo chiều sâu..." : "Tạo Bìa Tạp Chí Chữ Sau Người", icon: "textformat.size", isDisabled: workingSourceImage == nil || isBusy) {
                    guard let src = workingSourceImage else { return }
                    isBusy = true
                    let t = magTitle, sub = magSubtitle, col = magColorChoice.uiColor, yf = CGFloat(magYPosition), sc = CGFloat(magFontScale)
                    Task {
                        let out = await Task.detached(priority: .userInitiated) {
                            AISubjectMaskService.renderMagazineDepthText(source: src, title: t, subtitle: sub, textColor: col, yFraction: yf, fontScale: sc)
                        }.value
                        await MainActor.run {
                            isBusy = false
                            magResult = out
                            statusBanner = "Đã tạo hiệu ứng chủ thể nổi đè trước chữ!"
                        }
                    }
                }

                if let out = magResult {
                    ChampagnePrimaryButton(title: "Lưu Ảnh Bìa Vào Thư Viện", icon: "square.and.arrow.down") {
                        saveImageResult(out, asPNG: false)
                    }
                }
            }
            .padding(14).camIDCard()
        }
    }

    // MARK: - 3. 4K Video Frame Extractor

    private var videoFrameSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("TÁCH ẢNH SẮC NÉT TỪNG KHUNG HÌNH VIDEO")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            PhotosPicker(selection: $videoPickerItem, matching: .videos) {
                HStack(spacing: 8) {
                    Image(systemName: "film.fill")
                    Text(pickedVideoURL == nil ? "Chọn Video từ Thư viện iPhone" : "Đổi Video khác")
                        .font(.caption.bold())
                }
                .foregroundStyle(CamIDTheme.deepBlack)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
            }

            if let frame = extractedFrame {
                Image(uiImage: frame)
                    .resizable().scaledToFit()
                    .frame(maxHeight: 260).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                VStack(spacing: 8) {
                    HStack {
                        Text(String(format: "Mốc thời gian: %.2fs / %.2fs", videoScrubSeconds, videoDuration))
                            .font(.caption.monospaced().bold()).foregroundStyle(CamIDTheme.champagneGold)
                        Spacer()
                        Button("-0.1s") { scrubVideo(by: -0.1) }
                            .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(CamIDTheme.surfaceGray, in: Capsule())
                        Button("+0.1s") { scrubVideo(by: 0.1) }
                            .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(CamIDTheme.surfaceGray, in: Capsule())
                    }

                    Slider(value: $videoScrubSeconds, in: 0...max(0.1, videoDuration)) { editing in
                        if !editing { reloadExtractedFrame() }
                    }
                    .tint(CamIDTheme.champagneGold)
                }

                HStack(spacing: 10) {
                    ChampagnePrimaryButton(title: "Lưu Ảnh Này", icon: "square.and.arrow.down") {
                        saveImageResult(frame, asPNG: false)
                    }
                    Button("Chỉnh màu ngay") {
                        if let d = frame.jpegData(compressionQuality: 0.96) {
                            vm.loadImage(fromData: d, clearBatch: true)
                            dismiss()
                        }
                    }
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(CamIDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
        .padding(14).camIDCard()
    }

    private func scrubVideo(by delta: Double) {
        videoScrubSeconds = max(0, min(videoDuration, videoScrubSeconds + delta))
        reloadExtractedFrame()
    }

    private func reloadExtractedFrame() {
        guard let url = pickedVideoURL else { return }
        let sec = videoScrubSeconds
        Task {
            if let img = await VideoFrameExtractorService.extractFrame(url: url, at: sec) {
                extractedFrame = img
            }
        }
    }

    // MARK: - 4. Privacy Smart Blur & Pixelate Brush

    private var privacyBrushSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("BÚT LÀM MỜ & CHE RIÊNG TƯ (BIỂN SỐ · NGƯỜI LẠ)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            if let base = workingSourceImage {
                let displayImg = privacyPreview ?? base
                GeometryReader { geo in
                    let fitSize = aspectFitSize(imageSize: displayImg.size, boundingSize: geo.size)
                    let originX = (geo.size.width - fitSize.width) / 2
                    let originY = (geo.size.height - fitSize.height) / 2

                    ZStack {
                        Image(uiImage: displayImg)
                            .resizable()
                            .scaledToFit()
                            .frame(width: fitSize.width, height: fitSize.height)
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)

                        // Live active drag stroke visual
                        if activeStrokePoints.count > 1 {
                            Path { p in
                                for (i, normPt) in activeStrokePoints.enumerated() {
                                    let pt = CGPoint(x: originX + normPt.x * fitSize.width, y: originY + normPt.y * fitSize.height)
                                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                                }
                            }
                            .stroke(CamIDTheme.champagneGold.opacity(0.65), style: StrokeStyle(lineWidth: CGFloat(privacyBrushSize) * min(fitSize.width, fitSize.height), lineCap: .round, lineJoin: .round))
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                let nx = max(0, min(1, (val.location.x - originX) / max(1, fitSize.width)))
                                let ny = max(0, min(1, (val.location.y - originY) / max(1, fitSize.height)))
                                activeStrokePoints.append(CGPoint(x: nx, y: ny))
                            }
                            .onEnded { _ in
                                guard !activeStrokePoints.isEmpty else { return }
                                privacyStrokes.append(PrivacyBrushStroke(
                                    normalizedPoints: activeStrokePoints,
                                    brushRadiusFraction: CGFloat(privacyBrushSize),
                                    style: privacyStyle
                                ))
                                activeStrokePoints = []
                                privacyPreview = PrivacyBrushRenderer.render(base: base, strokes: privacyStrokes)
                            }
                    )
                }
                .frame(height: 290)
                .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 14))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                Picker("Kiểu che mờ", selection: $privacyStyle) {
                    ForEach(PrivacyBlurStyle.allCases) { st in Text(st.rawValue).tag(st) }
                }.pickerStyle(.segmented)

                HStack {
                    Text("Cỡ cọ tô").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                    Slider(value: $privacyBrushSize, in: 0.03...0.16).tint(CamIDTheme.champagneGold)
                }

                HStack(spacing: 10) {
                    Button("Hoàn tác nét") {
                        guard !privacyStrokes.isEmpty else { return }
                        privacyStrokes.removeLast()
                        privacyPreview = privacyStrokes.isEmpty ? nil : PrivacyBrushRenderer.render(base: base, strokes: privacyStrokes)
                    }
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(CamIDTheme.surfaceGray, in: Capsule())

                    Button("Xóa hết") {
                        privacyStrokes.removeAll()
                        privacyPreview = nil
                    }
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.dangerRed)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(CamIDTheme.surfaceGray, in: Capsule())
                    Spacer()
                }

                if let censored = privacyPreview {
                    ChampagnePrimaryButton(title: "Lưu Ảnh Đã Che Mờ Vào Thư Viện", icon: "checkmark.shield.fill") {
                        saveImageResult(censored, asPNG: false)
                    }
                }
            } else {
                noPhotoNotice
            }
        }
        .padding(14).camIDCard()
    }

    // MARK: - 5. Classic Perforated 35mm Film Strip

    private var filmStripSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("KHUNG DẢI PHIM NHỰA 35MM CỔ ĐIỂN (3–4 ẢNH)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            PhotosPicker(selection: $stripPickerItems, maxSelectionCount: 4, matching: .images) {
                HStack(spacing: 8) {
                    Image(systemName: "film")
                    Text(stripSourceImages.isEmpty ? "Chọn 3 đến 4 ảnh để ghép dải phim" : "Đổi ảnh (đã chọn \(stripSourceImages.count) ảnh)")
                        .font(.caption.bold())
                }
                .foregroundStyle(CamIDTheme.deepBlack)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FilmStripStock.allCases) { s in
                        Button { stripStock = s } label: {
                            Text(s.rawValue)
                                .font(.caption2.bold())
                                .foregroundStyle(stripStock == s ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(stripStock == s ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                        }
                    }
                }
            }

            Toggle("In ngày chụp kiểu máy phim cổ", isOn: $stripShowDate)
                .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite).tint(CamIDTheme.champagneGold)

            if let strip = FilmStrip35mmRenderer.renderStrip(images: stripSourceImages, stock: stripStock, showDate: stripShowDate) {
                Image(uiImage: strip)
                    .resizable().scaledToFit()
                    .frame(maxHeight: 310).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                ChampagnePrimaryButton(title: "Lưu Dải Phim 35mm Vào Thư Viện", icon: "square.and.arrow.down") {
                    saveImageResult(strip, asPNG: false)
                }
            }
        }
        .padding(14).camIDCard()
    }

    // MARK: - 6. Album Color Sync (Synchronize Exposure + White Balance + Preset across up to 20 Photos)

    private var albumSyncSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ĐỒNG BỘ ÁNH SÁNG & MÀU CẢ BỘ ẢNH DU LỊCH (TỐI ĐA 20 ẢNH)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            Text("Tự cân bằng phơi sáng & lệch tông vàng/xanh giữa các tấm chụp khác góc rồi áp chung 1 bộ màu CamID để cả album đồng nhất như chụp bởi 1 nhiếp ảnh gia.")
                .font(.caption).foregroundStyle(CamIDTheme.textSecondary)

            PhotosPicker(selection: $syncPickerItems, maxSelectionCount: 20, matching: .images) {
                HStack(spacing: 8) {
                    Image(systemName: "photo.stack.fill")
                    Text(syncPickerItems.isEmpty ? "Chọn 2–20 ảnh cần đồng bộ màu" : "Đã chọn \(syncPickerItems.count) ảnh · Bấm để chọn lại")
                        .font(.caption.bold())
                }
                .foregroundStyle(CamIDTheme.deepBlack)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
            }

            Text("Chọn bộ màu đồng bộ (\(syncSelectedPreset.name)):")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PresetLibrary.builtInPresets.prefix(24)) { p in
                        let sel = syncSelectedPreset.id == p.id
                        Button { syncSelectedPreset = p } label: {
                            HStack(spacing: 5) {
                                Circle().fill(p.accentColor).frame(width: 8, height: 8)
                                Text(p.name).font(.caption.bold())
                            }
                            .foregroundStyle(sel ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(sel ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                        }
                    }
                }
            }

            if let prog = syncProgress {
                Text(prog).font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
            }

            ChampagnePrimaryButton(
                title: isBusy ? "Đang đồng bộ màu bộ ảnh..." : "Đồng Bộ & Lưu \(syncPickerItems.count) Ảnh",
                icon: "wand.and.stars",
                isDisabled: syncPickerItems.isEmpty || isBusy
            ) {
                runAlbumColorSync()
            }
        }
        .padding(14).camIDCard()
    }

    private func runAlbumColorSync() {
        let items = syncPickerItems
        guard !items.isEmpty, !isBusy else { return }
        isBusy = true
        let preset = syncSelectedPreset
        Task {
            var saved = 0
            for (idx, it) in items.enumerated() {
                await MainActor.run { syncProgress = "Đang cân bằng sáng & áp màu \(idx + 1)/\(items.count)..." }
                guard let raw = try? await it.loadTransferable(type: Data.self),
                      let ui = UIImage(data: raw) else { continue }
                let gradedData: Data? = await Task.detached(priority: .userInitiated) {
                    let out = AlbumColorSyncService.normalizeAndApplyPreset(image: ui, preset: preset)
                    return out.jpegData(compressionQuality: 0.92)
                }.value
                if let d = gradedData {
                    if case .success = await photoLibrary.saveNewPhotoData(d) { saved += 1 }
                }
            }
            await MainActor.run {
                isBusy = false
                syncPickerItems = []
                syncProgress = "Hoàn tất! Đã đồng bộ màu “\(preset.name)” cho \(saved) ảnh vào Thư viện!"
                statusBanner = syncProgress
            }
        }
    }

    // MARK: - Helpers

    private var noPhotoNotice: some View {
        Text("Hãy chọn 1 ảnh trong màn hình Chỉnh ảnh trước để sử dụng công cụ này.")
            .font(.caption)
            .foregroundStyle(CamIDTheme.textMuted)
            .frame(maxWidth: .infinity)
            .padding(20)
            .camIDCard(cornerRadius: 14)
    }

    private func saveImageResult(_ image: UIImage, asPNG: Bool) {
        Task {
            let data = asPNG ? image.pngData() : image.jpegData(compressionQuality: 0.95)
            guard let data else { return }
            let res = await photoLibrary.saveNewPhotoData(data)
            if case .success = res {
                statusBanner = asPNG ? "Đã lưu ảnh PNG trong suốt vào Thư viện!" : "Đã lưu ảnh chất lượng cao vào Thư viện!"
            }
        }
    }

    private func aspectFitSize(imageSize: CGSize, boundingSize: CGSize) -> CGSize {
        let sc = min(boundingSize.width / max(1, imageSize.width), boundingSize.height / max(1, imageSize.height))
        return CGSize(width: imageSize.width * sc, height: imageSize.height * sc)
    }
}

// MARK: - Handwritten Photographer Signature Pad (Vẽ Chữ Ký Tay Làm Con Dấu Bản Quyền)

struct HandwrittenSignaturePadSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onSignatureSaved: () -> Void

    @State private var strokes: [[CGPoint]] = []
    @State private var currentStroke: [CGPoint] = []
    @State private var inkChoice: SignatureInkChoice = .white
    @State private var lineWidth: CGFloat = 5.0

    enum SignatureInkChoice: String, CaseIterable, Identifiable {
        case white = "Mực Trắng"
        case champagne = "Vàng Champagne"
        case black = "Mực Đen"
        var id: String { rawValue }
        var swiftColor: Color {
            switch self {
            case .white: return .white
            case .champagne: return CamIDTheme.champagneGold
            case .black: return .black
            }
        }
        var uiColor: UIColor {
            switch self {
            case .white: return .white
            case .champagne: return UIColor(red: 0.84, green: 0.72, blue: 0.47, alpha: 1)
            case .black: return .black
            }
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                VStack(spacing: 14) {
                    Text("Ký tay trực tiếp tên của bạn (VD: Phan Huy Hùng) — chữ ký được lưu nền trong suốt để đóng lên ảnh!")
                        .font(.caption)
                        .foregroundStyle(CamIDTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)

                    Picker("Màu mực", selection: $inkChoice) {
                        ForEach(SignatureInkChoice.allCases) { c in Text(c.rawValue).tag(c) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)

                    // Drawing Canvas
                    GeometryReader { geo in
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(inkChoice == .black ? Color.white.opacity(0.92) : CamIDTheme.deepBlack)
                            Path { p in
                                for st in strokes {
                                    for (i, pt) in st.enumerated() {
                                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                                    }
                                }
                                for (i, pt) in currentStroke.enumerated() {
                                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                                }
                            }
                            .stroke(inkChoice.swiftColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                        }
                        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(CamIDTheme.champagneGold.opacity(0.45), lineWidth: 1.2))
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    currentStroke.append(val.location)
                                }
                                .onEnded { _ in
                                    if !currentStroke.isEmpty {
                                        strokes.append(currentStroke)
                                        currentStroke = []
                                    }
                                }
                        )
                        .overlay(alignment: .bottomTrailing) {
                            Button("Lưu chữ ký") {
                                if let pngUI = renderSignatureImage(canvasSize: geo.size) {
                                    SignatureStore.shared.save(pngUI)
                                    onSignatureSaved()
                                    dismiss()
                                }
                            }
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.deepBlack)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(CamIDTheme.champagneGold, in: Capsule())
                            .padding(12)
                            .disabled(strokes.isEmpty)
                        }
                    }
                    .frame(height: 240)
                    .padding(.horizontal, 16)

                    HStack(spacing: 12) {
                        Text("Nét bút").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                        Slider(value: $lineWidth, in: 2...12).tint(CamIDTheme.champagneGold)
                        Button("Xóa ký lại") {
                            strokes.removeAll()
                            currentStroke.removeAll()
                        }
                        .font(.caption.bold())
                        .foregroundStyle(CamIDTheme.dangerRed)
                    }
                    .padding(.horizontal, 16)

                    Spacer()
                }
                .padding(.top, 10)
            }
            .navigationTitle("Vẽ Chữ Ký Tay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func renderSignatureImage(canvasSize: CGSize) -> UIImage? {
        guard !strokes.isEmpty, canvasSize.width > 10, canvasSize.height > 10 else { return nil }
        let outW: CGFloat = 900
        let outH = outW * (canvasSize.height / canvasSize.width)
        let sx = outW / canvasSize.width
        let sy = outH / canvasSize.height

        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: outW, height: outH), format: fmt).image { ctx in
            let cg = ctx.cgContext
            cg.setStrokeColor(inkChoice.uiColor.cgColor)
            cg.setLineWidth(lineWidth * sx)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            for st in strokes {
                guard let first = st.first else { continue }
                cg.beginPath()
                cg.move(to: CGPoint(x: first.x * sx, y: first.y * sy))
                for pt in st.dropFirst() {
                    cg.addLine(to: CGPoint(x: pt.x * sx, y: pt.y * sy))
                }
                cg.strokePath()
            }
        }
    }
}
