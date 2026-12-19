import Foundation
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import ImageIO
import UIKit

// MARK: - #42 Depth Refocus (f/1.4 -> f/16) & 3D Atmospheric Depth Fog

enum DepthFocusPlane: String, CaseIterable, Identifiable {
    case foreground = "Nét Chủ Thể (Gần)"
    case background = "Nét Hậu Cảnh (Xa)"
    var id: String { rawValue }
}

enum DepthRefocusAndFogService {
    /// Extracts real iPhone Portrait disparity depth map if present, otherwise uses Vision Subject Mask as normalized depth map (white = near subject, black = far background).
    static func extractDepthMapCI(for image: UIImage, rawData: Data?) -> (mask: CIImage, hasNativeDepth: Bool)? {
        let norm = ImageUtilities.normalizedOrientation(image)
        guard let cg = norm.cgImage else { return nil }
        let targetW = CGFloat(cg.width)
        let targetH = CGFloat(cg.height)

        // 1. Try real iPhone Portrait / LiDAR Auxiliary Disparity Depth Map
        if let rawData,
           let src = CGImageSourceCreateWithData(rawData as CFData, nil),
           let auxInfo = CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeDisparity) as? [AnyHashable: Any],
           let depthData = try? AVDepthData(fromDictionaryRepresentation: auxInfo) {
            let converted = depthData.converting(toDepthDataType: kCVPixelFormatType_DisparityFloat32)
            let depthCI = CIImage(cvPixelBuffer: converted.depthDataMap)
            let sx = targetW / max(1, depthCI.extent.width)
            let sy = targetH / max(1, depthCI.extent.height)
            let scaled = depthCI.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            return (scaled, true)
        }

        // 2. Fallback: Crisp Vision Instance Foreground Depth Mask (works on ANY photo!)
        if let visionMask = AISubjectMaskService.generateMaskCI(for: norm) {
            return (visionMask, false)
        }
        return nil
    }

    static func render(
        source: UIImage,
        rawData: Data?,
        focusPlane: DepthFocusPlane,
        fStop: Double,
        fog3DIntensity: Double,
        fogWarmth: Double
    ) -> (image: UIImage, usedNativeDepth: Bool)? {
        let norm = ImageUtilities.normalizedOrientation(source)
        guard let cg = norm.cgImage,
              let depthInfo = extractDepthMapCI(for: norm, rawData: rawData) else { return nil }
        let srcCI = CIImage(cgImage: cg)
        let extent = srcCI.extent
        let nearMask = depthInfo.mask.cropped(to: extent)

        // Compute bokeh blur radius inversely from f-stop (f/1.4 = strong 28px blur, f/16 = crisp 0px)
        let blurStrength = max(0.0, min(1.0, (16.0 - fStop) / 14.6))
        let blurRadius = Float(pow(blurStrength, 1.4) * 30.0)

        var working = srcCI

        // 1. Refocus Bokeh (Foreground sharp vs Background sharp!)
        if blurRadius > 0.6 {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = srcCI.clampedToExtent()
            blur.radius = blurRadius
            if let blurred = blur.outputImage?.cropped(to: extent) {
                let comp = CIFilter.blendWithMask()
                if focusPlane == .foreground {
                    comp.inputImage = srcCI        // where mask=white (near) -> sharp!
                    comp.backgroundImage = blurred // where mask=black (far) -> blurred!
                } else {
                    comp.inputImage = blurred      // where mask=white (near) -> blurred!
                    comp.backgroundImage = srcCI   // where mask=black (far) -> sharp!
                }
                comp.maskImage = nearMask
                if let out = comp.outputImage?.cropped(to: extent) { working = out }
            }
        }

        // 2. 3D Atmospheric Depth Fog (Distant background melts into dreamy misty Đà Lạt fog while near subject stays crisp!)
        if fog3DIntensity > 0.01 {
            let fogR = CGFloat(0.84 + fogWarmth * 0.14)
            let fogG = CGFloat(0.88 + fogWarmth * 0.06)
            let fogB = CGFloat(0.94 - fogWarmth * 0.14)
            let fogLayer = CIImage(color: CIColor(red: fogR, green: fogG, blue: fogB, alpha: CGFloat(fog3DIntensity * 0.88))).cropped(to: extent)

            let fogOver = CIFilter.sourceOverCompositing()
            fogOver.inputImage = fogLayer
            fogOver.backgroundImage = working
            if let foggedAll = fogOver.outputImage?.cropped(to: extent) {
                // Keep near subject clean, apply fog progressively to distant background!
                let comp = CIFilter.blendWithMask()
                comp.inputImage = working     // near subject stays crisp
                comp.backgroundImage = foggedAll // distant space gets atmospheric 3D fog
                comp.maskImage = nearMask
                if let out = comp.outputImage?.cropped(to: extent) { working = out }
            }
        }

        guard let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(working, from: extent) else { return nil }
        return (UIImage(cgImage: outCG, scale: 1.0, orientation: .up), depthInfo.hasNativeDepth)
    }
}

