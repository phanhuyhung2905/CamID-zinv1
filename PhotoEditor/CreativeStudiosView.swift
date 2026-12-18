import SwiftUI
import PhotosUI
import CoreImage
import CoreImage.CIFilterBuiltins
import UniformTypeIdentifiers

// MARK: - Video Picker Transferable

struct PickedVideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("camid_vid_\(UUID().uuidString.prefix(6)).\(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)")
            if FileManager.default.fileExists(atPath: copy.path) {
                try? FileManager.default.removeItem(at: copy)
            }
            try FileManager.default.copyItem(at: received.file, to: copy)
            return Self(url: copy)
        }
    }
}

// MARK: - Master Creative Studios Sheet (Video Grade, Double Exposure, Contact Sheet, Palette Card, Color Transfer, 2x2 Compare)

struct CreativeStudiosSheet: View {
    @ObservedObject var vm: PhotoEditorViewModel
    @ObservedObject var photoLibrary: PhotoLibraryService
    @ObservedObject var preferences: PreferencesStore

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTool: CreativeStudioTab = .videoGrade
    @State private var statusBanner: String? = nil

    // Video Grading State
    @StateObject private var videoGrader = VideoGradingService()
    @State private var videoPickerItem: PhotosPickerItem? = nil
    @State private var pickedVideoURL: URL? = nil
    @State private var videoBaseFrame: UIImage? = nil
    @State private var videoPreviewGraded: UIImage? = nil
    @State private var videoPreset: ColorPreset = PresetLibrary.builtInPresets[0]
    @State private var videoIntensity: Double = 0.85

    // Double Exposure State
    @State private var deOverlayItem: PhotosPickerItem? = nil
    @State private var deOverlayImage: UIImage? = nil
    @State private var deBlendMode: DoubleExpBlend = .screen
    @State private var deOpacity: Double = 0.55

    // Contact Sheet State
    @State private var contactPickerItems: [PhotosPickerItem] = []
    @State private var contactImages: [UIImage] = []
    @State private var contactTitle: String = "CAMID 400 · CUỘN PHIM SỐ 01"

    // Color Palette Card State
    @State private var extractedSwatches: [PaletteColorSwatch] = []
    @State private var paletteDarkTheme: Bool = false

    // Color Transfer / Match from Reference Photo State
    @State private var refPhotoItem: PhotosPickerItem? = nil
    @State private var refPhotoImage: UIImage? = nil
    @State private var colorTransferStrength: Double = 0.75
    @State private var colorTransferPreview: UIImage? = nil

    // 2x2 Parallel Preset Compare State
    @State private var comparePresets: [ColorPreset] = Array(PresetLibrary.builtInPresets.prefix(4))
    @State private var compareRendered: [String: UIImage] = [:]

    enum CreativeStudioTab: String, CaseIterable {
        case videoGrade = "Màu Video"
        case doubleExposure = "Phơi kép"
        case contactSheet = "Contact Sheet"
        case paletteCard = "Bảng màu"
        case colorMatch = "Học màu"
        case quadCompare = "So sánh 2×2"
    }

