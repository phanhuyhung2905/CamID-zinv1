import Foundation
import AVFoundation
import CoreImage
import Photos
import UIKit

@MainActor
final class VideoGradingService: ObservableObject {
    @Published private(set) var isExporting: Bool = false
    @Published private(set) var exportProgress: Double = 0.0
    @Published var statusMessage: String? = nil

    /// Extracts a representative frame from the video so the user can preview any of 63 presets instantaneously.
    func extractPreviewFrame(from url: URL) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 960, height: 960)
        return await withCheckedContinuation { cont in
            let time = CMTime(seconds: 0.5, preferredTimescale: 600)
            gen.generateCGImageAsynchronously(for: time) { cg, _, _ in
                if let cg {
                    cont.resume(returning: UIImage(cgImage: cg))
                } else {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    /// Grades an entire video frame-by-frame on GPU using Core Image + Metal and saves directly to Photos.
    func exportGradedVideo(
        sourceURL: URL,
        formula: ColorFormula,
        customLUT: LoadedCustomLUT? = nil,
        customLUTIntensity: Double = 1.0
    ) async -> Bool {
        isExporting = true
        exportProgress = 0.0
        statusMessage = "Đang xử lý màu video bằng GPU..."
        defer { isExporting = false }

        let asset = AVURLAsset(url: sourceURL)
        let composition = AVMutableVideoComposition(asset: asset) { request in
            let source = request.sourceImage.clampedToExtent()
            let graded = ImageProcessingEngine.shared.applyFormulaToVideoFrame(
                source,
                formula: formula,
                customLUT: customLUT,
                customLUTIntensity: customLUTIntensity
            )
            request.finish(with: graded.cropped(to: request.sourceImage.extent), context: ImageProcessingEngine.shared.ciContext)
        }

        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("CamID_Graded_\(UUID().uuidString.prefix(6)).mov")
        try? FileManager.default.removeItem(at: outURL)

        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            statusMessage = "Không thể khởi tạo bộ xuất video."
            return false
        }
        exporter.outputURL = outURL
        exporter.outputFileType = .mov
        exporter.videoComposition = composition
        exporter.shouldOptimizeForNetworkUse = true

        let progressTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            let p = Double(exporter.progress)
            Task { @MainActor [weak self] in
                self?.exportProgress = p
            }
        }

        await exporter.export()
        progressTimer.invalidate()

        guard exporter.status == .completed else {
            statusMessage = "Lỗi xuất video: \(exporter.error?.localizedDescription ?? "Không rõ")"
            return false
        }

        // Save to Photos library
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            _ = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: outURL)
            }
            exportProgress = 1.0
            statusMessage = "Đã xuất video chỉnh màu chất lượng cao vào Thư viện!"
            try? FileManager.default.removeItem(at: outURL)
            return true
        } catch {
            statusMessage = "Không thể lưu video vào Thư viện: \(error.localizedDescription)"
            return false
        }
    }
}
