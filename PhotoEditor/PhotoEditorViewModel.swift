import Foundation
import SwiftUI
import SwiftData
import UIKit

@MainActor
final class PhotoEditorViewModel: ObservableObject {
    // Source & Rendered Images
    @Published private(set) var rawOriginalData: Data? = nil
    @Published private(set) var previewSourceImage: UIImage? = nil
    @Published private(set) var previewTransformedOriginal: UIImage? = nil
    @Published private(set) var renderedPreviewImage: UIImage? = nil
    @Published private(set) var isRendering: Bool = false
    @Published private(set) var isExporting: Bool = false

    // Batch Multi-Photo Editing Queue
    @Published var batchQueueDatas: [Data] = []
    @Published var activeBatchIndex: Int = 0
    @Published private(set) var batchExportProgress: String? = nil

    // Non-destructive Edit State & Undo/Redo History
    @Published var recipe: EditRecipeState = .original
    @Published private(set) var undoStack: [EditRecipeState] = []
    @Published private(set) var redoStack: [EditRecipeState] = []

    // Live Preset Thumbnails for current photo
    @Published private(set) var presetThumbnails: [String: UIImage] = [:]
    private var smallThumbSource: UIImage? = nil

    // Imported External .cube 3D LUT & Vision AI Auto-Match
    @Published private(set) var loadedCustomLUT: LoadedCustomLUT? = nil
    @Published private(set) var aiSceneSummary: String? = nil
    @Published private(set) var aiSuggestions: [AIPresetSuggestion] = []
    @Published private(set) var isAnalyzingAI: Bool = false

    // Feedback toast
    @Published var feedbackMessage: String? = nil

    private var customPresets: [ColorPreset] = []
    private var renderTask: Task<Void, Never>? = nil
    private var lastCommittedRecipe: EditRecipeState = .original

    var hasImage: Bool { previewSourceImage != nil }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var activePreset: ColorPreset? {
        PresetLibrary.preset(withID: recipe.selectedPresetID, custom: customPresets)
    }

    var effectiveFormula: ColorFormula {
        recipe.effectiveFormula(presetFormula: activePreset?.formula)
    }

    func updateCustomPresets(_ list: [ColorPreset]) {
        self.customPresets = list
    }

    // MARK: - Load Images (Single / Batch / Saved Project)

    func loadImage(fromData data: Data, initialRecipe: EditRecipeState = .original, clearBatch: Bool = true) {
        if clearBatch {
            batchQueueDatas = []
            activeBatchIndex = 0
        }
        rawOriginalData = data

        guard let preview = ImageUtilities.downsample(data: data, maxPixelSize: 1350) else {
            feedbackMessage = "Không thể đọc dữ liệu ảnh đã chọn."
            return
        }
        previewSourceImage = preview
        smallThumbSource = ImageUtilities.downscale(preview, maxDimension: 180)
        presetThumbnails = [:]

        recipe = initialRecipe
        lastCommittedRecipe = initialRecipe
        undoStack = []
        redoStack = []
        aiSuggestions = []
        aiSceneSummary = nil

        scheduleRender(immediate: true)
        runAIAutoMatch(for: preview)
    }

    func runAIAutoMatch(for image: UIImage) {
        isAnalyzingAI = true
        Task {
            let result = await AIAutoMatchService.recommendPresets(for: image)
            self.aiSceneSummary = result.sceneSummaryVN
            self.aiSuggestions = result.suggestions
            self.isAnalyzingAI = false
        }
    }

    func applyImportedLUT(_ lut: LoadedCustomLUT) {
        pushUndoCheckpoint()
        loadedCustomLUT = lut
        recipe.importedLUTName = lut.name
        recipe.importedLUTIntensity = 1.0
        commitCurrentState()
        scheduleRender(immediate: true)
    }

    func clearImportedLUT() {
        pushUndoCheckpoint()
        loadedCustomLUT = nil
        recipe.importedLUTName = nil
        commitCurrentState()
        scheduleRender(immediate: true)
    }

    func applyDecodedQRRecipe(_ payload: LUTAndQRService.SharedQRRecipePayload) {
        pushUndoCheckpoint()
        recipe.selectedPresetID = payload.presetID
        recipe.presetIntensity = payload.intensity
        recipe.manualFormula = payload.formula
        commitCurrentState()
        scheduleRender(immediate: true)
        feedbackMessage = "Đã áp dụng công thức QR: \(payload.name)"
    }