    enum DoubleExpBlend: String, CaseIterable, Identifiable {
        case screen = "Screen (Sáng mơ)"
        case lighten = "Lighten (Giữ sáng)"
        case overlay = "Overlay (Tương phản)"
        case multiply = "Multiply (Chồng trầm)"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                VStack(spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(CreativeStudioTab.allCases, id: \.self) { tab in
                                Button {
                                    selectedTool = tab
                                    onTabActivated(tab)
                                } label: {
                                    Text(tab.rawValue)
                                        .font(.caption.bold())
                                        .foregroundStyle(selectedTool == tab ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(selectedTool == tab ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    if let msg = statusBanner ?? videoGrader.statusMessage {
                        Text(msg)
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .padding(.horizontal, 14)
                            .multilineTextAlignment(.center)
                    }

                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 16) {
                            switch selectedTool {
                            case .videoGrade: videoGradingSection
                            case .doubleExposure: doubleExposureSection
                            case .contactSheet: contactSheetSection
                            case .paletteCard: paletteCardSection
                            case .colorMatch: colorMatchSection
                            case .quadCompare: quadCompareSection
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle("Phòng Sáng Tạo CamID")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
            .onChange(of: videoPickerItem) { _, item in
                guard let item else { return }
                Task {
                    if let vid = try? await item.loadTransferable(type: PickedVideoFile.self) {
                        pickedVideoURL = vid.url
                        videoBaseFrame = await videoGrader.extractPreviewFrame(from: vid.url)
                        renderVideoPreview()
                    }
                    videoPickerItem = nil
                }
            }
            .onChange(of: deOverlayItem) { _, item in
                guard let item else { return }
                Task {
                    if let d = try? await item.loadTransferable(type: Data.self),
                       let ui = ImageUtilities.downsample(data: d, maxPixelSize: 1200) {
                        deOverlayImage = ui
                    }
                    deOverlayItem = nil
                }
            }
            .onChange(of: contactPickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    var imgs: [UIImage] = []
                    for it in items {
                        if let d = try? await it.loadTransferable(type: Data.self),
                           let ui = ImageUtilities.downsample(data: d, maxPixelSize: 900) {
                            imgs.append(ui)
                        }
                    }
                    contactImages = imgs
                    contactPickerItems = []
                }
            }
            .onChange(of: refPhotoItem) { _, item in
                guard let item else { return }
                Task {
                    if let d = try? await item.loadTransferable(type: Data.self),
                       let ui = ImageUtilities.downsample(data: d, maxPixelSize: 900) {
                        refPhotoImage = ui
                        recomputeColorTransfer()
                    }
                    refPhotoItem = nil
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { onTabActivated(selectedTool) }
    }

    private func onTabActivated(_ tab: CreativeStudioTab) {
        if tab == .paletteCard, let src = vm.renderedPreviewImage ?? vm.previewSourceImage {
            extractedSwatches = ImageProcessingEngine.shared.extractDominantColors(from: src, count: 5)
        } else if tab == .quadCompare {
            renderQuadCompare()
        }
    }

    // MARK: - 1. Cinema Video Color Grading (63 Presets + GPU Export)

    private var videoGradingSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("CHỈNH MÀU VIDEO ĐIỆN ẢNH BẰNG 63 BỘ MÀU CAMID")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            PhotosPicker(selection: $videoPickerItem, matching: .videos) {
                HStack(spacing: 8) {
                    Image(systemName: "film.stack")
                    Text(pickedVideoURL == nil ? "Chọn Video từ Thư viện iPhone" : "Đổi Video khác")
                        .font(.caption.bold())
                }
                .foregroundStyle(CamIDTheme.deepBlack)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
            }

            if let preview = videoPreviewGraded ?? videoBaseFrame {
                Image(uiImage: preview)
                    .resizable().scaledToFit()
                    .frame(maxHeight: 220).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PresetLibrary.builtInPresets.prefix(24)) { preset in
                            let selected = (videoPreset.id == preset.id)
                            Button {
                                videoPreset = preset
                                renderVideoPreview()
                            } label: {
                                Text(preset.name)
                                    .font(.caption2.bold())
                                    .foregroundStyle(selected ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                    .padding(.horizontal, 11).padding(.vertical, 7)
                                    .background(selected ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                            }
                        }
                    }
                }

                ParameterSliderRow(title: "Cường độ màu Video", value: $videoIntensity, range: 0.0...1.0, defaultValue: 0.85, unitSuffix: "%") {
                    renderVideoPreview()
                }
                .onChange(of: videoIntensity) { _, _ in renderVideoPreview() }

                if videoGrader.isExporting {
                    ProgressView(value: videoGrader.exportProgress)
                        .tint(CamIDTheme.champagneGold)
                }

                ChampagnePrimaryButton(
                    title: videoGrader.isExporting ? "Đang xuất Video GPU..." : "Xuất Video chất lượng cao vào Thư viện",
                    icon: "square.and.arrow.down.fill",
                    isDisabled: videoGrader.isExporting || pickedVideoURL == nil
                ) {
                    guard let url = pickedVideoURL else { return }
                    Task {
                        let formula = videoPreset.formula.scaled(by: videoIntensity)
                        _ = await videoGrader.exportGradedVideo(
                            sourceURL: url,
                            formula: formula,
                            customLUT: vm.loadedCustomLUT,
                            customLUTIntensity: vm.recipe.importedLUTIntensity
                        )
                    }
                }
            }
        }
        .padding(14).camIDCard()
    }

    private func renderVideoPreview() {
        guard let base = videoBaseFrame else { return }
        let formula = videoPreset.formula.scaled(by: videoIntensity)
        let lut = vm.loadedCustomLUT
        let lutInt = vm.recipe.importedLUTIntensity
        Task.detached(priority: .userInitiated) {
            let out = ImageProcessingEngine.shared.render(
                sourceImage: base, formula: formula, transform: .identity,
                customLUT: lut, customLUTIntensity: lutInt, applyTransform: false
            )
            await MainActor.run { videoPreviewGraded = out }
        }
    }

    // MARK: - 2. Double Exposure (Phơi sáng kép)

    private var doubleExposureSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("PHƠI SÁNG KÉP (DOUBLE EXPOSURE)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            PhotosPicker(selection: $deOverlayItem, matching: .images) {
                HStack(spacing: 8) {
                    Image(systemName: "square.on.square")
                    Text(deOverlayImage == nil ? "Chọn ảnh thứ 2 để chồng phơi sáng kép" : "Đổi ảnh chồng thứ 2")
                        .font(.caption.bold())
                }
                .foregroundStyle(CamIDTheme.deepBlack)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
            }

            if let base = vm.renderedPreviewImage ?? vm.previewSourceImage, let over = deOverlayImage,
               let blended = renderDoubleExposure(base: base, overlay: over, mode: deBlendMode, opacity: deOpacity) {
                Image(uiImage: blended)
                    .resizable().scaledToFit()
                    .frame(maxHeight: 240).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                Picker("Chế độ hòa trộn", selection: $deBlendMode) {
                    ForEach(DoubleExpBlend.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.menu).tint(CamIDTheme.champagneGold)

                ParameterSliderRow(title: "Tỷ lệ hòa trộn ảnh 2", value: $deOpacity, range: 0.1...1.0, defaultValue: 0.55, unitSuffix: "%")

                ChampagnePrimaryButton(title: "Lưu ảnh Phơi sáng kép vào Thư viện", icon: "square.and.arrow.down") {
                    Task {
                        if let d = ImageUtilities.encode(blended, format: preferences.exportFormat, quality: preferences.exportQuality, stripPrivacyMetadata: preferences.stripPrivacyMetadataOnExport) {
                            let res = await photoLibrary.saveNewPhotoData(d)
                            if case .success = res { statusBanner = "Đã lưu ảnh Phơi sáng kép vào Thư viện!" }
                        }
                    }
                }
            } else {
                Text(vm.hasImage ? "Chọn thêm 1 ảnh thứ 2 (hoa lá, mây trời, ánh đèn đêm...) để chồng nghệ thuật lên ảnh đang chỉnh." : "Hãy chọn 1 ảnh nền trong tab Chỉnh ảnh trước.")
                    .font(.caption).foregroundStyle(CamIDTheme.textSecondary)
            }
        }
        .padding(14).camIDCard()
    }

    private func renderDoubleExposure(base: UIImage, overlay: UIImage, mode: DoubleExpBlend, opacity: Double) -> UIImage? {
        let size = base.size
        let fmt = UIGraphicsImageRendererFormat.default(); fmt.scale = 1.0; fmt.opaque = true
        let cgBlend: CGBlendMode = {
            switch mode {
            case .screen: return .screen
            case .lighten: return .lighten
            case .overlay: return .overlay
            case .multiply: return .multiply
            }
        }()
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            base.draw(in: CGRect(origin: .zero, size: size))
            let scale = max(size.width / max(1, overlay.size.width), size.height / max(1, overlay.size.height))
            let dw = overlay.size.width * scale, dh = overlay.size.height * scale
            let drawRect = CGRect(x: (size.width - dw) / 2, y: (size.height - dh) / 2, width: dw, height: dh)
            overlay.draw(in: drawRect, blendMode: cgBlend, alpha: CGFloat(opacity))
        }
    }

    // MARK: - 3. 35mm Film Contact Sheet (6–12 Photos)

    private var contactSheetSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("TỜ IN THỬ PHIM 35MM (CONTACT SHEET)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            PhotosPicker(selection: $contactPickerItems, maxSelectionCount: 12, matching: .images) {
                HStack(spacing: 8) {
                    Image(systemName: "film")
                    Text(contactImages.isEmpty ? "Chọn 4 – 12 ảnh để tạo tờ phim Contact Sheet" : "Đổi ảnh (đã chọn \(contactImages.count) khung)")
                        .font(.caption.bold())
                }
                .foregroundStyle(CamIDTheme.deepBlack)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
            }

            TextField("Tiêu đề cuộn phim", text: $contactTitle)
                .font(.caption).padding(10)
                .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(CamIDTheme.pureWhite)

            if let sheetImg = renderContactSheet(width: 1080) {
                Image(uiImage: sheetImg)
                    .resizable().scaledToFit()
                    .frame(maxHeight: 300).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                ChampagnePrimaryButton(title: "Xuất tờ Contact Sheet độ nét cao (2160px)", icon: "square.and.arrow.down") {
                    Task {
                        if let hi = renderContactSheet(width: 2160),
                           let d = ImageUtilities.encode(hi, format: preferences.exportFormat, quality: preferences.exportQuality, stripPrivacyMetadata: preferences.stripPrivacyMetadataOnExport) {
                            let res = await photoLibrary.saveNewPhotoData(d)
                            if case .success = res { statusBanner = "Đã lưu tờ phim Contact Sheet vào Thư viện!" }
                        }
                    }
                }
            }
        }
        .padding(14).camIDCard()
    }

