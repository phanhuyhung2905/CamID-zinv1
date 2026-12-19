import Foundation
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Photos
import Speech
import UIKit
import Vision

// MARK: - #37 Crowd Eraser (Real Per-Pixel Median Stack — Removes Moving Pedestrians & Cars!)

enum CrowdEraserProcessor {
    /// Aligns 7..13 frames and computes the exact per-pixel RGB median across frames so moving people & vehicles vanish completely!
    static func eraseMovingCrowds(frames: [UIImage]) -> UIImage? {
        guard frames.count >= 3 else { return frames.first }
        let normalized = frames.map { ImageUtilities.downscale(ImageUtilities.normalizedOrientation($0), maxDimension: 1280) }
        guard let baseCG = normalized[0].cgImage else { return frames.first }
        let w = baseCG.width
        let h = baseCG.height
        let extent = CGRect(x: 0, y: 0, width: w, height: h)
        let bytesPerRow = w * 4
        let totalBytes = bytesPerRow * h
        let cs = CGColorSpaceCreateDeviceRGB()

        var buffers: [[UInt8]] = []
        buffers.reserveCapacity(normalized.count)

        for (idx, frameUI) in normalized.enumerated() {
            guard let cg = frameUI.cgImage else { continue }
            var ci = CIImage(cgImage: cg)
            if idx > 0 {
                let reg = VNTranslationalImageRegistrationRequest(targetedCGImage: baseCG, options: [:])
                try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([reg])
                if let obs = reg.results?.first {
                    ci = ci.transformed(by: obs.alignmentTransform)
                }
            }
            var buf = [UInt8](repeating: 0, count: totalBytes)
            ImageProcessingEngine.shared.ciContext.render(
                ci.cropped(to: extent),
                toBitmap: &buf,
                rowBytes: bytesPerRow,
                bounds: extent,
                format: .RGBA8,
                colorSpace: cs
            )
            buffers.append(buf)
        }

        let n = buffers.count
        guard n >= 3 else { return normalized.first }
        var output = [UInt8](repeating: 255, count: totalBytes)
        let mid = n / 2

        var rVals = [UInt8](repeating: 0, count: n)
        var gVals = [UInt8](repeating: 0, count: n)
        var bVals = [UInt8](repeating: 0, count: n)

        for px in stride(from: 0, to: totalBytes, by: 4) {
            for k in 0..<n {
                rVals[k] = buffers[k][px]
                gVals[k] = buffers[k][px + 1]
                bVals[k] = buffers[k][px + 2]
            }
            rVals.sort()
            gVals.sort()
            bVals.sort()
            output[px] = rVals[mid]
            output[px + 1] = gVals[mid]
            output[px + 2] = bVals[mid]
            output[px + 3] = 255
        }

        guard let outCtx = CGContext(
            data: &output, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let outCG = outCtx.makeImage() else { return normalized.first }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }
}

// MARK: - #29 Light Painting & Star Trails (Maximum Luminance Lighten Stack)

enum LightPaintingProcessor {
    static func mergeLightTrails(frames: [UIImage]) -> UIImage? {
        guard let first = frames.first, let baseCG = first.cgImage else { return frames.first }
        var acc = CIImage(cgImage: baseCG)
        let extent = acc.extent

        for frame in frames.dropFirst() {
            guard let cg = frame.cgImage else { continue }
            let nextCI = CIImage(cgImage: cg).cropped(to: extent)
            let lighten = CIFilter.lightenBlendMode()
            lighten.inputImage = nextCI
            lighten.backgroundImage = acc
            if let out = lighten.outputImage?.cropped(to: extent) {
                acc = out
            }
        }
        guard let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(acc, from: extent) else {
            return first
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }
}

// MARK: - #27 Vietnamese Speech Voice Shutter ("Chụp đi", "Cười lên", "Một hai ba")

@MainActor
final class VoiceShutterService: ObservableObject {
    @Published private(set) var isListening: Bool = false
    @Published private(set) var statusText: String? = nil

    var onTriggerShutter: (() -> Void)?

    private var recognizer: SFSpeechRecognizer? = SFSpeechRecognizer(locale: Locale(identifier: "vi-VN"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var lastTriggerDate: Date = .distantPast

    private let triggerKeywords = ["chụp", "chup", "cười", "cuoi", "một hai ba", "mot hai ba", "cheese", "bấm", "bam"]

    func startListening() {
        guard !isListening else { return }
        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard authStatus == .authorized else {
                    self.statusText = "Cần cấp quyền Nhận diện giọng nói trong Cài đặt iPhone."
                    return
                }
                self.beginAudioRecognition()
            }
        }
    }

