import SwiftUI

// MARK: - Master Studio Sheet (#42 Depth Refocus & 3D Fog, #45 Voice Journal, #47 Packshot Shadow, #49 Poster Typography)

struct MasterStudioSheet: View {
    @ObservedObject var vm: PhotoEditorViewModel
    @ObservedObject var photoLibrary: PhotoLibraryService

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var voiceStore = PhotoVoiceJournalStore.shared

    @State private var activeTab: MasterTab = .depth3D
    @State private var statusBanner: String? = nil
    @State private var isBusy = false

    // #42 Depth Refocus & 3D Fog
    @State private var focusPlane: DepthFocusPlane = .foreground
    @State private var virtualFStop: Double = 2.0
    @State private var fog3DIntensity: Double = 0.0
    @State private var fogWarmth: Double = 0.25
    @State private var depthResult: UIImage? = nil

    // #47 Packshot Studio
    @State private var packBackdrop: PackshotBackdrop = .shopeeWhite
    @State private var packAspect: PackshotAspect = .square11
    @State private var packShadow: Double = 0.72
    @State private var packScale: Double = 1.0
    @State private var packResult: UIImage? = nil

    // #49 Multi-Layer Typography Poster
    @State private var textLayers: [PosterTextLayer] = [
        PosterTextLayer(text: "CAMID STUDIO", fontStyle: .boldSans, colorHex: "F5F5F5", normalizedX: 0.5, normalizedY: 0.22, fontScale: 1.0)
    ]
    @State private var selectedLayerID: UUID? = nil

    // #45 Voice Journal
    @State private var voiceNoteTitle: String = ""

    enum MasterTab: String, CaseIterable {
        case depth3D = "Nét & Sương 3D"
        case packshot = "Sản Phẩm Studio"
        case posterText = "Chữ Poster"
        case voiceJournal = "Nhật Ký Âm Thanh"
    }

    private let colorSwatches = ["F5F5F5", "D6B779", "EF4444", "38BDF8", "F59E0B", "101114"]