// MARK: - #47 E-Commerce Product Packshot Shadow Studio

enum PackshotBackdrop: String, CaseIterable, Identifiable {
    case shopeeWhite = "Trắng Shopee"
    case minimalCream = "Kem Tối Giản"
    case concreteGray = "Xám Xi Măng"
    case obsidianDark = "Đen Cao Cấp"
    case champagneGrad = "Vàng Champagne"

    var id: String { rawValue }

    var colors: (UIColor, UIColor) {
        switch self {
        case .shopeeWhite: return (.white, UIColor(white: 0.94, alpha: 1))
        case .minimalCream: return (UIColor(red: 0.97, green: 0.95, blue: 0.91, alpha: 1), UIColor(red: 0.91, green: 0.87, blue: 0.80, alpha: 1))
        case .concreteGray: return (UIColor(white: 0.84, alpha: 1), UIColor(white: 0.68, alpha: 1))
        case .obsidianDark: return (UIColor(red: 0.14, green: 0.15, blue: 0.18, alpha: 1), UIColor(red: 0.05, green: 0.055, blue: 0.07, alpha: 1))
        case .champagneGrad: return (UIColor(red: 0.95, green: 0.90, blue: 0.78, alpha: 1), UIColor(red: 0.82, green: 0.70, blue: 0.46, alpha: 1))
        }
    }
}

enum PackshotAspect: String, CaseIterable, Identifiable {
    case square11 = "Vuông 1:1"
    case portrait45 = "Dọc 4:5"
    var id: String { rawValue }
    var canvasSize: CGSize {
        switch self {
        case .square11: return CGSize(width: 1400, height: 1400)
        case .portrait45: return CGSize(width: 1200, height: 1500)
        }
    }
}

enum PackshotShadowService {
    static func createPackshot(
        source: UIImage,
        backdrop: PackshotBackdrop,
        aspect: PackshotAspect,
        shadowIntensity: Double,
        subjectScale: Double
    ) -> UIImage? {
        guard let cutout = AISubjectMaskService.renderCutout(source: source, mode: .transparentPNG) else { return nil }
        let trimmed = trimTransparentBounds(cutout) ?? cutout
        let canvas = aspect.canvasSize
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0; fmt.opaque = true

        return UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            let cg = ctx.cgContext
            // 1. Luxury Studio Radial/Vertical Backdrop
            let cols = [backdrop.colors.0.cgColor, backdrop.colors.1.cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: CGPoint(x: canvas.width / 2, y: 0), end: CGPoint(x: canvas.width / 2, y: canvas.height), options: [])
            }

            // 2. Fit Product cleanly centered
            let maxW = canvas.width * CGFloat(0.62 * subjectScale)
            let maxH = canvas.height * CGFloat(0.62 * subjectScale)
            let sc = min(maxW / max(1, trimmed.size.width), maxH / max(1, trimmed.size.height))
            let pw = trimmed.size.width * sc
            let ph = trimmed.size.height * sc
            let px = (canvas.width - pw) / 2
            let py = (canvas.height - ph) / 2 - canvas.height * 0.03
            let prodRect = CGRect(x: px, y: py, width: pw, height: ph)

