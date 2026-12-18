import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Transferable .cube LUT File

struct ExportedCubeLUTFile: Transferable, Sendable {
    let data: Data
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { item in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(item.fileName)
            try item.data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

// MARK: - AI Auto-Match Preset Recommendation

struct AIPresetSuggestion: Identifiable {
    let id: String
    let preset: ColorPreset
    let reasonVN: String
}

enum AIAutoMatchService {
    /// Uses Vision (face detection + scene classification + brightness analysis) fully offline on-device
    /// to recommend the top 3 matching CamID presets for the loaded photo.
    static func recommendPresets(for image: UIImage) async -> (sceneSummaryVN: String, suggestions: [AIPresetSuggestion]) {
        await Task.detached(priority: .userInitiated) {
            let small = ImageUtilities.downscale(image, maxDimension: 384)
            guard let cg = small.cgImage else {
                return ("Ảnh tổng quát", fallbackSuggestions())
            }

            let faceReq = VNDetectFaceRectanglesRequest()
            let classifyReq = VNClassifyImageRequest()
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([faceReq, classifyReq])

            let faces = faceReq.results?.count ?? 0
            let labels = (classifyReq.results ?? [])
                .filter { $0.confidence >= 0.22 }
                .prefix(8)
                .map { $0.identifier.lowercased() }
            let joined = labels.joined(separator: " ")

            // Measure average brightness
            let avgLum = averageLuminance(cgImage: cg)

            var picks: [(id: String, reason: String)] = []
            var summary = "Cảnh đời thường cân bằng"

            if faces > 0 || joined.contains("portrait") || joined.contains("person") {
                summary = avgLum < 0.38 ? "Chân dung ánh sáng trầm" : "Ảnh chân dung & khuôn mặt"
                picks = [
                    ("portrait_pro", "Cân bằng khối sáng khuôn mặt và giữ màu da tự nhiên"),
                    ("seoul_soft", "Làm sáng mịn làn da phong cách Hàn Quốc dịu nhẹ"),
                    (avgLum < 0.38 ? "warm_portrait" : "soft_skin", avgLum < 0.38 ? "Tăng độ ấm cảm xúc cho chân dung thiếu sáng" : "Làm dịu độ gắt làn da rạng rỡ")
                ]
            } else if avgLum < 0.30 || joined.contains("night") {
                summary = "Cảnh đêm & ánh đèn đô thị"
                picks = [
                    ("urban_night", "Giữ bầu trời tối sạch và làm nổi bật ánh đèn phố"),
                    ("movie_night", "Tông điện ảnh ban đêm sâu lắng"),
                    ("neon_night", "Đẩy ánh đèn neon rực rỡ sắc nét")
                ]
            } else if joined.contains("sunset") || joined.contains("sunrise") {
                summary = "Hoàng hôn / Giờ vàng rực rỡ"
                picks = [
                    ("golden_hour", "Tôn ánh nắng mật ong lan tỏa ấm áp"),
                    ("sunset_glow", "Nổi bật dải mây cam đỏ và tím hoàng hôn"),
                    ("golden_luxury", "Tông vàng champagne sang trọng độc quyền CamID")
                ]
            } else if joined.contains("ocean") || joined.contains("beach") || joined.contains("water") || joined.contains("sky") {
                summary = "Biển cả & Bầu trời rộng mở"
                picks = [
                    ("ocean_blue", "Tách lớp xanh ngọc bích và mây trời trong vắt"),
                    ("fresh_day", "Tăng sự tươi mát sáng trong cho ảnh ngoài trời"),
                    ("tokyo_film", "Sắc xanh cyan phim Nhật hiện đại")
                ]
            } else if joined.contains("forest") || joined.contains("tree") || joined.contains("nature") || joined.contains("mountain") || joined.contains("plant") {
                summary = "Thiên nhiên & Phong cảnh xanh"
                picks = [
                    ("green_forest", "Tăng chiều sâu tán lá và sức sống rừng xanh"),
                    ("fuji_mood", "Sắc xanh lục cổ điển chuẩn máy phim Nhật"),
                    ("mountain_air", "Tăng độ trong trẻo và chi tiết dãy núi")
                ]
            } else if joined.contains("street") || joined.contains("building") || joined.contains("architecture") || joined.contains("city") {
                summary = "Đường phố & Kiến trúc đô thị"
                picks = [
                    ("street_pro", "Tương phản cao nổi bật hình khối và kết cấu đường phố"),
                    ("teal_orange", "Phối màu xanh cổ vịt – cam đậm chất điện ảnh"),
                    ("classic_noir", "Đen trắng Noir nghệ thuật giàu chiều sâu")
                ]
            } else if joined.contains("coffee") || joined.contains("food") || joined.contains("indoor") {
                summary = "Không gian trong nhà / Quán cà phê"
                picks = [
                    ("classic_brown", "Tông nâu trầm ấm sang trọng hợp gỗ & cà phê"),
                    ("vintage_soul", "Sắc phim hoài cổ ấm áp đầy cảm xúc"),
                    ("milky_white", "Sắc trắng sữa kem mịn nhẹ nhàng")
                ]
            } else {
                summary = avgLum > 0.62 ? "Ánh sáng ban ngày tươi sáng" : "Khung hình cân bằng đa dụng"
                picks = [
                    ("cinema_pro", "Tông điện ảnh đa dụng cân bằng sáng tối hoàn hảo"),
                    ("pure_light", "Trong trẻo sạch sẽ giữ nguyên độ trung thực màu"),
                    ("analog_film", "Chất phim Kodak ấm mịn tự nhiên")
                ]
            }

            let mapped = picks.compactMap { pick -> AIPresetSuggestion? in
                guard let preset = PresetLibrary.builtInPresets.first(where: { $0.id == pick.id }) else { return nil }
                return AIPresetSuggestion(id: preset.id, preset: preset, reasonVN: pick.reason)
            }
            return (summary, mapped.isEmpty ? fallbackSuggestions() : mapped)
        }.value
    }

    private static func fallbackSuggestions() -> [AIPresetSuggestion] {
        ["cinema_pro", "pure_light", "tokyo_film"].compactMap { id in
            guard let p = PresetLibrary.builtInPresets.first(where: { $0.id == id }) else { return nil }
            return AIPresetSuggestion(id: p.id, preset: p, reasonVN: p.descriptionVN)
        }
    }

    private static func averageLuminance(cgImage: CGImage) -> Double {
        let w = 48, h = 48
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return 0.5 }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            sum += 0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2])
        }
        return (sum / Double(w * h)) / 255.0
    }
}