    private func renderContactSheet(width: CGFloat) -> UIImage? {
        guard contactImages.count >= 2 else { return nil }
        let cols = contactImages.count <= 4 ? 2 : 3
        let rows = Int(ceil(Double(contactImages.count) / Double(cols)))
        let margin = width * 0.055
        let gap = width * 0.025
        let headerH = width * 0.085
        let cellW = (width - margin * 2 - gap * CGFloat(cols - 1)) / CGFloat(cols)
        let cellH = cellW * 0.72
        let rowLabelH = width * 0.036
        let totalH = headerH + margin + CGFloat(rows) * (cellH + rowLabelH + gap) + margin

        let fmt = UIGraphicsImageRendererFormat.default(); fmt.scale = 1.0; fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: totalH), format: fmt).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.05, green: 0.052, blue: 0.06, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: width, height: totalH))

            // Film header
            let headFont = UIFont.monospacedSystemFont(ofSize: width * 0.024, weight: .bold)
            let headAttrs: [NSAttributedString.Key: Any] = [
                .font: headFont,
                .foregroundColor: UIColor(red: 0.94, green: 0.68, blue: 0.28, alpha: 1.0),
                .kern: 2.0
            ]
            contactTitle.uppercased().draw(at: CGPoint(x: margin, y: margin * 0.65), withAttributes: headAttrs)

            let numFont = UIFont.monospacedDigitSystemFont(ofSize: width * 0.017, weight: .bold)
            let numAttrs: [NSAttributedString.Key: Any] = [
                .font: numFont,
                .foregroundColor: UIColor(red: 0.88, green: 0.64, blue: 0.26, alpha: 0.9)
            ]

            for (idx, img) in contactImages.enumerated() {
                let c = idx % cols
                let r = idx / cols
                let x = margin + CGFloat(c) * (cellW + gap)
                let y = headerH + CGFloat(r) * (cellH + rowLabelH + gap)
                let rect = CGRect(x: x, y: y, width: cellW, height: cellH)

                cg.saveGState()
                UIBezierPath(rect: rect).addClip()
                let s = max(rect.width / max(1, img.size.width), rect.height / max(1, img.size.height))
                let dw = img.size.width * s, dh = img.size.height * s
                img.draw(in: CGRect(x: rect.midX - dw / 2, y: rect.midY - dh / 2, width: dw, height: dh))
                cg.restoreGState()

                UIColor.white.withAlphaComponent(0.18).setStroke()
                cg.setLineWidth(max(1, width * 0.0015))
                cg.stroke(rect)

                let frameTag = String(format: "▶ %02dA   CAMID 400", idx + 1)
                frameTag.draw(at: CGPoint(x: x, y: y + cellH + width * 0.008), withAttributes: numAttrs)
            }
        }
    }

    // MARK: - 4. Color Palette Poster Card (5 Dominant Colors + Hex)

    private var paletteCardSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("THẺ BẢNG MÀU CHỦ ĐẠO (5 MÀU + MÃ HEX)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            Toggle("Nền thẻ tối (Đen than)", isOn: $paletteDarkTheme)
                .font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite).tint(CamIDTheme.champagneGold)

            if let src = vm.renderedPreviewImage ?? vm.previewSourceImage,
               let cardUI = renderPalettePoster(photo: src, swatches: extractedSwatches, dark: paletteDarkTheme) {
                Image(uiImage: cardUI)
                    .resizable().scaledToFit()
                    .frame(maxHeight: 310).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                ChampagnePrimaryButton(title: "Lưu Thẻ Bảng Màu vào Thư viện", icon: "paintpalette.fill") {
                    Task {
                        if let hi = renderPalettePoster(photo: src, swatches: extractedSwatches, dark: paletteDarkTheme, minWidth: 1600),
                           let d = ImageUtilities.encode(hi, format: preferences.exportFormat, quality: preferences.exportQuality, stripPrivacyMetadata: preferences.stripPrivacyMetadataOnExport) {
                            let res = await photoLibrary.saveNewPhotoData(d)
                            if case .success = res { statusBanner = "Đã lưu Thẻ Bảng Màu 5 ô Hex vào Thư viện!" }
                        }
                    }
                }
            } else {
                Text("Hãy chọn 1 ảnh trong tab Chỉnh ảnh để tự động trích xuất 5 màu chủ đạo.")
                    .font(.caption).foregroundStyle(CamIDTheme.textSecondary)
            }
        }
        .padding(14).camIDCard()
    }

    private func renderPalettePoster(photo: UIImage, swatches: [PaletteColorSwatch], dark: Bool, minWidth: CGFloat = 960) -> UIImage? {
        guard !swatches.isEmpty else { return nil }
        let w = max(minWidth, photo.size.width)
        let pad = w * 0.05
        let photoW = w - pad * 2
        let photoH = photoW * (photo.size.height / max(1, photo.size.width))
        let swatchRowH = w * 0.16
        let totalH = pad + photoH + pad * 0.7 + swatchRowH + pad

        let fmt = UIGraphicsImageRendererFormat.default(); fmt.scale = 1.0; fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: totalH), format: fmt).image { ctx in
            let cg = ctx.cgContext
            (dark ? UIColor(red: 0.06, green: 0.065, blue: 0.08, alpha: 1) : UIColor(red: 0.97, green: 0.97, blue: 0.96, alpha: 1)).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: w, height: totalH))

            photo.draw(in: CGRect(x: pad, y: pad, width: photoW, height: photoH))

            let swGap = w * 0.02
            let swW = (photoW - swGap * CGFloat(swatches.count - 1)) / CGFloat(swatches.count)
            let swY = pad + photoH + pad * 0.7
            let blockH = swatchRowH * 0.66
            let hexFont = UIFont.monospacedSystemFont(ofSize: w * 0.020, weight: .bold)
            let txtColor = dark ? UIColor.white : UIColor(red: 0.12, green: 0.12, blue: 0.15, alpha: 1)

            for (i, sw) in swatches.enumerated() {
                let x = pad + CGFloat(i) * (swW + swGap)
                let rect = CGRect(x: x, y: swY, width: swW, height: blockH)
                sw.uiColor.setFill()
                UIBezierPath(roundedRect: rect, cornerRadius: w * 0.015).fill()

                let attrs: [NSAttributedString.Key: Any] = [.font: hexFont, .foregroundColor: txtColor]
                let ts = sw.hexString.size(withAttributes: attrs)
                sw.hexString.draw(at: CGPoint(x: rect.midX - ts.width / 2, y: swY + blockH + w * 0.014), withAttributes: attrs)
            }
        }
    }

    // MARK: - 5. Color Match / Transfer from Reference Photo

    private var colorMatchSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("HỌC MÀU TỪ ẢNH MẪU BẤT KỲ (COLOR TRANSFER)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            PhotosPicker(selection: $refPhotoItem, matching: .images) {
                HStack(spacing: 8) {
                    Image(systemName: "eyedropper.halffull")
                    Text(refPhotoImage == nil ? "Chọn ảnh mẫu đẹp bạn muốn học tông màu" : "Đổi ảnh mẫu khác")
                        .font(.caption.bold())
                }
                .foregroundStyle(CamIDTheme.deepBlack)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
            }

            if let ref = refPhotoImage {
                HStack(spacing: 10) {
                    VStack(spacing: 4) {
                        Text("Ảnh mẫu").font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                        Image(uiImage: ref).resizable().scaledToFill()
                            .frame(height: 110).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    if let res = colorTransferPreview {
                        VStack(spacing: 4) {
                            Text("Ảnh của bạn sau học màu").font(.caption2).foregroundStyle(CamIDTheme.champagneGold)
                            Image(uiImage: res).resizable().scaledToFill()
                                .frame(height: 110).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }

                ParameterSliderRow(title: "Cường độ chuyển màu", value: $colorTransferStrength, range: 0.0...1.0, defaultValue: 0.75, unitSuffix: "%") {
                    recomputeColorTransfer()
                }
                .onChange(of: colorTransferStrength) { _, _ in recomputeColorTransfer() }

                if let res = colorTransferPreview {
                    ChampagnePrimaryButton(title: "Lưu ảnh đã học màu vào Thư viện", icon: "square.and.arrow.down") {
                        Task {
                            if let d = ImageUtilities.encode(res, format: preferences.exportFormat, quality: preferences.exportQuality, stripPrivacyMetadata: preferences.stripPrivacyMetadataOnExport) {
                                let saveRes = await photoLibrary.saveNewPhotoData(d)
                                if case .success = saveRes { statusBanner = "Đã lưu ảnh học màu từ ảnh mẫu vào Thư viện!" }
                            }
                        }
                    }
                }
            } else {
                Text("Chọn 1 bức ảnh có tông màu bạn yêu thích — CamID sẽ tự động phân tích ánh sáng và sắc độ của ảnh mẫu rồi áp sang ảnh hiện tại.")
                    .font(.caption).foregroundStyle(CamIDTheme.textSecondary)
            }
        }
        .padding(14).camIDCard()
    }

    private func recomputeColorTransfer() {
        guard let src = vm.renderedPreviewImage ?? vm.previewSourceImage, let ref = refPhotoImage else { return }
        let strength = colorTransferStrength
        Task.detached(priority: .userInitiated) {
            let transferred = ImageProcessingEngine.shared.transferColor(source: src, reference: ref, strength: strength)
            await MainActor.run { colorTransferPreview = transferred }
        }
    }

    // MARK: - 6. 2x2 Parallel 4-Preset Comparison Grid

    private var quadCompareSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("SO SÁNH SONG SONG 4 BỘ MÀU (2×2)")
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                Spacer()
                Button {
                    comparePresets = Array(PresetLibrary.builtInPresets.shuffled().prefix(4))
                    renderQuadCompare()
                } label: {
                    Label("Đổi 4 màu khác", systemImage: "shuffle")
                        .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                }
            }

            if vm.hasImage {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(comparePresets) { preset in
                        Button {
                            vm.selectPreset(preset)
                            dismiss()
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                if let img = compareRendered[preset.id] ?? vm.previewSourceImage {
                                    Image(uiImage: img)
                                        .resizable().scaledToFill()
                                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 165, maxHeight: 165)
                                        .clipped()
                                }
                                HStack {
                                    Text(preset.name)
                                        .font(.caption.bold()).foregroundStyle(.white)
                                    Spacer()
                                    Text("Chọn").font(.caption2.bold()).foregroundStyle(CamIDTheme.champagneGold)
                                }
                                .padding(8)
                                .background(Color.black.opacity(0.68))
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(CamIDTheme.champagneGold.opacity(0.45), lineWidth: 1))
                        }
                    }
                }
            } else {
                Text("Hãy chọn 1 ảnh trong tab Chỉnh ảnh để so sánh 4 bộ màu song song.")
                    .font(.caption).foregroundStyle(CamIDTheme.textSecondary)
            }
        }
        .padding(14).camIDCard()
    }

    private func renderQuadCompare() {
        guard let src = vm.previewSourceImage else { return }
        let thumb = ImageUtilities.downscale(src, maxDimension: 420)
        let list = comparePresets
        Task.detached(priority: .userInitiated) {
            var dict: [String: UIImage] = [:]
            for p in list {
                dict[p.id] = ImageProcessingEngine.shared.render(sourceImage: thumb, formula: p.formula, transform: .identity, applyTransform: false)
            }
            await MainActor.run { compareRendered = dict }
        }
    }
}
