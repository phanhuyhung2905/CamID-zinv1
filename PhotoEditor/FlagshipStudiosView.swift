import SwiftUI
import CoreMotion
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Unified Flagship Studios Sheet (#19 Relight, #22 Story 9:16, #23 Reels, #24 PDF Book, #30 OCR, #32 Sticker, #39 3D Parallax)

struct FlagshipStudiosSheet: View {
    @ObservedObject var vm: PhotoEditorViewModel
    @ObservedObject var photoLibrary: PhotoLibraryService
    @ObservedObject var preferences: PreferencesStore

    @Environment(\.dismiss) private var dismiss
    @State private var activeTab: FlagshipTab = .parallax3D
    @State private var statusMessage: String? = nil
    @State private var isBusy = false

    // #39 3D Parallax State
    @State private var parallaxBG: UIImage? = nil
    @State private var parallaxFG: UIImage? = nil
    @State private var tiltX: Double = 0.0
    @State private var tiltY: Double = 0.0
    @State private var motionMgr = CMMotionManager()

    // #19 AI Relight State
    @State private var relightStyle: AIRelightStyle = .goldenSun
    @State private var relightIntensity: Double = 0.72
    @State private var relightLightX: Double = 0.25
    @State private var relightResult: UIImage? = nil

    // #22 Story 9:16 Card State
    @State private var storyCardPreview: UIImage? = nil

    // #23 Slideshow Reel 9:16 State
    @State private var reelPickerItems: [PhotosPickerItem] = []
    @State private var reelImages: [UIImage] = []
    @State private var reelPreset: ColorPreset? = PresetLibrary.builtInPresets.first
    @State private var reelAudioURL: URL? = nil
    @State private var showAudioImporter = false

    // #24 PDF Photobook State
    @State private var pdfPickerItems: [PhotosPickerItem] = []
    @State private var pdfImages: [UIImage] = []
    @State private var pdfTitle: String = "Ký Sự Nhiếp Ảnh"
    @State private var pdfSubtitle: String = ""
    @State private var generatedPDFURL: URL? = nil

    // #32 Sticker State
    @State private var stickerOutline: Double = 14.0
    @State private var stickerResult: UIImage? = nil

    // #30 OCR State
    @State private var recognizedOCRText: String = ""

    enum FlagshipTab: String, CaseIterable {
        case parallax3D = "Ảnh Nổi 3D"
        case aiRelight = "Đèn AI 3D"
        case storyCard = "Story 9:16"
        case slideshowReel = "Video Reel"
        case pdfBook = "Sách PDF"
        case sticker = "Sticker PNG"
        case ocrScan = "Đọc Chữ OCR"
    }

    private var currentPhoto: UIImage? {
        vm.renderedPreviewImage ?? vm.previewSourceImage
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                VStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(FlagshipTab.allCases, id: \.self) { tab in
                                Button {
                                    activeTab = tab
                                    statusMessage = nil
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

                    if let status = statusMessage {
                        Text(status)
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .padding(.horizontal, 14)
                            .multilineTextAlignment(.center)
                    }

                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 14) {
                            switch activeTab {
                            case .parallax3D: parallax3DSection
                            case .aiRelight: aiRelightSection
                            case .storyCard: storyCardSection
                            case .slideshowReel: slideshowReelSection
                            case .pdfBook: pdfPhotobookSection
                            case .sticker: stickerSection
                            case .ocrScan: ocrSection
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle("Phòng Flagship 3D & Xuất Bản")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
            .fileImporter(isPresented: $showAudioImporter, allowedContentTypes: [.audio], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result {
                    reelAudioURL = urls.first
                    statusMessage = "Đã chọn nhạc nền: \(urls.first?.lastPathComponent ?? "")"
                }
            }
            .onChange(of: reelPickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    var imgs: [UIImage] = []
                    for it in items {
                        if let d = try? await it.loadTransferable(type: Data.self),
                           let ui = ImageUtilities.downsample(data: d, maxPixelSize: 1280) {
                            imgs.append(ui)
                        }
                    }
                    reelImages = imgs
                    reelPickerItems = []
                }
            }
            .onChange(of: pdfPickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    var imgs: [UIImage] = []
                    for it in items {
                        if let d = try? await it.loadTransferable(type: Data.self),
                           let ui = ImageUtilities.downsample(data: d, maxPixelSize: 1400) {
                            imgs.append(ui)
                        }
                    }
                    pdfImages = imgs
                    pdfPickerItems = []
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { startTiltUpdates() }
        .onDisappear { motionMgr.stopDeviceMotionUpdates() }
    }

    private func startTiltUpdates() {
        guard motionMgr.isDeviceMotionAvailable else { return }
        motionMgr.deviceMotionUpdateInterval = 0.04
        motionMgr.startDeviceMotionUpdates(to: .main) { motion, _ in
            guard let g = motion?.gravity else { return }
            tiltX = max(-1, min(1, g.x * 1.8))
            tiltY = max(-1, min(1, (g.y + 0.55) * 1.8))
        }
    }

    // MARK: - #39 3D Parallax Hologram + Export 3D Video

    private var parallax3DSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("ẢNH NỔI 3D NGHIÊNG MÁY & XUẤT VIDEO 3D")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            if let bg = parallaxBG, let fg = parallaxFG {
                ZStack {
                    Image(uiImage: bg)
                        .resizable().scaledToFill()
                        .scaleEffect(1.12)
                        .offset(x: CGFloat(-tiltX * 16), y: CGFloat(tiltY * 10))
                    Image(uiImage: fg)
                        .resizable().scaledToFill()
                        .scaleEffect(1.16)
                        .offset(x: CGFloat(tiltX * 22), y: CGFloat(-tiltY * 14))
                        .shadow(color: .black.opacity(0.45), radius: 14)
                }
                .frame(height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(CamIDTheme.champagneGold.opacity(0.45), lineWidth: 1))
                .animation(.linear(duration: 0.06), value: tiltX)

                Text("Nghiêng iPhone qua trái/phải để xem chủ thể nổi tách 3D khỏi phông nền!")
                    .font(.caption2).foregroundStyle(CamIDTheme.textSecondary)

                ChampagnePrimaryButton(title: isBusy ? "Đang xuất Video 3D 24fps..." : "Xuất Video 3D Chuyển Động (Reels/TikTok)", icon: "cube.transparent.fill", isDisabled: isBusy) {
                    isBusy = true
                    statusMessage = "Đang dựng 60 khung hình 3D Parallax..."
                    Task {
                        let res = await Parallax3DService.exportParallaxVideoToPhotos(background: bg, foreground: fg)
                        await MainActor.run {
                            isBusy = false
                            if case .success = res { statusMessage = "Đã lưu Video 3D Hologram vào Thư viện Ảnh!" }
                            else { statusMessage = "Lỗi xuất Video 3D." }
                        }
                    }
                }
            } else if let src = currentPhoto {
                Image(uiImage: src).resizable().scaledToFit().frame(maxHeight: 240).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14))
                ChampagnePrimaryButton(title: isBusy ? "AI đang tách lớp 3D..." : "Tạo Hiệu Ứng Ảnh Nổi 3D Ngay", icon: "cube.fill", isDisabled: isBusy) {
                    isBusy = true
                    Task {
                        let layers = await Task.detached(priority: .userInitiated) { Parallax3DService.prepareLayers(from: src) }.value
                        await MainActor.run {
                            isBusy = false
                            if let layers {
                                parallaxBG = layers.background; parallaxFG = layers.foreground
                                statusMessage = "Đã tách lớp 3D thành công · Nghiêng máy để xem!"
                            } else {
                                statusMessage = "Không tách được chủ thể rõ nét trên ảnh này."
                            }
                        }
                    }
                }
            } else {
                needPhotoHint
            }
        }
        .padding(14).camIDCard()
    }

    // MARK: - #19 AI Relight 3D Studio

    private var aiRelightSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ĐÁNH ĐÈN STUDIO ẢO 3D (AI RELIGHT)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            if let img = relightResult ?? currentPhoto {
                Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 260).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AIRelightStyle.allCases) { st in
                            Button { relightStyle = st } label: {
                                Text(st.rawValue).font(.caption.bold())
                                    .foregroundStyle(relightStyle == st ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                    .padding(.horizontal, 11).padding(.vertical, 6)
                                    .background(relightStyle == st ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                            }
                        }
                    }
                }

                HStack {
                    Text("Cường độ đèn").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                    Slider(value: $relightIntensity, in: 0.15...1.0).tint(CamIDTheme.champagneGold)
                }
                HStack {
                    Text("Góc chiếu trái/phải").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                    Slider(value: $relightLightX, in: 0.05...0.95).tint(CamIDTheme.champagneGold)
                }

                ChampagnePrimaryButton(title: isBusy ? "Đang chiếu đèn AI..." : "Áp Đèn Studio 3D", icon: "sun.max.fill", isDisabled: isBusy) {
                    guard let src = currentPhoto else { return }
                    isBusy = true
                    let st = relightStyle, amt = relightIntensity, lx = relightLightX
                    Task {
                        let out = await Task.detached(priority: .userInitiated) {
                            AIRelightService.apply(to: src, style: st, intensity: amt, lightX: lx)
                        }.value
                        await MainActor.run {
                            isBusy = false
                            relightResult = out
                            statusMessage = "Đã chiếu nguồn sáng \(st.rawValue) lên chủ thể!"
                        }
                    }
                }

                if let out = relightResult {
                    ChampagnePrimaryButton(title: "Lưu Ảnh Vào Thư Viện", icon: "square.and.arrow.down") { saveUIImage(out, asPNG: false) }
                }
            } else { needPhotoHint }
        }
        .padding(14).camIDCard()
    }

    // MARK: - #22 Story 9:16 Portfolio Recipe Card

    private var storyCardSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("THẺ KHOE ẢNH PORTFOLIO 9:16 (STORY RECIPE CARD)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            if let edited = currentPhoto, let orig = vm.previewSourceImage {
                if let card = storyCardPreview {
                    Image(uiImage: card).resizable().scaledToFit().frame(maxHeight: 340).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14))
                    ChampagnePrimaryButton(title: "Lưu Thẻ Story 9:16 Vào Thư Viện", icon: "square.and.arrow.down") { saveUIImage(card, asPNG: false) }
                }
                ChampagnePrimaryButton(title: storyCardPreview == nil ? "Tạo Thẻ Portfolio 9:16 Ngay" : "Tạo Lại Thẻ", icon: "rectangle.portrait.on.rectangle.portrait.fill") {
                    storyCardPreview = StoryRecipeCardRenderer.render(
                        original: orig,
                        edited: edited,
                        presetName: vm.activePreset?.name ?? "CamID Custom",
                        rawEXIFData: vm.rawOriginalData,
                        recipe: vm.recipe
                    )
                    statusMessage = "Đã tạo Thẻ Story 9:16 kèm 5 chấm màu, EXIF thật & Mã QR!"
                }
            } else { needPhotoHint }
        }
        .padding(14).camIDCard()
    }

    // MARK: - #23 Slideshow Reel 9:16 Maker

    private var slideshowReelSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("TẠO VIDEO TRÌNH CHIẾU ĐIỆN ẢNH 9:16 (REELS / TIKTOK)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            PhotosPicker(selection: $reelPickerItems, maxSelectionCount: 15, matching: .images) {
                Label(reelImages.isEmpty ? "Chọn 2–15 ảnh để dựng Video Reel" : "Đã chọn \(reelImages.count) ảnh · Đổi ảnh", systemImage: "photo.stack.fill")
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.deepBlack)
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
            }

            Button { showAudioImporter = true } label: {
                Label(reelAudioURL == nil ? "Thêm nhạc nền từ tệp iPhone (Tùy chọn)" : "Nhạc: \(reelAudioURL!.lastPathComponent)", systemImage: "music.note")
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(CamIDTheme.surfaceGray, in: RoundedRectangle(cornerRadius: 12))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { reelPreset = nil } label: {
                        Text("Màu gốc").font(.caption.bold())
                            .foregroundStyle(reelPreset == nil ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(reelPreset == nil ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                    }
                    ForEach(PresetLibrary.builtInPresets.prefix(16)) { p in
                        let sel = reelPreset?.id == p.id
                        Button { reelPreset = p } label: {
                            Text(p.name).font(.caption.bold())
                                .foregroundStyle(sel ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(sel ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                        }
                    }
                }
            }

            ChampagnePrimaryButton(title: isBusy ? "Đang dựng Video Reel 9:16..." : "Xuất Video Trình Chiếu 9:16", icon: "play.rectangle.fill", isDisabled: reelImages.count < 2 || isBusy) {
                isBusy = true
                statusMessage = "Đang render hiệu ứng Ken Burns & chuyển cảnh mượt..."
                let imgs = reelImages, p = reelPreset, aud = reelAudioURL
                Task {
                    let res = await SlideshowReelService.exportReelToPhotos(images: imgs, preset: p, audioURL: aud)
                    await MainActor.run {
                        isBusy = false
                        switch res {
                        case .success: statusMessage = "Đã xuất Video Reel 9:16 vào Thư viện Ảnh!"
                        case .failure(let err): statusMessage = "Lỗi dựng Reel: \(err.localizedDescription)"
                        }
                    }
                }
            }
        }
        .padding(14).camIDCard()
    }

    // MARK: - #24 PDF Photobook Maker

    private var pdfPhotobookSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("XUẤT SÁCH ẢNH NGHỆ THUẬT PDF (PHOTOBOOK)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            PhotosPicker(selection: $pdfPickerItems, maxSelectionCount: 20, matching: .images) {
                Label(pdfImages.isEmpty ? "Chọn 4–20 ảnh làm Sách Ảnh PDF" : "Đã chọn \(pdfImages.count) ảnh · Chọn lại", systemImage: "book.pages.fill")
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.deepBlack)
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
            }

            TextField("Tên sách ảnh (VD: Đà Lạt 2026)", text: $pdfTitle)
                .font(.subheadline).padding(10).background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(CamIDTheme.pureWhite)
            TextField("Lời tựa phụ (Tùy chọn)", text: $pdfSubtitle)
                .font(.caption).padding(10).background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(CamIDTheme.pureWhite)

            ChampagnePrimaryButton(title: "Dàn Trang & Tạo Tệp PDF", icon: "doc.richtext.fill", isDisabled: pdfImages.isEmpty) {
                if let url = PDFPhotobookRenderer.createPDF(images: pdfImages, title: pdfTitle, subtitle: pdfSubtitle) {
                    generatedPDFURL = url
                    statusMessage = "Đã tạo xong Sách Ảnh PDF (\(pdfImages.count) ảnh) · Bấm Chia sẻ/Lưu bên dưới!"
                }
            }

            if let url = generatedPDFURL {
                ShareLink(item: url, preview: SharePreview("\(pdfTitle).pdf")) {
                    Label("Lưu / Chia sẻ Sách Ảnh PDF", systemImage: "square.and.arrow.up")
                        .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(CamIDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(CamIDTheme.champagneGold, lineWidth: 1))
                }
            }
        }
        .padding(14).camIDCard()
    }

    // MARK: - #32 White-Outline Sticker Maker

    private var stickerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("TẠO STICKER VIỀN TRẮNG (PNG TRONG SUỐT)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            if let img = stickerResult ?? currentPhoto {
                Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 240).frame(maxWidth: .infinity)
                    .background(Color.white.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 14))

                HStack {
                    Text("Độ dày viền trắng").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                    Slider(value: $stickerOutline, in: 6...28).tint(CamIDTheme.champagneGold)
                }

                ChampagnePrimaryButton(title: isBusy ? "Đang cắt Sticker..." : "Cắt Sticker Viền Trắng Ngay", icon: "star.square.on.square.fill", isDisabled: isBusy) {
                    guard let src = currentPhoto else { return }
                    isBusy = true
                    let rad = stickerOutline
                    Task {
                        let st = await Task.detached(priority: .userInitiated) {
                            StickerMakerService.createDieCutSticker(from: src, outlineRadius: rad)
                        }.value
                        await MainActor.run {
                            isBusy = false
                            stickerResult = st
                            statusMessage = st != nil ? "Đã tạo Sticker PNG trong suốt!" : "Không tách được chủ thể."
                        }
                    }
                }

                if let st = stickerResult {
                    ChampagnePrimaryButton(title: "Lưu Sticker PNG Vào Ảnh", icon: "square.and.arrow.down") { saveUIImage(st, asPNG: true) }
                }
            } else { needPhotoHint }
        }
        .padding(14).camIDCard()
    }

    // MARK: - #30 Vietnamese Vision OCR Scanner

    private var ocrSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ĐỌC & SAO CHÉP CHỮ TIẾNG VIỆT TỪ ẢNH (VISION OCR)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            if let src = currentPhoto {
                ChampagnePrimaryButton(title: isBusy ? "Đang quét chữ tiếng Việt..." : "Quét Chữ Trong Ảnh Ngay", icon: "doc.text.viewfinder", isDisabled: isBusy) {
                    isBusy = true
                    Task {
                        let text = await Task.detached(priority: .userInitiated) { VietnameseOCRService.recognizeText(in: src) }.value
                        await MainActor.run {
                            isBusy = false
                            recognizedOCRText = text
                            statusMessage = text.isEmpty ? "Không tìm thấy văn bản rõ nét trong ảnh." : "Đã nhận diện văn bản tiếng Việt thành công!"
                        }
                    }
                }

                if !recognizedOCRText.isEmpty {
                    TextEditor(text: $recognizedOCRText)
                        .font(.subheadline)
                        .foregroundStyle(CamIDTheme.pureWhite)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 160)
                        .padding(10)
                        .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 12))

                    ChampagnePrimaryButton(title: "Sao Chép Toàn Bộ Văn Bản", icon: "doc.on.doc.fill") {
                        UIPasteboard.general.string = recognizedOCRText
                        statusMessage = "Đã sao chép văn bản vào khay nhớ tạm!"
                    }
                }
            } else { needPhotoHint }
        }
        .padding(14).camIDCard()
    }

    private var needPhotoHint: some View {
        Text("Hãy chọn 1 ảnh trong màn hình Chỉnh ảnh trước để dùng công cụ này.")
            .font(.caption).foregroundStyle(CamIDTheme.textMuted)
            .frame(maxWidth: .infinity).padding(20)
    }

    private func saveUIImage(_ img: UIImage, asPNG: Bool) {
        Task {
            guard let data = asPNG ? img.pngData() : img.jpegData(compressionQuality: 0.95) else { return }
            if case .success = await photoLibrary.saveNewPhotoData(data) {
                statusMessage = asPNG ? "Đã lưu PNG trong suốt vào Thư viện!" : "Đã lưu ảnh vào Thư viện!"
            }
        }
    }
}