            // 3. Soft Realistic Contact Shadow directly beneath product base
            if shadowIntensity > 0.02 {
                let shW = pw * 0.86
                let shH = max(24, pw * 0.14)
                let shCenter = CGPoint(x: prodRect.midX, y: prodRect.maxY - shH * 0.15)
                let shCols = [
                    UIColor.black.withAlphaComponent(CGFloat(0.46 * shadowIntensity)).cgColor,
                    UIColor.black.withAlphaComponent(0.0).cgColor
                ] as CFArray
                if let shGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shCols, locations: [0, 1]) {
                    cg.saveGState()
                    cg.translateBy(x: shCenter.x, y: shCenter.y)
                    cg.scaleBy(x: 1.0, y: shH / max(1, shW))
                    cg.drawRadialGradient(shGrad, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: shW / 2, options: [])
                    cg.restoreGState()
                }
            }

            // 4. Draw Crisp Cutout Product on Top
            trimmed.draw(in: prodRect)
        }
    }

    private static func trimTransparentBounds(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let w = cg.width, h = cg.height
        let step = max(1, min(w, h) / 240)
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        var minX = w, minY = h, maxX = 0, maxY = 0
        for y in stride(from: 0, to: h, by: step) {
            for x in stride(from: 0, to: w, by: step) {
                let alpha = buf[(y * w + x) * 4 + 3]
                if alpha > 24 {
                    if x < minX { minX = x }
                    if y < minY { minY = y }
                    if x > maxX { maxX = x }
                    if y > maxY { maxY = y }
                }
            }
        }
        guard maxX > minX + 10, maxY > minY + 10 else { return image }
        let pad = step * 2
        let rect = CGRect(
            x: max(0, minX - pad),
            y: max(0, minY - pad),
            width: min(w, maxX + pad) - max(0, minX - pad),
            height: min(h, maxY + pad) - max(0, minY - pad)
        )
        guard let cropped = cg.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: 1.0, orientation: .up)
    }
}

// MARK: - #49 Multi-Layer Typography Poster Renderer

enum PosterFontStyle: String, CaseIterable, Identifiable {
    case boldSans = "Hiện đại Đậm"
    case editorialSerif = "Tạp chí Serif"
    case typewriterMono = "Máy chữ Mono"
    case roundedSoft = "Tròn Trẻ Trung"

    var id: String { rawValue }

    func uiFont(size: CGFloat) -> UIFont {
        switch self {
        case .boldSans: return UIFont.systemFont(ofSize: size, weight: .black)
        case .editorialSerif: return UIFont(name: "Georgia-Bold", size: size) ?? UIFont.boldSystemFont(ofSize: size)
        case .typewriterMono: return UIFont.monospacedSystemFont(ofSize: size, weight: .bold)
        case .roundedSoft:
            let desc = UIFont.systemFont(ofSize: size, weight: .heavy).fontDescriptor.withDesign(.rounded)
            return desc.map { UIFont(descriptor: $0, size: size) } ?? UIFont.boldSystemFont(ofSize: size)
        }
    }
}

struct PosterTextLayer: Identifiable {
    let id = UUID()
    var text: String
    var fontStyle: PosterFontStyle = .boldSans
    var colorHex: String = "F5F5F5"
    var normalizedX: CGFloat = 0.5
    var normalizedY: CGFloat = 0.5
    var fontScale: CGFloat = 1.0
    var rotationDegrees: Double = 0.0
    var hasOutline: Bool = true
}

enum TypographyPosterRenderer {
    static func render(base: UIImage, layers: [PosterTextLayer]) -> UIImage {
        let norm = ImageUtilities.normalizedOrientation(base)
        let size = norm.size
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0; fmt.opaque = true

        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            let cg = ctx.cgContext
            norm.draw(in: CGRect(origin: .zero, size: size))

            for layer in layers where !layer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let fontSize = max(24, min(size.width, size.height) * 0.095 * layer.fontScale)
                let font = layer.fontStyle.uiFont(size: fontSize)
                let uiCol = uiColor(fromHex: layer.colorHex)

                var attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: uiCol
                ]
                if layer.hasOutline {
                    attrs[.strokeColor] = UIColor.black.withAlphaComponent(0.82)
                    attrs[.strokeWidth] = -3.5
                }
                let textSize = layer.text.size(withAttributes: attrs)
                let cx = layer.normalizedX * size.width
                let cy = layer.normalizedY * size.height