    func exportCarouselSplit(
        slices: Int,
        photoLibrary: PhotoLibraryService,
        preferences: PreferencesStore
    ) async -> Bool {
        guard let rawData = rawOriginalData, slices >= 2 else { return false }
        isExporting = true
        defer { isExporting = false }

        let formula = effectiveFormula
        let transform = recipe.transform
        let framing = recipe.framing
        let lut = loadedCustomLUT
        let lutIntensity = recipe.importedLUTIntensity
        let fmt = preferences.exportFormat
        let quality = preferences.exportQuality

        let sliceDatas: [Data] = await Task.detached(priority: .userInitiated) {
            guard let fullImage = UIImage(data: rawData) else { return [] }
            let rendered = ImageProcessingEngine.shared.render(
                sourceImage: fullImage,
                rawDataForDepth: rawData,
                formula: formula,
                transform: transform,
                framing: framing,
                customLUT: lut,
                customLUTIntensity: lutIntensity,
                applyTransform: true
            )
            guard let cg = rendered.cgImage else { return [] }
            let sliceW = cg.width / slices
            var results: [Data] = []
            for i in 0..<slices {
                let rect = CGRect(x: i * sliceW, y: 0, width: sliceW, height: cg.height)
                if let cropped = cg.cropping(to: rect) {
                    let ui = UIImage(cgImage: cropped)
                    if let encoded = ImageUtilities.encode(ui, format: fmt, quality: quality) {
                        results.append(encoded)
                    }
                }
            }
            return results
        }.value

        guard !sliceDatas.isEmpty else { return false }
        for d in sliceDatas {
            _ = await photoLibrary.saveNewPhotoData(d)
        }
        return true
    }

    func loadBatch(datas: [Data]) {
        guard let first = datas.first else { return }
        batchQueueDatas = datas
        activeBatchIndex = 0
        loadImage(fromData: first, initialRecipe: .original, clearBatch: false)
        feedbackMessage = "Đã nạp \(datas.count) ảnh để chỉnh hàng loạt."
    }

    func switchBatchPhoto(to index: Int) {
        guard batchQueueDatas.indices.contains(index) else { return }
        activeBatchIndex = index
        let keepRecipe = recipe
        loadImage(fromData: batchQueueDatas[index], initialRecipe: keepRecipe, clearBatch: false)
    }

    func openSavedProject(_ project: SavedEditProject, preferences: PreferencesStore) {
        guard let data = preferences.loadProjectOriginalImageData(fileName: project.originalImageFileName) else {
            feedbackMessage = "Không tìm thấy tệp ảnh gốc của dự án."
            return
        }
        let decodedRecipe = (try? JSONDecoder().decode(EditRecipeState.self, from: project.recipeData)) ?? .original
        loadImage(fromData: data, initialRecipe: decodedRecipe, clearBatch: true)
        feedbackMessage = "Đã mở dự án “\(project.title)”"
    }

    // MARK: - Preset Selection & 0–100% Interpolation

    func selectPreset(_ preset: ColorPreset?) {
        pushUndoCheckpoint()
        if let preset {
            recipe.selectedPresetID = preset.id
            recipe.presetIntensity = 1.0
        } else {
            recipe.selectedPresetID = nil
            recipe.presetIntensity = 1.0
        }
        lastCommittedRecipe = recipe
        scheduleRender(immediate: true)
    }

    func setPresetIntensity(_ value: Double, commit: Bool = false) {
        recipe.presetIntensity = max(0.0, min(1.0, value))
        if commit {
            commitCurrentState()
        }
        scheduleRender(immediate: false)
    }

    // MARK: - Undo / Redo / Reset / Copy / Paste

    func pushUndoCheckpoint() {
        if undoStack.last != lastCommittedRecipe {
            undoStack.append(lastCommittedRecipe)
            if undoStack.count > 35 {
                undoStack.removeFirst()
            }
        }
        redoStack.removeAll()
    }

    func commitCurrentState() {
        if recipe != lastCommittedRecipe {
            undoStack.append(lastCommittedRecipe)
            if undoStack.count > 35 {
                undoStack.removeFirst()
            }
            redoStack.removeAll()
            lastCommittedRecipe = recipe
        }
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(recipe)
        recipe = prev
        lastCommittedRecipe = prev
        scheduleRender(immediate: true)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(recipe)
        recipe = next
        lastCommittedRecipe = next
        scheduleRender(immediate: true)
    }

    func resetAll() {
        guard recipe != .original else { return }
        pushUndoCheckpoint()
        recipe = .original
        lastCommittedRecipe = .original
        scheduleRender(immediate: true)
        feedbackMessage = "Đã đặt lại về ảnh gốc"
    }