    func stopListening() {
        isListening = false
        statusText = nil
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
    }

    private func beginAudioRecognition() {
        stopListening()
        guard let recognizer = recognizer ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            statusText = "Bộ nhận diện giọng nói tạm không khả dụng."
            return
        }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            recognitionRequest = req

            let inputNode = audioEngine.inputNode
            let fmt = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buffer, _ in
                req.append(buffer)
            }

            audioEngine.prepare()
            try audioEngine.start()
            isListening = true
            statusText = "Đang nghe lệnh: “Chụp đi” · “Cười lên” · “Một hai ba”"

            recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
                guard let self else { return }
                if let result {
                    let transcript = result.bestTranscription.formattedString.lowercased()
                    if self.triggerKeywords.contains(where: { transcript.hasSuffix($0) || transcript.contains($0) }) {
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            let now = Date()
                            if now.timeIntervalSince(self.lastTriggerDate) > 2.8 {
                                self.lastTriggerDate = now
                                self.onTriggerShutter?()
                                // Restart recognition buffer cleanly so old keyword doesn't re-trigger
                                self.beginAudioRecognition()
                            }
                        }
                    }
                }
                if error != nil {
                    Task { @MainActor [weak self] in
                        if self?.isListening == true {
                            self?.stopListening()
                        }
                    }
                }
            }
        } catch {
            statusText = "Không khởi động được micro giọng nói."
            stopListening()
        }
    }
}

// MARK: - #17 Disposable Film Roll Store (12 / 24 / 36 Shots Unrevealed Until Developed!)

enum DisposableFilmStock: String, CaseIterable, Identifiable, Codable {
    case kodakGold = "Kodak Gold 200"
    case fujiSuperia = "Fuji Superia 400"
    case cinestill800 = "Cinestill 800T"
    case ilfordBW = "Ilford HP5 Đen Trắng"

    var id: String { rawValue }

    var presetID: String {
        switch self {
        case .kodakGold: return "vintage_soul"
        case .fujiSuperia: return "fuji_mood"
        case .cinestill800: return "urban_night"
        case .ilfordBW: return "silver_film"
        }
    }

    var descriptionVN: String {
        switch self {
        case .kodakGold: return "Ánh vàng ấm hoài cổ, hạt phim mịn nắng chiều"
        case .fujiSuperia: return "Sắc xanh lục mát dịu, rất hợp đời thường & Nhật Bản"
        case .cinestill800: return "Quầng sáng đỏ Halation điện ảnh cho phố đêm"
        case .ilfordBW: return "Đen trắng bạc tương phản sâu cổ điển"
        }
    }
}

struct ActiveFilmRollState: Codable {
    var isActive: Bool = false
    var stock: DisposableFilmStock = .kodakGold
    var capacity: Int = 12
    var shotFileNames: [String] = []
}

@MainActor
final class DisposableFilmRollStore: ObservableObject {
    static let shared = DisposableFilmRollStore()

    @Published var roll: ActiveFilmRollState = ActiveFilmRollState() {
        didSet { saveState() }
    }