// MARK: - .cube 3D LUT Parser / Exporter & QR Recipe Share Service

enum LUTAndQRService {
    /// Parses an Adobe / DaVinci Resolve standard `.cube` 3D LUT file into Core Image RGBA Float32 cubeData.
    static func parseCubeFile(from url: URL) throws -> LoadedCustomLUT {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let text = try String(contentsOf: url, encoding: .utf8)
        var title = url.deletingPathExtension().lastPathComponent
        var size = 0
        var floats: [Float] = []

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.uppercased().hasPrefix("TITLE") {
                let cleaned = line.dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: " \""))
                if !cleaned.isEmpty { title = String(cleaned) }
                continue
            }
            if line.uppercased().hasPrefix("LUT_3D_SIZE") {
                let parts = line.split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 2, let dim = Int(parts[1]) {
                    size = dim
                    floats.reserveCapacity(dim * dim * dim * 4)
                }
                continue
            }
            if line.uppercased().hasPrefix("DOMAIN_") { continue }

            let comps = line.split(whereSeparator: { $0.isWhitespace })
            if comps.count >= 3,
               let r = Float(comps[0]),
               let g = Float(comps[1]),
               let b = Float(comps[2]) {
                floats.append(min(max(r, 0), 1))
                floats.append(min(max(g, 0), 1))
                floats.append(min(max(b, 0), 1))
                floats.append(1.0)
            }
        }

        guard size >= 2, size <= 65, floats.count == size * size * size * 4 else {
            throw NSError(domain: "CamID.LUT", code: 1, userInfo: [NSLocalizedDescriptionKey: "Tệp .cube không đúng định dạng 3D LUT chuẩn (kích thước 17–64)."])
        }

        let data = floats.withUnsafeBufferPointer { Data(buffer: $0) }
        return LoadedCustomLUT(name: title, dimension: size, cubeData: data)
    }

    /// Exports any CamID ColorFormula into a standard 17×17×17 `.cube` file usable in DaVinci Resolve / Premiere / Lightroom.
    static func exportFormulaAsCube(formula: ColorFormula, name: String) -> ExportedCubeLUTFile {
        let dim = 17
        // Build a synthetic identity lattice image (17*17 wide x 17 tall), grade it through ImageProcessingEngine, and read back exact RGB!
        let width = dim * dim
        let height = dim
        var srcBytes = [UInt8](repeating: 255, count: width * height * 4)

        for b in 0..<dim {
            for g in 0..<dim {
                for r in 0..<dim {
                    let x = b * dim + r
                    let y = g
                    let idx = (y * width + x) * 4
                    srcBytes[idx] = UInt8((Double(r) / Double(dim - 1) * 255.0).rounded())
                    srcBytes[idx + 1] = UInt8((Double(g) / Double(dim - 1) * 255.0).rounded())
                    srcBytes[idx + 2] = UInt8((Double(b) / Double(dim - 1) * 255.0).rounded())
                    srcBytes[idx + 3] = 255
                }
            }
        }

        var lines: [String] = [
            "# Created by CamID - Nhiep anh trong tam tay",
            "TITLE \"\(name)\"",
            "LUT_3D_SIZE \(dim)",
            "DOMAIN_MIN 0.0 0.0 0.0",
            "DOMAIN_MAX 1.0 1.0 1.0"
        ]

        // Render lattice through engine (without grain/blur/vignette/masking for pure color LUT!)
        var lutOnlyFormula = formula
        lutOnlyFormula.grain = 0
        lutOnlyFormula.filmDust = 0
        lutOnlyFormula.vignette = 0
        lutOnlyFormula.softBlur = 0
        lutOnlyFormula.backgroundBlur = 0
        lutOnlyFormula.halation = 0
        lutOnlyFormula.lightLeakStyle = .none
        lutOnlyFormula.sharpness = 0
        lutOnlyFormula.clarity = 0
        lutOnlyFormula.masking = .identity

        let cs = CGColorSpaceCreateDeviceRGB()
        if let provider = CGDataProvider(data: Data(srcBytes) as CFData),
           let cgSrc = CGImage(
               width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
               bytesPerRow: width * 4, space: cs,
               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
           ) {
            let gradedUI = ImageProcessingEngine.shared.render(
                sourceImage: UIImage(cgImage: cgSrc),
                formula: lutOnlyFormula,
                transform: .identity,
                applyTransform: false
            )
            if let outCG = gradedUI.cgImage {
                var outBytes = [UInt8](repeating: 0, count: width * height * 4)
                if let ctx = CGContext(
                    data: &outBytes, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    ctx.draw(outCG, in: CGRect(x: 0, y: 0, width: width, height: height))
                    for b in 0..<dim {
                        for g in 0..<dim {
                            for r in 0..<dim {
                                let x = b * dim + r
                                let y = g
                                let idx = (y * width + x) * 4
                                let rf = Double(outBytes[idx]) / 255.0
                                let gf = Double(outBytes[idx + 1]) / 255.0
                                let bf = Double(outBytes[idx + 2]) / 255.0
                                lines.append(String(format: "%.5f %.5f %.5f", rf, gf, bf))
                            }
                        }
                    }
                }
            }
        }

        let safeName = name.replacingOccurrences(of: " ", with: "_")
        let payload = lines.joined(separator: "\n").data(using: .utf8) ?? Data()
        return ExportedCubeLUTFile(data: payload, fileName: "CamID_\(safeName).cube")
    }

    // MARK: - QR Code Recipe Share & Decode

    struct SharedQRRecipePayload: Codable {
        let v: Int
        let name: String
        let presetID: String?
        let intensity: Double
        let formula: ColorFormula
    }

    static func generateQRCodeImage(for recipe: EditRecipeState, name: String) -> UIImage? {
        let payload = SharedQRRecipePayload(
            v: 1,
            name: name,
            presetID: recipe.selectedPresetID,
            intensity: recipe.presetIntensity,
            formula: recipe.manualFormula
        )
        guard let jsonData = try? JSONEncoder().encode(payload) else { return nil }
        let encodedStr = "CAMID1:" + jsonData.base64EncodedString()
        guard let strData = encodedStr.data(using: .utf8) else { return nil }

        let filter = CIFilter.qrCodeGenerator()
        filter.message = strData
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }

        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let ctx = CIContext()
        guard let cg = ctx.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    static func decodeQRPayload(from rawString: String) -> SharedQRRecipePayload? {
        guard rawString.hasPrefix("CAMID1:") else { return nil }
        let b64 = String(rawString.dropFirst(7))
        guard let data = Data(base64Encoded: b64) else { return nil }
        return try? JSONDecoder().decode(SharedQRRecipePayload.self, from: data)
    }

    static func scanQRCodeFromImage(_ image: UIImage) -> SharedQRRecipePayload? {
        guard let cg = image.cgImage else { return nil }
        let req = VNDetectBarcodesRequest()
        req.symbologies = [.qr]
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        for obs in req.results ?? [] {
            if let str = obs.payloadStringValue, let decoded = decodeQRPayload(from: str) {
                return decoded
            }
        }
        return nil
    }
}