    func copyRecipe(to preferences: PreferencesStore) {
        preferences.copiedRecipe = recipe
        feedbackMessage = "Đã sao chép thông số chỉnh ảnh"
    }

    func pasteRecipe(from preferences: PreferencesStore) {
        guard let copied = preferences.copiedRecipe else {
            feedbackMessage = "Chưa có thông số nào được sao chép"
            return
        }
        pushUndoCheckpoint()
        recipe = copied
        lastCommittedRecipe = copied
        scheduleRender(immediate: true)
        feedbackMessage = "Đã dán thông số chỉnh ảnh"
    }

    // MARK: - Live GPU Rendering (Off Main Thread)

    func scheduleRender(immediate: Bool = false) {
        guard let source = previewSourceImage else { return }
        let formula = effectiveFormula
        let transform = recipe.transform
        let framing = recipe.framing
        let lut = loadedCustomLUT
        let lutIntensity = recipe.importedLUTIntensity
        let rawEXIF = rawOriginalData

        renderTask?.cancel()
        renderTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 25_000_000) // 25ms smooth debounce
            }
            if Task.isCancelled { return }
            isRendering = true

            let result: (UIImage, UIImage) = await Task.detached(priority: .userInitiated) {
                let engine = ImageProcessingEngine.shared
                let edited = engine.render(
                    sourceImage: source,
                    rawDataForDepth: rawEXIF,
                    formula: formula,
                    transform: transform,
                    framing: framing,
                    customLUT: lut,
                    customLUTIntensity: lutIntensity,
                    applyTransform: true
                )
                let origTransformed = (transform.isIdentity && framing.isIdentity)
                    ? source
                    : engine.render(
                        sourceImage: source,
                        rawDataForDepth: rawEXIF,
                        formula: .identity,
                        transform: transform,
                        framing: framing,
                        applyTransform: true
                    )
                return (edited, origTransformed)
            }.value

            if Task.isCancelled { return }
            self.renderedPreviewImage = result.0
            self.previewTransformedOriginal = result.1
            self.isRendering = false
        }
    }

    // MARK: - On-Demand Preset Thumbnail Generator

    func thumbnail(for preset: ColorPreset) -> UIImage? {
        if let cached = presetThumbnails[preset.id] {
            return cached
        }
        guard let thumbSrc = smallThumbSource else { return nil }
        let pid = preset.id
        let formula = preset.formula
        Task.detached(priority: .utility) {
            let rendered = ImageProcessingEngine.shared.render(
                sourceImage: thumbSrc,
                rawDataForDepth: nil,
                formula: formula,
                transform: .identity,
                applyTransform: false
            )
            await MainActor.run { [weak self] in
                self?.presetThumbnails[pid] = rendered
            }
        }
        return thumbSrc
    }

    // MARK: - Save Project, Create Custom Preset, & High-Res Export

    func saveAsProject(
        title: String,
        modelContext: ModelContext,
        preferences: PreferencesStore
    ) {
        guard let rawData = rawOriginalData,
              let fileName = preferences.saveProjectOriginalImageData(rawData),
              let recipeData = try? JSONEncoder().encode(recipe) else {
            feedbackMessage = "Không thể lưu dự án lúc này."
            return
        }
        let thumbData = renderedPreviewImage.flatMap { ImageUtilities.downscale($0, maxDimension: 360).jpegData(compressionQuality: 0.78) }
        let project = SavedEditProject(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Dự án CamID" : title,
            presetName: activePreset?.name ?? "Tùy chỉnh thủ công",
            recipeData: recipeData,
            originalImageFileName: fileName,
            thumbnailJPEG: thumbData
        )
        modelContext.insert(project)
        try? modelContext.save()
        feedbackMessage = "Đã lưu dự án “\(project.title)”"
    }

    func createCustomPreset(
        name: String,
        category: PresetCategory,
        descriptionVN: String,
        modelContext: ModelContext
    ) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            feedbackMessage = "Vui lòng nhập tên cho bộ màu cá nhân."
            return
        }
        guard let formulaData = try? JSONEncoder().encode(effectiveFormula) else { return }
        let custom = CustomColorPreset(
            name: trimmed,
            categoryRaw: category.rawValue,
            descriptionVN: descriptionVN.isEmpty ? "Bộ màu cá nhân tạo bởi bạn trên CamID." : descriptionVN,
            badgeHex: category.accentHex,
            formulaData: formulaData
        )
        modelContext.insert(custom)
        try? modelContext.save()
        feedbackMessage = "Đã tạo bộ màu cá nhân “\(trimmed)”"
    }

    func exportCurrentHighRes(
        photoLibrary: PhotoLibraryService,
        preferences: PreferencesStore,
        modelContext: ModelContext
    ) async {
        guard let rawData = rawOriginalData else { return }
        isExporting = true
        defer { isExporting = false }

        let formula = effectiveFormula
        let transform = recipe.transform
        let framing = recipe.framing
        let lut = loadedCustomLUT
        let lutIntensity = recipe.importedLUTIntensity
        let fmt = preferences.exportFormat
        let quality = preferences.exportQuality
        let stripPrivacy = preferences.stripPrivacyMetadataOnExport

        let encodedData: Data? = await Task.detached(priority: .userInitiated) {
            guard let fullImage = UIImage(data: rawData) else { return nil }
            let rendered = ImageProcessingEngine.shared.render(
                sourceImage: fullImage,
                rawDataForDepth: rawData,
                formula: formula,
                transform: transform,
                framing: framing,
                customLUT: lut,
                customLUTIntensity: lutIntensity,
                applyTransform: true
            )
            return ImageUtilities.encode(
                rendered,
                format: fmt,
                quality: quality,
                stripPrivacyMetadata: stripPrivacy,
                sourceDataForEXIF: rawData
            )
        }.value

        guard let encodedData else {
            feedbackMessage = "Lỗi xử lý ảnh chất lượng cao."
            return
        }

        let res = await photoLibrary.saveNewPhotoData(encodedData)
        switch res {
        case .success:
            let thumb = renderedPreviewImage.flatMap { ImageUtilities.downscale($0, maxDimension: 280).jpegData(compressionQuality: 0.72) }
            let history = EditHistoryRecord(
                presetUsed: activePreset?.name ?? "Chỉnh thủ công",
                summaryVN: "Xuất \(fmt.rawValue) · Cường độ \(Int((recipe.presetIntensity * 100).rounded()))%",
                thumbnailJPEG: thumb
            )
            modelContext.insert(history)
            try? modelContext.save()
            feedbackMessage = "Đã lưu ảnh chất lượng cao (\(fmt.rawValue)) vào Thư viện (giữ nguyên ảnh gốc)."
        case .failure(let err):
            feedbackMessage = err.localizedDescription
        }
    }

    func exportAllBatchHighRes(
        photoLibrary: PhotoLibraryService,
        preferences: PreferencesStore,
        modelContext: ModelContext
    ) async {
        guard !batchQueueDatas.isEmpty else { return }
        isExporting = true
        defer {
            isExporting = false
            batchExportProgress = nil
        }

        let formula = effectiveFormula
        let transform = recipe.transform
        let framing = recipe.framing
        let lut = loadedCustomLUT
        let lutIntensity = recipe.importedLUTIntensity
        let fmt = preferences.exportFormat
        let quality = preferences.exportQuality
        let stripPrivacy = preferences.stripPrivacyMetadataOnExport
        var savedCount = 0

        for (idx, data) in batchQueueDatas.enumerated() {
            batchExportProgress = "Đang xuất ảnh \(idx + 1)/\(batchQueueDatas.count)..."
            let outData: Data? = await Task.detached(priority: .userInitiated) {
                guard let img = UIImage(data: data) else { return nil }
                let rendered = ImageProcessingEngine.shared.render(
                    sourceImage: img,
                    rawDataForDepth: data,
                    formula: formula,
                    transform: transform,
                    framing: framing,
                    customLUT: lut,
                    customLUTIntensity: lutIntensity,
                    applyTransform: true
                )
                return ImageUtilities.encode(
                    rendered,
                    format: fmt,
                    quality: quality,
                    stripPrivacyMetadata: stripPrivacy,
                    sourceDataForEXIF: data
                )
            }.value

            if let outData {
                let res = await photoLibrary.saveNewPhotoData(outData)
                if case .success = res { savedCount += 1 }
            }
        }

        let thumb = renderedPreviewImage.flatMap { ImageUtilities.downscale($0, maxDimension: 240).jpegData(compressionQuality: 0.7) }
        let rec = EditHistoryRecord(
            presetUsed: activePreset?.name ?? "Chỉnh hàng loạt",
            summaryVN: "Xuất hàng loạt \(savedCount)/\(batchQueueDatas.count) ảnh (\(fmt.rawValue))",
            thumbnailJPEG: thumb
        )
        modelContext.insert(rec)
        try? modelContext.save()
        feedbackMessage = "Đã xuất thành công \(savedCount)/\(batchQueueDatas.count) ảnh vào Thư viện!"
    }
}