    private var basePhoto: UIImage? {
        vm.renderedPreviewImage ?? vm.previewSourceImage
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                VStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(MasterTab.allCases, id: \.self) { tab in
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
                            case .depth3D: depthRefocusSection
                            case .packshot: packshotSection
                            case .posterText: posterTypographySection
                            case .voiceJournal: voiceJournalSection
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 24)
                    }
                }
            }
            .navigationTitle("Phòng Master 3D · Studio · Âm Thanh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") {
                        voiceStore.stopPlayback()
                        dismiss()
                    }
                    .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { selectedLayerID = textLayers.first?.id }
        .onDisappear { voiceStore.stopPlayback() }
    }

    // MARK: - #42 Depth Refocus & 3D Atmospheric Fog

    private var depthRefocusSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ĐỔI ĐIỂM NÉT KHẨU ĐỘ & SƯƠNG MÙ 3D SAU KHI CHỤP")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            if let img = depthResult ?? basePhoto {
                Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 260).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14))

                Picker("Điểm lấy nét", selection: $focusPlane) {
                    ForEach(DepthFocusPlane.allCases) { p in Text(p.rawValue).tag(p) }
                }.pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Khẩu độ ảo (f-stop)").font(.caption.bold()).foregroundStyle(.white)
                        Spacer()
                        Text(String(format: "f/%.1f", virtualFStop)).font(.caption.monospaced().bold()).foregroundStyle(CamIDTheme.champagneGold)
                    }
                    Slider(value: $virtualFStop, in: 1.4...16.0, step: 0.2).tint(CamIDTheme.champagneGold)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Sương mù 3D chiều sâu (Đà Lạt Fog)").font(.caption.bold()).foregroundStyle(.white)
                        Spacer()
                        Text("\(Int(fog3DIntensity * 100))%").font(.caption.monospaced().bold()).foregroundStyle(CamIDTheme.champagneGold)
                    }
                    Slider(value: $fog3DIntensity, in: 0...1).tint(CamIDTheme.champagneGold)
                }

                if fog3DIntensity > 0.02 {
                    HStack {
                        Text("Tông sương (Lạnh ↔ Nắng ấm)").font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                        Slider(value: $fogWarmth, in: 0...1).tint(CamIDTheme.champagneGold)
                    }
                }

                ChampagnePrimaryButton(title: isBusy ? "Đang tính bản đồ chiều sâu 3D..." : "Áp Đổi Nét & Sương Mù 3D", icon: "camera.aperture", isDisabled: isBusy) {
                    guard let src = basePhoto else { return }
                    isBusy = true
                    let raw = vm.rawOriginalData, plane = focusPlane, fs = virtualFStop, fog = fog3DIntensity, fw = fogWarmth
                    Task {
                        let out = await Task.detached(priority: .userInitiated) {
                            DepthRefocusAndFogService.render(source: src, rawData: raw, focusPlane: plane, fStop: fs, fog3DIntensity: fog, fogWarmth: fw)
                        }.value
                        await MainActor.run {
                            isBusy = false
                            if let out {
                                depthResult = out.image
                                statusBanner = out.usedNativeDepth
                                    ? "Đã xử lý bằng bản đồ chiều sâu AVDepthData thật của iPhone!"
                                    : "Đã xử lý chiều sâu 3D bằng mặt nạ Vision AI!"
                            }
                        }
                    }
                }

                if let out = depthResult {
                    ChampagnePrimaryButton(title: "Lưu Ảnh Chiều Sâu 3D Vào Thư Viện", icon: "square.and.arrow.down") { saveImage(out) }
                }
            } else { noPhotoView }
        }
        .padding(14).camIDCard()
    }

    // MARK: - #47 E-Commerce Product Packshot Shadow Studio

    private var packshotSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("STUDIO CHỤP SẢN PHẨM BÁN HÀNG (PACKSHOT & BÓNG ĐỔ)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            if let img = packResult ?? basePhoto {
                Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 260).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(PackshotBackdrop.allCases) { bg in
                            Button { packBackdrop = bg } label: {
                                Text(bg.rawValue).font(.caption.bold())
                                    .foregroundStyle(packBackdrop == bg ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                    .padding(.horizontal, 11).padding(.vertical, 6)
                                    .background(packBackdrop == bg ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                            }
                        }
                    }
                }

                Picker("Tỷ lệ sản phẩm", selection: $packAspect) {
                    ForEach(PackshotAspect.allCases) { a in Text(a.rawValue).tag(a) }
                }.pickerStyle(.segmented)

                HStack {
                    Text("Độ đậm bóng tiếp xúc").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                    Slider(value: $packShadow, in: 0...1).tint(CamIDTheme.champagneGold)
                }
                HStack {
                    Text("Kích thước sản phẩm").font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                    Slider(value: $packScale, in: 0.65...1.25).tint(CamIDTheme.champagneGold)
                }

                ChampagnePrimaryButton(title: isBusy ? "Đang tách sản phẩm & dựng bóng..." : "Tạo Ảnh Sản Phẩm Studio Ngay", icon: "bag.fill", isDisabled: isBusy) {
                    guard let src = basePhoto else { return }
                    isBusy = true
                    let bg = packBackdrop, asp = packAspect, sh = packShadow, sc = packScale
                    Task {
                        let out = await Task.detached(priority: .userInitiated) {
                            PackshotShadowService.createPackshot(source: src, backdrop: bg, aspect: asp, shadowIntensity: sh, subjectScale: sc)
                        }.value
                        await MainActor.run {
                            isBusy = false
                            packResult = out
                            statusBanner = out != nil ? "Đã tạo ảnh sản phẩm Studio có bóng đổ thật!" : "Không tách được sản phẩm rõ nét."
                        }
                    }
                }

                if let out = packResult {
                    ChampagnePrimaryButton(title: "Lưu Ảnh Sản Phẩm Vào Thư Viện", icon: "square.and.arrow.down") { saveImage(out) }
                }
            } else { noPhotoView }
        }
        .padding(14).camIDCard()
    }

    // MARK: - #49 Multi-Layer Typography Poster Studio

    private var posterTypographySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("CHÈN NHIỀU LỚP CHỮ POSTER / BÌA YOUTUBE")
                    .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                Spacer()
                Button("+ Thêm dòng") {
                    let nl = PosterTextLayer(text: "DÒNG CHỮ MỚI", normalizedX: 0.5, normalizedY: 0.55)
                    textLayers.append(nl)
                    selectedLayerID = nl.id
                }
                .font(.caption.bold()).foregroundStyle(CamIDTheme.deepBlack)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(CamIDTheme.champagneGold, in: Capsule())
            }

            if let src = basePhoto {
                GeometryReader { geo in
                    let fit = aspectFit(src.size, in: geo.size)
                    let ox = (geo.size.width - fit.width) / 2
                    let oy = (geo.size.height - fit.height) / 2
                    ZStack {
                        Image(uiImage: src).resizable().scaledToFit()
                            .frame(width: fit.width, height: fit.height)
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)

                        ForEach($textLayers) { $layer in
                            let selected = selectedLayerID == layer.id
                            Text(layer.text.isEmpty ? "Nhập chữ..." : layer.text)
                                .font(.system(size: max(12, min(fit.width, fit.height) * 0.095 * layer.fontScale), weight: .black))
                                .foregroundStyle(Color(hex: layer.colorHex))
                                .shadow(color: .black.opacity(0.7), radius: 3)
                                .padding(4)
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? CamIDTheme.champagneGold : Color.clear, style: StrokeStyle(lineWidth: 1.4, dash: [4, 3])))
                                .rotationEffect(.degrees(layer.rotationDegrees))
                                .position(x: ox + layer.normalizedX * fit.width, y: oy + layer.normalizedY * fit.height)
                                .onTapGesture { selectedLayerID = layer.id }
                                .gesture(
                                    DragGesture()
                                        .onChanged { val in
                                            selectedLayerID = layer.id
                                            layer.normalizedX = max(0.05, min(0.95, (val.location.x - ox) / max(1, fit.width)))
                                            layer.normalizedY = max(0.05, min(0.95, (val.location.y - oy) / max(1, fit.height)))
                                        }
                                )
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                .frame(height: 290)
                .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 14))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                Text("Kéo trực tiếp từng dòng chữ trên ảnh để đặt vị trí!")
                    .font(.caption2).foregroundStyle(CamIDTheme.textSecondary)

                if let selID = selectedLayerID, let idx = textLayers.firstIndex(where: { $0.id == selID }) {
                    VStack(spacing: 10) {
                        HStack {
                            TextField("Nội dung chữ...", text: $textLayers[idx].text)
                                .font(.subheadline.bold()).padding(9)
                                .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(.white)
                            if textLayers.count > 1 {
                                Button(role: .destructive) {
                                    textLayers.remove(at: idx)
                                    selectedLayerID = textLayers.first?.id
                                } label: {
                                    Image(systemName: "trash").foregroundStyle(CamIDTheme.dangerRed).padding(8)
                                }
                            }
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(PosterFontStyle.allCases) { f in
                                    Button(f.rawValue) { textLayers[idx].fontStyle = f }
                                        .font(.caption2.bold())
                                        .foregroundStyle(textLayers[idx].fontStyle == f ? CamIDTheme.deepBlack : .white)
                                        .padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(textLayers[idx].fontStyle == f ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            ForEach(colorSwatches, id: \.self) { hex in
                                Circle().fill(Color(hex: hex)).frame(width: 24, height: 24)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: textLayers[idx].colorHex == hex ? 2.2 : 0.6))
                                    .onTapGesture { textLayers[idx].colorHex = hex }
                            }
                            Spacer()
                            Toggle("Viền", isOn: $textLayers[idx].hasOutline)
                                .labelsHidden().tint(CamIDTheme.champagneGold)
                        }

                        HStack {
                            Text("Cỡ chữ").font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                            Slider(value: $textLayers[idx].fontScale, in: 0.45...2.2).tint(CamIDTheme.champagneGold)
                        }
                        HStack {
                            Text("Xoay góc").font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                            Slider(value: $textLayers[idx].rotationDegrees, in: -45...45).tint(CamIDTheme.champagneGold)
                        }
                    }
                }

                ChampagnePrimaryButton(title: "Xuất Ảnh Poster Độ Phân Giải Cao", icon: "square.and.arrow.down") {
                    let rendered = TypographyPosterRenderer.render(base: src, layers: textLayers)
                    saveImage(rendered)
                }
            } else { noPhotoView }
        }
        .padding(14).camIDCard()
    }

    // MARK: - #45 Photo Voice Journal (Record & Replay Memories)

    private var voiceJournalSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("NHẬT KÝ ẢNH KÈM GHI ÂM KỶ NIỆM (PHOTO VOICE JOURNAL)")
                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

            if let src = basePhoto {
                VStack(spacing: 10) {
                    TextField("Tên kỷ niệm (VD: Hoàng hôn biển Phú Quốc...)", text: $voiceNoteTitle)
                        .font(.subheadline).padding(10)
                        .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10))
                        .foregroundStyle(.white)

                    Button {
                        if voiceStore.isRecording {
                            voiceStore.stopAndSaveRecording(title: voiceNoteTitle, photo: src)
                            voiceNoteTitle = ""
                            statusBanner = "Đã lưu kỷ niệm ảnh kèm giọng nói!"
                        } else {
                            voiceStore.startRecording()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: voiceStore.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                                .font(.title3)
                            Text(voiceStore.isRecording
                                 ? String(format: "Đang ghi âm (%.1fs) · Bấm để lưu vào ảnh", voiceStore.recordingSeconds)
                                 : "Bấm giữ kỷ niệm bằng Ghi âm (tối đa 60s)")
                                .font(.caption.bold())
                        }
                        .foregroundStyle(voiceStore.isRecording ? .white : CamIDTheme.deepBlack)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(voiceStore.isRecording ? CamIDTheme.dangerRed : CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(12).camIDCard(cornerRadius: 14)
            } else {
                Text("Chọn 1 ảnh trong Chỉnh ảnh để đính kèm bản ghi âm mới (bên dưới là các kỷ niệm đã lưu).")
                    .font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
            }

            if voiceStore.memories.isEmpty {
                Text("Chưa có kỷ niệm âm thanh nào được lưu.")
                    .font(.caption).foregroundStyle(CamIDTheme.textMuted)
                    .frame(maxWidth: .infinity).padding(20)
            } else {
                ForEach(voiceStore.memories) { mem in
                    let playing = voiceStore.playingMemoryID == mem.id
                    HStack(spacing: 12) {
                        if let t = voiceStore.thumbnail(for: mem) {
                            Image(uiImage: t).resizable().scaledToFill()
                                .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mem.title).font(.subheadline.bold()).foregroundStyle(.white).lineLimit(1)
                            Text(String(format: "%.1f giây · %@", mem.durationSeconds, mem.date.formatted(date: .abbreviated, time: .shortened)))
                                .font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                        Button { voiceStore.togglePlay(mem) } label: {
                            Image(systemName: playing ? "stop.fill" : "play.fill")
                                .foregroundStyle(CamIDTheme.deepBlack)
                                .frame(width: 34, height: 34)
                                .background(CamIDTheme.champagneGold, in: Circle())
                        }
                        Button { voiceStore.delete(mem) } label: {
                            Image(systemName: "trash").font(.caption).foregroundStyle(CamIDTheme.dangerRed)
                        }
                    }
                    .padding(10).camIDCard(cornerRadius: 14)
                }
            }
        }
        .padding(14).camIDCard()
    }

    private var noPhotoView: some View {
        Text("Hãy chọn 1 ảnh trong màn hình Chỉnh ảnh trước để sử dụng công cụ này.")
            .font(.caption).foregroundStyle(CamIDTheme.textMuted)
            .frame(maxWidth: .infinity).padding(20)
    }

    private func saveImage(_ img: UIImage) {
        Task {
            guard let d = img.jpegData(compressionQuality: 0.95) else { return }
            if case .success = await photoLibrary.saveNewPhotoData(d) {
                statusBanner = "Đã lưu ảnh chất lượng cao vào Thư viện!"
            }
        }
    }

    private func aspectFit(_ size: CGSize, in bounds: CGSize) -> CGSize {
        let sc = min(bounds.width / max(1, size.width), bounds.height / max(1, size.height))
        return CGSize(width: size.width * sc, height: size.height * sc)
    }
}
