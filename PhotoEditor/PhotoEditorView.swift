import SwiftUI
import PhotosUI
import SwiftData

struct PhotoEditorView: View {
    @ObservedObject var vm: PhotoEditorViewModel
    @ObservedObject var photoLibrary: PhotoLibraryService
    @ObservedObject var preferences: PreferencesStore

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CustomColorPreset.createdAt, order: .reverse) private var savedCustomPresets: [CustomColorPreset]
    @Query private var favoriteEntries: [FavoritePresetEntry]
    @Query(sort: \SavedEditProject.updatedAt, order: .reverse) private var savedProjects: [SavedEditProject]

    @State private var selectedPickerItems: [PhotosPickerItem] = []
    @State private var activeTool: EditorToolTab = .presets
    @State private var selectedCategoryFilter: CategoryTab = .category(.cinema)
    @State private var isComparingBeforeAfter: Bool = false

    // Sheets & Modals
    @State private var showPresetBrowser = false
    @State private var showImageAnalysis = false
    @State private var showSaveProjectSheet = false
    @State private var showCreatePresetSheet = false
    @State private var showPublishingStudio = false
    @State private var showCreativeStudios = false
    @State private var showAIStudioTools = false
    @State private var showFlagshipStudios = false
    @State private var showMasterStudio = false
    @State private var showAISuggestionsSheet = false
    @State private var isSpotHealingMode = false
    @State private var projectTitleInput = ""
    @State private var customPresetNameInput = ""
    @State private var customPresetDescInput = ""
    @State private var customPresetCategory: PresetCategory = .creative

    enum EditorToolTab: String, CaseIterable {
        case presets = "Bộ màu"
        case manual = "Thủ công"
        case advanced = "Nâng cao"
        case framing = "Khung & Dấu"
        case crop = "Cắt & Xoay"

        var icon: String {
            switch self {
            case .presets: return "camera.filters"
            case .manual: return "slider.horizontal.3"
            case .advanced: return "waveform.path.ecg.rectangle"
            case .framing: return "photo.artframe"
            case .crop: return "crop.rotate"
            }
        }
    }

    enum CategoryTab: Hashable {
        case favorites
        case custom
        case category(PresetCategory)
    }

    private var customColorPresets: [ColorPreset] {
        savedCustomPresets.compactMap { $0.toColorPreset() }
    }

    private var favoriteIDs: Set<String> {
        Set(favoriteEntries.map { $0.presetID })
    }

    private var displayedPresets: [ColorPreset] {
        let all = PresetLibrary.builtInPresets + customColorPresets
        switch selectedCategoryFilter {
        case .favorites:
            return all.filter { favoriteIDs.contains($0.id) }
        case .custom:
            return customColorPresets
        case .category(let cat):
            return all.filter { $0.category == cat }
        }
    }

    var body: some View {
        ZStack {
            CamIDTheme.deepBlack.ignoresSafeArea()

            if vm.hasImage {
                editorWorkspace
            } else {
                emptyPickerLanding
            }

            if vm.isExporting {
                ZStack {
                    Color.black.opacity(0.65).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(CamIDTheme.champagneGold)
                            .scaleEffect(1.3)
                        Text(vm.batchExportProgress ?? "Đang xuất ảnh chất lượng cao...")
                            .font(.subheadline.bold())
                            .foregroundStyle(CamIDTheme.pureWhite)
                    }
                    .padding(24)
                    .camIDCard(cornerRadius: 20)
                }
            }
        }
        .onAppear {
            vm.updateCustomPresets(customColorPresets)
        }
        .onChange(of: savedCustomPresets.count) { _, _ in
            vm.updateCustomPresets(customColorPresets)
        }
        .onChange(of: selectedPickerItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task {
                var datas: [Data] = []
                for item in newItems {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        datas.append(data)
                    }
                }
                if datas.count == 1, let single = datas.first {
                    vm.loadImage(fromData: single, clearBatch: true)
                } else if datas.count > 1 {
                    vm.loadBatch(datas: datas)
                }
                selectedPickerItems = []
            }
        }
        .sheet(isPresented: $showPresetBrowser) {
            PresetBrowserView(
                customPresets: customColorPresets,
                favoriteIDs: favoriteIDs,
                onToggleFavorite: toggleFavorite,
                onApplyPreset: { preset in
                    vm.selectPreset(preset)
                }
            )
        }
        .sheet(isPresented: $showImageAnalysis) {
            if let raw = vm.rawOriginalData {
                ImageAnalysisView(imageData: raw, previewImage: vm.renderedPreviewImage ?? vm.previewSourceImage)
            }
        }
        .sheet(isPresented: $showSaveProjectSheet) {
            saveProjectSheet
        }
        .sheet(isPresented: $showCreatePresetSheet) {
            createCustomPresetSheet
        }
        .sheet(isPresented: $showPublishingStudio) {
            PublishingAndLUTStudioSheet(vm: vm, photoLibrary: photoLibrary, preferences: preferences)
        }
        .sheet(isPresented: $showCreativeStudios) {
            CreativeStudiosSheet(vm: vm, photoLibrary: photoLibrary, preferences: preferences)
        }
        .sheet(isPresented: $showAIStudioTools) {
            AIStudioAndToolsSheet(vm: vm, photoLibrary: photoLibrary, preferences: preferences)
        }
        .sheet(isPresented: $showFlagshipStudios) {
            FlagshipStudiosSheet(vm: vm, photoLibrary: photoLibrary, preferences: preferences)
        }
        .sheet(isPresented: $showMasterStudio) {
            MasterStudioSheet(vm: vm, photoLibrary: photoLibrary)
        }
        .sheet(isPresented: $showAISuggestionsSheet) {
            aiAutoMatchSheet
        }
    }

    // MARK: - Empty Photo Selection Screen (Screen #6: Chọn ảnh)

    private var emptyPickerLanding: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 22) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Chỉnh ảnh CamID")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(CamIDTheme.pureWhite)
                        Text("Chọn ảnh → Chạm bộ màu → Lưu chất lượng cao")
                            .font(.subheadline)
                            .foregroundStyle(CamIDTheme.textSecondary)
                    }
                    Spacer()
                    BrandAvatarView(size: 46)
                }
                .padding(.top, 10)

                // Main Photo Picker Card
                VStack(spacing: 16) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 44))
                        .foregroundStyle(CamIDTheme.champagneGold)

                    Text("Chọn ảnh để bắt đầu chỉnh màu")
                        .font(.headline)
                        .foregroundStyle(CamIDTheme.pureWhite)

                    Text("Hỗ trợ ảnh độ phân giải cao, giữ nguyên ảnh gốc không phá hủy và cho phép chỉnh nhiều ảnh cùng lúc.")
                        .font(.caption)
                        .foregroundStyle(CamIDTheme.textSecondary)
                        .multilineTextAlignment(.center)

                    PhotosPicker(
                        selection: $selectedPickerItems,
                        maxSelectionCount: 12,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        HStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle")
                            Text("Chọn ảnh từ Thư viện (1 hoặc nhiều ảnh)")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(CamIDTheme.deepBlack)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(22)
                .camIDCard(cornerRadius: 22)

                // Quick Browse 63 Exclusive Presets
                Button {
                    showPresetBrowser = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "camera.filters")
                            .font(.title3)
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .frame(width: 44, height: 44)
                            .background(CamIDTheme.champagneGold.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Khám phá \(PresetLibrary.builtInPresets.count + customColorPresets.count) bộ màu độc quyền")
                                .font(.subheadline.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("Điện ảnh, Hoài cổ, Trong trẻo, Hàn Quốc, Nhật Bản, Đen trắng...")
                                .font(.caption2)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(CamIDTheme.textMuted)
                    }
                    .padding(14)
                    .camIDCard(cornerRadius: 18)
                }

                // Quick Master Studio (#42 Depth Refocus 3D Fog, #47 Packshot, #49 Poster Text, #45 Voice Journal)
                Button {
                    showMasterStudio = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "cube.transparent.fill")
                            .font(.title3)
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .frame(width: 44, height: 44)
                            .background(CamIDTheme.champagneGold.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Phòng Master · Đổi Nét 3D · Sản Phẩm · Poster · Ghi Âm")
                                .font(.subheadline.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("Đổi khẩu độ & sương mù 3D sau chụp, bóng đổ bán hàng, chữ Poster & Nhật ký âm thanh")
                                .font(.caption2)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(CamIDTheme.textMuted)
                    }
                    .padding(14)
                    .camIDCard(cornerRadius: 18)
                }

                // Quick Flagship 3D Parallax, AI Relight, Story 9:16, Reels, PDF Book, Sticker & OCR Studio
                Button {
                    showFlagshipStudios = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "crown.fill")
                            .font(.title3)
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .frame(width: 44, height: 44)
                            .background(CamIDTheme.champagneGold.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Phòng Flagship · Ảnh 3D · Đèn AI · Sách PDF · Reel")
                                .font(.subheadline.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("Ảnh nổi 3D, Story 9:16, Video trình chiếu nhạc, Sách PDF, Sticker PNG & Đọc chữ OCR")
                                .font(.caption2)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(CamIDTheme.textMuted)
                    }
                    .padding(14)
                    .camIDCard(cornerRadius: 18)
                }

                // Quick AI Cutout, ID Photo, Magazine Text, Video Frame, Privacy Blur & Album Sync Studio
                Button {
                    showAIStudioTools = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.and.background.dotted")
                            .font(.title3)
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .frame(width: 44, height: 44)
                            .background(CamIDTheme.champagneGold.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Phòng AI · Tách Nền · Ảnh Thẻ · Tách Ảnh Video")
                                .font(.subheadline.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("Tách PNG, Ảnh thẻ 3×4/4×6, Chữ sau người, Che riêng tư, Dải phim 35mm & Đồng bộ bộ ảnh")
                                .font(.caption2)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(CamIDTheme.textMuted)
                    }
                    .padding(14)
                    .camIDCard(cornerRadius: 18)
                }

                // Quick Creative Studios (Video Grade, Double Exposure, Contact Sheet, Palette Card)
                Button {
                    showCreativeStudios = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "film.stack.fill")
                            .font(.title3)
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .frame(width: 44, height: 44)
                            .background(CamIDTheme.champagneGold.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Phòng Sáng Tạo · Chỉnh Màu Video · Contact Sheet")
                                .font(.subheadline.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("Chỉnh màu video 63 bộ màu, phơi sáng kép, thẻ bảng màu & học màu từ ảnh mẫu")
                                .font(.caption2)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(CamIDTheme.textMuted)
                    }
                    .padding(14)
                    .camIDCard(cornerRadius: 18)
                }

                // Quick Collage & LUT Studio shortcut
                Button {
                    showPublishingStudio = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.grid.3x2.fill")
                            .font(.title3)
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .frame(width: 44, height: 44)
                            .background(CamIDTheme.champagneGold.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ghép khung ảnh · Tách Carousel · LUT & QR")
                                .font(.subheadline.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("Ghép 2–4 ảnh tối giản, nhập tệp .cube và quét mã QR công thức màu")
                                .font(.caption2)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(CamIDTheme.textMuted)
                    }
                    .padding(14)
                    .camIDCard(cornerRadius: 18)
                }

                // Reopen Saved Projects
                if !savedProjects.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("DỰ ÁN ĐÃ LƯU GẦN ĐÂY")
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.champagneGold)

                        ForEach(savedProjects.prefix(4)) { project in
                            Button {
                                vm.openSavedProject(project, preferences: preferences)
                            } label: {
                                HStack(spacing: 12) {
                                    if let data = project.thumbnailJPEG, let img = UIImage(data: data) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 52, height: 52)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    } else {
                                        RoundedRectangle(cornerRadius: 10)
                                            .fill(CamIDTheme.surfaceGray)
                                            .frame(width: 52, height: 52)
                                    }
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(project.title)
                                            .font(.subheadline.bold())
                                            .foregroundStyle(CamIDTheme.pureWhite)
                                        Text("Bộ màu: \(project.presetName)")
                                            .font(.caption2)
                                            .foregroundStyle(CamIDTheme.textSecondary)
                                    }
                                    Spacer()
                                    Text("Mở tiếp")
                                        .font(.caption.bold())
                                        .foregroundStyle(CamIDTheme.champagneGold)
                                }
                                .padding(10)
                                .camIDCard(cornerRadius: 14)
                            }
                        }
                    }
                }

                Spacer(minLength: 90)
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Main Editor Workspace (Screen #7)

    private var editorWorkspace: some View {
        VStack(spacing: 0) {
            editorTopToolbar

            // Batch multi-photo strip when editing multiple photos
            if vm.batchQueueDatas.count > 1 {
                batchStrip
            }

            // Image Preview Canvas (Zoomable OR Drag Before/After Split)
            ZStack {
                CamIDTheme.deepBlack

                if let edited = vm.renderedPreviewImage ?? vm.previewSourceImage,
                   let original = vm.previewTransformedOriginal ?? vm.previewSourceImage {
                    if isComparingBeforeAfter {
                        BeforeAfterSplitView(originalImage: original, editedImage: edited)
                    } else if isSpotHealingMode {
                        GeometryReader { geo in
                            ZStack {
                                Image(uiImage: edited)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .contentShape(Rectangle())
                                    .gesture(
                                        DragGesture(minimumDistance: 0)
                                            .onEnded { val in
                                                let nx = Double(min(max(val.location.x / max(1, geo.size.width), 0.02), 0.98))
                                                let ny = Double(min(max(val.location.y / max(1, geo.size.height), 0.02), 0.98))
                                                vm.pushUndoCheckpoint()
                                                vm.recipe.manualFormula.spotHealPoints.append(SpotHealPoint(normalizedX: nx, normalizedY: ny))
                                                vm.commitCurrentState()
                                                vm.scheduleRender(immediate: true)
                                                preferences.triggerHaptic(.light)
                                            }
                                    )

                                VStack {
                                    HStack {
                                        Text("Chạm trực tiếp vào khuyết điểm cần tẩy (\(vm.recipe.manualFormula.spotHealPoints.count) điểm)")
                                            .font(.caption2.bold()).foregroundStyle(CamIDTheme.deepBlack)
                                            .padding(.horizontal, 10).padding(.vertical, 5)
                                            .background(CamIDTheme.champagneGold, in: Capsule())
                                        if !vm.recipe.manualFormula.spotHealPoints.isEmpty {
                                            Button("Xóa điểm tẩy") {
                                                vm.pushUndoCheckpoint()
                                                vm.recipe.manualFormula.spotHealPoints.removeAll()
                                                vm.commitCurrentState()
                                                vm.scheduleRender(immediate: true)
                                            }
                                            .font(.caption2.bold()).foregroundStyle(.white)
                                            .padding(.horizontal, 9).padding(.vertical, 5)
                                            .background(CamIDTheme.dangerRed, in: Capsule())
                                        }
                                    }
                                    .padding(.top, 10)
                                    Spacer()
                                }
                            }
                        }
                    } else {
                        ZoomableImageView(image: edited)
                    }
                }

                if vm.isRendering {
                    VStack {
                        HStack {
                            Spacer()
                            ProgressView()
                                .tint(CamIDTheme.champagneGold)
                                .padding(8)
                                .background(Color.black.opacity(0.6), in: Circle())
                                .padding(10)
                        }
                        Spacer()
                    }
                }

                // Active Feedback Toast
                if let msg = vm.feedbackMessage {
                    VStack {
                        Spacer()
                        Text(msg)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(CamIDTheme.pureWhite)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.82), in: Capsule())
                            .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.45), lineWidth: 0.8))
                            .padding(.bottom, 10)
                            .onTapGesture { vm.feedbackMessage = nil }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            // Quick Utility Bar (Compare, Copy, Paste, Save Project, Create Preset, Analyze)
            quickUtilityBar

            // Active Tool Panel
            VStack(spacing: 0) {
                switch activeTool {
                case .presets:
                    presetsPanel
                case .manual:
                    manualAdjustmentsPanel
                case .advanced:
                    AdvancedColorRoomView(vm: vm)
                        .frame(height: 258)
                case .framing:
                    FramingAndWatermarkPanel(vm: vm)
                        .frame(height: 258)
                case .crop:
                    CropTransformView(vm: vm)
                        .frame(height: 258)
                }

                // Bottom Tool Switcher Bar
                HStack(spacing: 0) {
                    ForEach(EditorToolTab.allCases, id: \.self) { tool in
                        let selected = (activeTool == tool)
                        Button {
                            activeTool = tool
                            preferences.triggerHaptic(.light)
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: tool.icon)
                                    .font(.system(size: 15, weight: .semibold))
                                Text(tool.rawValue)
                                    .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                            }
                            .foregroundStyle(selected ? CamIDTheme.champagneGold : CamIDTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                        }
                    }
                }
                .background(CamIDTheme.charcoalBlack)
                .overlay(Rectangle().frame(height: 0.7).foregroundStyle(Color.white.opacity(0.08)), alignment: .top)
            }
            .background(CamIDTheme.charcoalBlack)
        }
    }

    // MARK: - Top Toolbar

    private var editorTopToolbar: some View {
        HStack(spacing: 10) {
            PhotosPicker(
                selection: $selectedPickerItems,
                maxSelectionCount: 12,
                matching: .images,
                photoLibrary: .shared()
            ) {
                Label("Đổi ảnh", systemImage: "photo.badge.plus")
                    .font(.caption.bold())
                    .foregroundStyle(CamIDTheme.pureWhite)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(CamIDTheme.surfaceElevated, in: Capsule())
            }

            Spacer()

            Button { vm.undo() } label: {
                Image(systemName: "arrow.uturn.backward")
                    .foregroundStyle(vm.canUndo ? CamIDTheme.pureWhite : CamIDTheme.textMuted)
                    .padding(7)
            }
            .disabled(!vm.canUndo)

            Button { vm.redo() } label: {
                Image(systemName: "arrow.uturn.forward")
                    .foregroundStyle(vm.canRedo ? CamIDTheme.pureWhite : CamIDTheme.textMuted)
                    .padding(7)
            }
            .disabled(!vm.canRedo)

            Button { vm.resetAll() } label: {
                Text("Đặt lại")
                    .font(.caption.bold())
                    .foregroundStyle(CamIDTheme.textSecondary)
            }

            Menu {
                Button {
                    Task {
                        await vm.exportCurrentHighRes(
                            photoLibrary: photoLibrary,
                            preferences: preferences,
                            modelContext: modelContext
                        )
                    }
                } label: {
                    Label("Lưu ảnh này chất lượng cao", systemImage: "square.and.arrow.down")
                }

                if vm.batchQueueDatas.count > 1 {
                    Button {
                        Task {
                            await vm.exportAllBatchHighRes(
                                photoLibrary: photoLibrary,
                                preferences: preferences,
                                modelContext: modelContext
                            )
                        }
                    } label: {
                        Label("Xuất toàn bộ \(vm.batchQueueDatas.count) ảnh", systemImage: "square.stack.3d.down.right")
                    }
                }

                Button {
                    projectTitleInput = vm.activePreset?.name ?? "Dự án CamID"
                    showSaveProjectSheet = true
                } label: {
                    Label("Lưu dưới dạng dự án", systemImage: "folder.badge.plus")
                }

                Button {
                    showCreatePresetSheet = true
                } label: {
                    Label("Lưu thành bộ màu cá nhân", systemImage: "sparkles.rectangle.stack")
                }
            } label: {
                Text("Lưu ảnh")
                    .font(.caption.bold())
                    .foregroundStyle(CamIDTheme.deepBlack)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(CamIDTheme.champagneGold, in: Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(CamIDTheme.charcoalBlack)
    }

    // MARK: - Batch Strip

    private var batchStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Text("Hàng loạt (\(vm.batchQueueDatas.count)):")
                    .font(.caption2.bold())
                    .foregroundStyle(CamIDTheme.champagneGold)
                ForEach(vm.batchQueueDatas.indices, id: \.self) { idx in
                    Button {
                        vm.switchBatchPhoto(to: idx)
                    } label: {
                        Text("Ảnh \(idx + 1)")
                            .font(.caption2.bold())
                            .foregroundStyle(vm.activeBatchIndex == idx ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(vm.activeBatchIndex == idx ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(CamIDTheme.surfaceElevated)
    }

    // MARK: - Quick Utility Strip

    private var quickUtilityBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                utilityPill(
                    icon: "wand.and.rays",
                    title: vm.recipe.manualFormula.autoEnhance ? "Đã Tự Động Tối Ưu" : "Tối ưu 1 chạm",
                    isActive: vm.recipe.manualFormula.autoEnhance
                ) {
                    vm.pushUndoCheckpoint()
                    vm.recipe.manualFormula.autoEnhance.toggle()
                    vm.commitCurrentState()
                    vm.scheduleRender(immediate: true)
                    preferences.triggerHaptic(.medium)
                }

                utilityPill(icon: "person.and.background.dotted", title: "Tách nền & AI Pro", isActive: false) {
                    showAIStudioTools = true
                }

                utilityPill(icon: "crown.fill", title: "Flagship 3D · PDF · OCR", isActive: false) {
                    showFlagshipStudios = true
                }

                utilityPill(icon: "cube.transparent.fill", title: "Master 3D · Sản Phẩm · Chữ", isActive: false) {
                    showMasterStudio = true
                }

                utilityPill(icon: "level.fill", title: "AI Căn Thẳng", isActive: abs(vm.recipe.transform.straightenDegrees) > 0.2) {
                    guard let src = vm.previewSourceImage else { return }
                    if let deg = ImageProcessingEngine.shared.detectHorizonStraightenDegrees(for: src) {
                        vm.pushUndoCheckpoint()
                        vm.recipe.transform.straightenDegrees = -deg
                        vm.commitCurrentState()
                        vm.scheduleRender(immediate: true)
                        vm.feedbackMessage = String(format: "AI đã xoay thẳng chân trời %.1f°!", -deg)
                        preferences.triggerHaptic(.medium)
                    } else {
                        vm.feedbackMessage = "Đường chân trời đã khá thẳng hoặc chưa rõ góc nghiêng."
                    }
                }

                utilityPill(
                    icon: "sparkles",
                    title: "AI gợi ý màu",
                    isActive: !vm.aiSuggestions.isEmpty
                ) {
                    showAISuggestionsSheet = true
                }

                utilityPill(
                    icon: "bandage.fill",
                    title: isSpotHealingMode ? "Xong tẩy điểm" : "Tẩy khuyết điểm",
                    isActive: isSpotHealingMode
                ) {
                    isSpotHealingMode.toggle()
                    if isSpotHealingMode { isComparingBeforeAfter = false }
                }

                utilityPill(icon: "film.stack", title: "Sáng tạo · Video · 2×2") {
                    showCreativeStudios = true
                }

                utilityPill(
                    icon: "rectangle.split.2x1",
                    title: isComparingBeforeAfter ? "Tắt so sánh" : "So sánh trước/sau",
                    isActive: isComparingBeforeAfter
                ) {
                    isComparingBeforeAfter.toggle()
                    if isComparingBeforeAfter { isSpotHealingMode = false }
                }

                utilityPill(icon: "qrcode", title: "LUT · QR · Ghép") {
                    showPublishingStudio = true
                }

                utilityPill(icon: "doc.on.doc", title: "Sao chép thông số") {
                    vm.copyRecipe(to: preferences)
                }

                utilityPill(icon: "doc.on.clipboard", title: "Dán thông số", isActive: preferences.copiedRecipe != nil) {
                    vm.pasteRecipe(from: preferences)
                }

                utilityPill(icon: "info.circle", title: "Phân tích ảnh") {
                    showImageAnalysis = true
                }

                utilityPill(icon: "square.grid.2x2", title: "Kho bộ màu") {
                    showPresetBrowser = true
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .background(CamIDTheme.charcoalBlack)
        .overlay(Rectangle().frame(height: 0.6).foregroundStyle(Color.white.opacity(0.08)), alignment: .top)
    }

    private func utilityPill(icon: String, title: String, isActive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(isActive ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isActive ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
        }
    }

    // MARK: - One-Tap Presets Panel (Priority #1)

    private var presetsPanel: some View {
        VStack(spacing: 10) {
            // Active Preset Name + Favorite + 0–100% Intensity Slider
            if let active = vm.activePreset {
                VStack(spacing: 4) {
                    HStack {
                        Text(active.name)
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.champagneGold)
                        Text("· \(active.category.rawValue)")
                            .font(.caption2)
                            .foregroundStyle(CamIDTheme.textSecondary)
                        Spacer()
                        Button {
                            toggleFavorite(active.id)
                        } label: {
                            Image(systemName: favoriteIDs.contains(active.id) ? "heart.fill" : "heart")
                                .font(.caption)
                                .foregroundStyle(favoriteIDs.contains(active.id) ? CamIDTheme.champagneGold : CamIDTheme.textSecondary)
                        }
                        Text("Cường độ \(Int((vm.recipe.presetIntensity * 100).rounded()))%")
                            .font(.caption.monospaced().bold())
                            .foregroundStyle(CamIDTheme.pureWhite)
                    }
                    Slider(
                        value: Binding(
                            get: { vm.recipe.presetIntensity },
                            set: { vm.setPresetIntensity($0, commit: false) }
                        ),
                        in: 0.0...1.0
                    ) { editing in
                        if !editing { vm.commitCurrentState() }
                    }
                    .tint(CamIDTheme.champagneGold)
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
            } else {
                HStack {
                    Text("Chọn một bộ màu bên dưới để áp dụng tức thì")
                        .font(.caption)
                        .foregroundStyle(CamIDTheme.textSecondary)
                    Spacer()
                    Text("\(PresetLibrary.builtInPresets.count + customColorPresets.count) bộ màu")
                        .font(.caption2.bold())
                        .foregroundStyle(CamIDTheme.champagneGold)
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
            }

            // Category Pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    categoryChip("Yêu thích", selected: selectedCategoryFilter == .favorites) {
                        selectedCategoryFilter = .favorites
                    }
                    categoryChip("Cá nhân", selected: selectedCategoryFilter == .custom) {
                        selectedCategoryFilter = .custom
                    }
                    ForEach(PresetCategory.allCases) { cat in
                        categoryChip(cat.rawValue, selected: selectedCategoryFilter == .category(cat)) {
                            selectedCategoryFilter = .category(cat)
                        }
                    }
                }
                .padding(.horizontal, 14)
            }

            // Horizontal Live Preset Strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    // Original (No Preset) Card
                    Button {
                        vm.selectPreset(nil)
                    } label: {
                        VStack(spacing: 5) {
                            ZStack {
                                if let orig = vm.previewSourceImage {
                                    Image(uiImage: orig)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 72, height: 78)
                                        .clipped()
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(vm.recipe.selectedPresetID == nil ? CamIDTheme.champagneGold : Color.white.opacity(0.15), lineWidth: vm.recipe.selectedPresetID == nil ? 2.2 : 0.8)
                            )
                            Text("Ảnh gốc")
                                .font(.system(size: 10.5, weight: vm.recipe.selectedPresetID == nil ? .bold : .medium))
                                .foregroundStyle(vm.recipe.selectedPresetID == nil ? CamIDTheme.champagneGold : CamIDTheme.pureWhite)
                        }
                        .frame(width: 74)
                    }

                    ForEach(displayedPresets) { preset in
                        let isSelected = (vm.recipe.selectedPresetID == preset.id)
                        Button {
                            vm.selectPreset(preset)
                            preferences.triggerHaptic(.light)
                        } label: {
                            VStack(spacing: 5) {
                                ZStack(alignment: .topTrailing) {
                                    if let thumb = vm.thumbnail(for: preset) {
                                        Image(uiImage: thumb)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 72, height: 78)
                                            .clipped()
                                    } else {
                                        preset.accentColor.opacity(0.35)
                                            .frame(width: 72, height: 78)
                                    }

                                    if favoriteIDs.contains(preset.id) {
                                        Image(systemName: "heart.fill")
                                            .font(.system(size: 9))
                                            .foregroundStyle(CamIDTheme.champagneGold)
                                            .padding(4)
                                            .background(Color.black.opacity(0.55), in: Circle())
                                            .padding(4)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(isSelected ? CamIDTheme.champagneGold : Color.white.opacity(0.15), lineWidth: isSelected ? 2.2 : 0.8)
                                )

                                Text(preset.name)
                                    .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? CamIDTheme.champagneGold : CamIDTheme.pureWhite)
                                    .lineLimit(1)
                            }
                            .frame(width: 74)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
        }
        .frame(height: 236)
    }

    private func categoryChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(selected ? CamIDTheme.deepBlack : CamIDTheme.textSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(selected ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
        }
    }

    // MARK: - 15 Manual Adjustment Sliders Panel (Screen #10)

    private var manualAdjustmentsPanel: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                ParameterSliderRow(title: "Phơi sáng", value: $vm.recipe.manualFormula.exposure, range: -2.0...2.0, displayMultiplier: 50) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Độ sáng", value: $vm.recipe.manualFormula.brightness, range: -0.5...0.5, displayMultiplier: 200) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Độ tương phản", value: $vm.recipe.manualFormula.contrast, range: -1.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Vùng sáng", value: $vm.recipe.manualFormula.highlights, range: -1.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Vùng tối", value: $vm.recipe.manualFormula.shadows, range: -1.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Điểm trắng", value: $vm.recipe.manualFormula.whites, range: -1.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Điểm đen", value: $vm.recipe.manualFormula.blacks, range: -1.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Nhiệt độ", value: $vm.recipe.manualFormula.temperature, range: -1.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Sắc độ", value: $vm.recipe.manualFormula.tint, range: -1.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Độ bão hòa", value: $vm.recipe.manualFormula.saturation, range: -1.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Độ sống động", value: $vm.recipe.manualFormula.vibrance, range: -1.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Độ nét", value: $vm.recipe.manualFormula.sharpness, range: 0.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Độ rõ nét", value: $vm.recipe.manualFormula.clarity, range: -1.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Hạt phim", value: $vm.recipe.manualFormula.grain, range: 0.0...1.0) { vm.commitCurrentState() }
                ParameterSliderRow(title: "Tối góc", value: $vm.recipe.manualFormula.vignette, range: 0.0...1.0) { vm.commitCurrentState() }
            }
            .padding(14)
        }
        .frame(height: 258)
        .onChange(of: vm.recipe.manualFormula) { _, _ in
            vm.scheduleRender()
        }
    }

    // MARK: - Save Project & Custom Preset Sheets

    private var saveProjectSheet: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                VStack(spacing: 16) {
                    TextField("Tên dự án chỉnh sửa", text: $projectTitleInput)
                        .padding(14)
                        .camIDCard(cornerRadius: 12)
                        .foregroundStyle(CamIDTheme.pureWhite)

                    ChampagnePrimaryButton(title: "Lưu dự án để mở chỉnh tiếp sau", icon: "folder.badge.plus") {
                        vm.saveAsProject(title: projectTitleInput, modelContext: modelContext, preferences: preferences)
                        showSaveProjectSheet = false
                    }
                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("Lưu dự án")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") { showSaveProjectSheet = false }
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }

    private var createCustomPresetSheet: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                VStack(spacing: 14) {
                    TextField("Tên bộ màu cá nhân (VD: Phim Hoàng Hôn)", text: $customPresetNameInput)
                        .padding(14)
                        .camIDCard(cornerRadius: 12)
                        .foregroundStyle(CamIDTheme.pureWhite)

                    TextField("Mô tả phong cách (tùy chọn)", text: $customPresetDescInput)
                        .padding(14)
                        .camIDCard(cornerRadius: 12)
                        .foregroundStyle(CamIDTheme.pureWhite)

                    HStack {
                        Text("Danh mục")
                            .font(.subheadline)
                            .foregroundStyle(CamIDTheme.pureWhite)
                        Spacer()
                        Picker("Danh mục", selection: $customPresetCategory) {
                            ForEach(PresetCategory.allCases) { cat in
                                Text(cat.rawValue).tag(cat)
                            }
                        }
                        .tint(CamIDTheme.champagneGold)
                    }
                    .padding(12)
                    .camIDCard(cornerRadius: 12)

                    ChampagnePrimaryButton(title: "Tạo bộ màu cá nhân", icon: "sparkles") {
                        vm.createCustomPreset(
                            name: customPresetNameInput,
                            category: customPresetCategory,
                            descriptionVN: customPresetDescInput,
                            modelContext: modelContext
                        )
                        customPresetNameInput = ""
                        customPresetDescInput = ""
                        showCreatePresetSheet = false
                    }
                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("Tạo bộ màu cá nhân")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Hủy") { showCreatePresetSheet = false }
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }

    private func toggleFavorite(_ presetID: String) {
        if let existing = favoriteEntries.first(where: { $0.presetID == presetID }) {
            modelContext.delete(existing)
        } else {
            modelContext.insert(FavoritePresetEntry(presetID: presetID))
        }
        try? modelContext.save()
        preferences.triggerHaptic(.light)
    }

    // MARK: - AI Vision Auto-Match Sheet

    private var aiAutoMatchSheet: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.title2)
                                .foregroundStyle(CamIDTheme.champagneGold)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Gợi ý bộ màu thông minh (Vision)")
                                    .font(.headline)
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                Text(vm.aiSceneSummary ?? "Đang phân tích ánh sáng & ngữ cảnh...")
                                    .font(.caption)
                                    .foregroundStyle(CamIDTheme.champagneGold)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .camIDCard()

                        if vm.isAnalyzingAI {
                            HStack {
                                Spacer()
                                ProgressView().tint(CamIDTheme.champagneGold)
                                Spacer()
                            }
                            .padding(.top, 20)
                        } else {
                            ForEach(vm.aiSuggestions) { suggestion in
                                Button {
                                    vm.selectPreset(suggestion.preset)
                                    showAISuggestionsSheet = false
                                } label: {
                                    HStack(spacing: 12) {
                                        Circle()
                                            .fill(suggestion.preset.accentColor)
                                            .frame(width: 14, height: 14)
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack {
                                                Text(suggestion.preset.name)
                                                    .font(.subheadline.bold())
                                                    .foregroundStyle(CamIDTheme.pureWhite)
                                                Text("· \(suggestion.preset.category.rawValue)")
                                                    .font(.caption2)
                                                    .foregroundStyle(CamIDTheme.champagneGold)
                                            }
                                            Text(suggestion.reasonVN)
                                                .font(.caption)
                                                .foregroundStyle(CamIDTheme.textSecondary)
                                                .multilineTextAlignment(.leading)
                                        }
                                        Spacer()
                                        Text("Áp dụng")
                                            .font(.caption.bold())
                                            .foregroundStyle(CamIDTheme.deepBlack)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(CamIDTheme.champagneGold, in: Capsule())
                                    }
                                    .padding(14)
                                    .camIDCard(cornerRadius: 16)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("AI Gợi Ý Bộ Màu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { showAISuggestionsSheet = false }
                        .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }
}