    private var rollDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("CamIDFilmRoll", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var stateURL: URL { rollDir.appendingPathComponent("roll_state.json") }

    private init() {
        if let data = try? Data(contentsOf: stateURL),
           let decoded = try? JSONDecoder().decode(ActiveFilmRollState.self, from: data) {
            roll = decoded
        }
    }

    private func saveState() {
        if let data = try? JSONEncoder().encode(roll) {
            try? data.write(to: stateURL, options: .atomic)
        }
    }

    func startNewRoll(stock: DisposableFilmStock, capacity: Int) {
        clearRollFiles()
        roll = ActiveFilmRollState(isActive: true, stock: stock, capacity: capacity, shotFileNames: [])
    }

    func recordUnrevealedShot(imageData: Data) -> Int {
        guard roll.isActive, roll.shotFileNames.count < roll.capacity else { return roll.shotFileNames.count }
        let name = "film_\(roll.shotFileNames.count + 1)_\(UUID().uuidString.prefix(5)).jpg"
        try? imageData.write(to: rollDir.appendingPathComponent(name), options: .atomic)
        roll.shotFileNames.append(name)
        return roll.shotFileNames.count
    }

    func developAllShots(photoLibrary: PhotoLibraryService) async -> (savedCount: Int, contactSheet: UIImage?) {
        let files = roll.shotFileNames
        let stock = roll.stock
        let dir = rollDir
        guard !files.isEmpty else { return (0, nil) }

        let baseFormula = PresetLibrary.builtInPresets.first(where: { $0.id == stock.presetID })?.formula ?? .identity

        let developedImages: [UIImage] = await Task.detached(priority: .userInitiated) {
            var outs: [UIImage] = []
            for (idx, file) in files.enumerated() {
                guard let data = try? Data(contentsOf: dir.appendingPathComponent(file)),
                      let ui = UIImage(data: data) else { continue }
                var f = baseFormula
                f.grain = max(f.grain, 0.36)
                if stock == .cinestill800 { f.halation = max(f.halation, 0.45) }
                if idx % 4 == 0 {
                    f.lightLeakStyle = .warmAmber
                    f.lightLeakIntensity = 0.24
                }
                let graded = ImageProcessingEngine.shared.render(sourceImage: ui, formula: f, transform: .identity, applyTransform: false)
                outs.append(graded)
            }
            return outs
        }.value

        var saved = 0
        for img in developedImages {
            if let data = img.jpegData(compressionQuality: 0.94) {
                if case .success = await photoLibrary.saveNewPhotoData(data) { saved += 1 }
            }
        }

        // Also build & save a Film Roll Contact Sheet!
        let sheet = renderFilmContactSheet(images: developedImages, stock: stock)
        if let sheet, let sheetData = sheet.jpegData(compressionQuality: 0.94) {
            _ = await photoLibrary.saveNewPhotoData(sheetData)
        }

        clearRollFiles()
        roll = ActiveFilmRollState()
        return (saved, sheet)
    }

    func discardRoll() {
        clearRollFiles()
        roll = ActiveFilmRollState()
    }

    private func clearRollFiles() {
        for fn in roll.shotFileNames {
            try? FileManager.default.removeItem(at: rollDir.appendingPathComponent(fn))
        }
    }

    private func renderFilmContactSheet(images: [UIImage], stock: DisposableFilmStock) -> UIImage? {
        guard !images.isEmpty else { return nil }
        let cols = min(4, max(2, images.count))
        let rows = Int(ceil(Double(images.count) / Double(cols)))
        let cellW: CGFloat = 340
        let cellH: CGFloat = 255
        let gap: CGFloat = 20
        let pad: CGFloat = 46
        let headerH: CGFloat = 95
        let canvasW = pad * 2 + CGFloat(cols) * cellW + CGFloat(max(0, cols - 1)) * gap
        let canvasH = headerH + pad + CGFloat(rows) * cellH + CGFloat(max(0, rows - 1)) * gap + pad

        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: canvasW, height: canvasH), format: fmt).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: canvasW, height: canvasH))

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 28, weight: .bold),
                .foregroundColor: UIColor(red: 0.96, green: 0.72, blue: 0.28, alpha: 1)
            ]
            "CAMID FILM LAB  ·  \(stock.rawValue.uppercased())  ·  \(images.count) EXP".draw(at: CGPoint(x: pad, y: 34), withAttributes: titleAttrs)

            let numAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .bold),
                .foregroundColor: UIColor(red: 0.96, green: 0.72, blue: 0.28, alpha: 0.9)
            ]

            for (i, img) in images.enumerated() {
                let r = i / cols, c = i % cols
                let rect = CGRect(x: pad + CGFloat(c) * (cellW + gap), y: headerH + CGFloat(r) * (cellH + gap), width: cellW, height: cellH)
                cg.saveGState()
                UIBezierPath(roundedRect: rect, cornerRadius: 6).addClip()
                let sc = max(rect.width / max(1, img.size.width), rect.height / max(1, img.size.height))
                let dw = img.size.width * sc, dh = img.size.height * sc
                img.draw(in: CGRect(x: rect.midX - dw / 2, y: rect.midY - dh / 2, width: dw, height: dh))
                cg.restoreGState()
                "\(i + 1)A".draw(at: CGPoint(x: rect.minX + 6, y: rect.minY + 6), withAttributes: numAttrs)
            }
        }
    }
}