                cg.saveGState()
                cg.translateBy(x: cx, y: cy)
                cg.rotate(by: CGFloat(layer.rotationDegrees * .pi / 180.0))
                cg.setShadow(offset: CGSize(width: 0, height: 4), blur: 10, color: UIColor.black.withAlphaComponent(0.55).cgColor)
                layer.text.draw(at: CGPoint(x: -textSize.width / 2, y: -textSize.height / 2), withAttributes: attrs)
                cg.restoreGState()
            }
        }
    }

    static func uiColor(fromHex hex: String) -> UIColor {
        var val: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&val)
        return UIColor(
            red: CGFloat((val >> 16) & 0xFF) / 255.0,
            green: CGFloat((val >> 8) & 0xFF) / 255.0,
            blue: CGFloat(val & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

// MARK: - #45 Photo Voice Journal Store (Record & Play Real .m4a Voice Notes Linked to Photos)

struct VoicePhotoMemory: Identifiable, Codable {
    let id: UUID
    let title: String
    let date: Date
    let audioFileName: String
    let thumbFileName: String
    let durationSeconds: Double
}

@MainActor
final class PhotoVoiceJournalStore: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = PhotoVoiceJournalStore()

    @Published private(set) var memories: [VoicePhotoMemory] = []
    @Published private(set) var isRecording: Bool = false
    @Published private(set) var recordingSeconds: Double = 0
    @Published private(set) var playingMemoryID: UUID? = nil

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var recTimer: Timer?
    private var activeTempAudioName: String?

    private var dirURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let d = docs.appendingPathComponent("CamIDVoiceJournal", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    private var indexURL: URL { dirURL.appendingPathComponent("memories.json") }

    private override init() {
        super.init()
        loadIndex()
    }

    private func loadIndex() {
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder().decode([VoicePhotoMemory].self, from: data) {
            memories = decoded
        }
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(memories) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    func startRecording() {
        stopPlayback()
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                if granted { Task { @MainActor in self?.beginActualRecording() } }
            }
        } else if micStatus == .authorized {
            beginActualRecording()
        }
    }

    private func beginActualRecording() {
        do {
            let sess = AVAudioSession.sharedInstance()
            try sess.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try sess.setActive(true)
            let name = "voice_\(UUID().uuidString.prefix(8)).m4a"
            let url = dirURL.appendingPathComponent(name)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100.0,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            let rec = try AVAudioRecorder(url: url, settings: settings)
            rec.record()
            recorder = rec
            activeTempAudioName = name
            isRecording = true
            recordingSeconds = 0
            recTimer?.invalidate()
            recTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.recordingSeconds += 0.2
                    if (self?.recordingSeconds ?? 0) >= 60.0 {
                        // Auto-stop at 60s max
                        self?.recorder?.stop()
                    }
                }
            }
        } catch {}
    }

    func stopAndSaveRecording(title: String, photo: UIImage) {
        recTimer?.invalidate(); recTimer = nil
        recorder?.stop(); recorder = nil
        isRecording = false
        guard let audioName = activeTempAudioName else { return }
        activeTempAudioName = nil

        let thumbName = "thumb_\(UUID().uuidString.prefix(8)).jpg"
        let thumb = ImageUtilities.downscale(photo, maxDimension: 520)
        if let jpg = thumb.jpegData(compressionQuality: 0.85) {
            try? jpg.write(to: dirURL.appendingPathComponent(thumbName), options: .atomic)
        }

        let item = VoicePhotoMemory(
            id: UUID(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Kỷ niệm âm thanh CamID" : title,
            date: Date(),
            audioFileName: audioName,
            thumbFileName: thumbName,
            durationSeconds: max(0.5, recordingSeconds)
        )
        memories.insert(item, at: 0)
        saveIndex()
    }

    func thumbnail(for item: VoicePhotoMemory) -> UIImage? {
        guard let d = try? Data(contentsOf: dirURL.appendingPathComponent(item.thumbFileName)) else { return nil }
        return UIImage(data: d)
    }

    func togglePlay(_ item: VoicePhotoMemory) {
        if playingMemoryID == item.id {
            stopPlayback()
            return
        }
        stopPlayback()
        let url = dirURL.appendingPathComponent(item.audioFileName)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.play()
            player = p
            playingMemoryID = item.id
        } catch {}
    }

    func stopPlayback() {
        player?.stop(); player = nil
        playingMemoryID = nil
    }

    func delete(_ item: VoicePhotoMemory) {
        if playingMemoryID == item.id { stopPlayback() }
        try? FileManager.default.removeItem(at: dirURL.appendingPathComponent(item.audioFileName))
        try? FileManager.default.removeItem(at: dirURL.appendingPathComponent(item.thumbFileName))
        memories.removeAll { $0.id == item.id }
        saveIndex()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in self?.playingMemoryID = nil }
    }
}
