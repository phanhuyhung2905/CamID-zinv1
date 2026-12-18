import Foundation
import ImageIO
import UIKit
import Vision
import UniformTypeIdentifiers

enum ImageAnalyzerService {
    /// Analyzes raw photo Data using ImageIO (real EXIF/TIFF/GPS only — never fabricated) and Vision framework.
    static func analyze(data: Data) async -> PhotoAnalysisReport {
        await Task.detached(priority: .userInitiated) {
            let source = CGImageSourceCreateWithData(data as CFData, nil)
            let props = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]

            let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
            let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
            let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any]

            let width = (props[kCGImagePropertyPixelWidth] as? Int) ?? 0
            let height = (props[kCGImagePropertyPixelHeight] as? Int) ?? 0
            let colorModel = props[kCGImagePropertyColorModel] as? String
            let profileName = props[kCGImagePropertyProfileName] as? String

            let formatUTI = source.flatMap { CGImageSourceGetType($0) as String? } ?? ""
            let formatName: String = {
                if formatUTI.contains("heic") || formatUTI.contains("heif") { return "HEIF / HEIC" }
                if formatUTI.contains("jpeg") || formatUTI.contains("jpg") { return "JPEG" }
                if formatUTI.contains("png") { return "PNG" }
                if formatUTI.contains("dng") || formatUTI.contains("raw") { return "RAW / DNG" }
                if let ut = UTType(formatUTI), let desc = ut.localizedDescription { return desc.uppercased() }
                return "Không xác định"
            }()

            // Real EXIF fields (nil if not present in file)
            let isoList = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int]
            let iso = isoList?.first

            let exposureTime = exif[kCGImagePropertyExifExposureTime] as? Double
            let shutterText: String? = exposureTime.map { sec in
                if sec >= 0.5 { return String(format: "%.1fs", sec) }
                let denom = max(1, Int((1.0 / max(0.00001, sec)).rounded()))
                return "1/\(denom)s"
            }

            let fNumber = exif[kCGImagePropertyExifFNumber] as? Double
            let apertureText = fNumber.map { String(format: "f/%.1f", $0) }

            let focal35 = exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? Double
            let focalRaw = exif[kCGImagePropertyExifFocalLength] as? Double
            let focalText: String? = {
                if let f35 = focal35, let fr = focalRaw {
                    return String(format: "%.1fmm (tương đương %.0fmm)", fr, f35)
                } else if let fr = focalRaw {
                    return String(format: "%.1fmm", fr)
                }
                return nil
            }()

            let make = tiff[kCGImagePropertyTIFFMake] as? String
            let model = tiff[kCGImagePropertyTIFFModel] as? String
            let deviceModel: String? = {
                switch (make, model) {
                case let (mk?, md?):
                    return md.lowercased().contains(mk.lowercased()) ? md : "\(mk) \(md)"
                case let (nil, md?): return md
                case let (mk?, nil): return mk
                default: return nil
                }
            }()
            let lensModel = exif[kCGImagePropertyExifLensModel] as? String

            let dateStr = (exif[kCGImagePropertyExifDateTimeOriginal] as? String) ?? (tiff[kCGImagePropertyTIFFDateTime] as? String)
            let captureDate: Date? = dateStr.flatMap { str in
                let fmt = DateFormatter()
                fmt.locale = Locale(identifier: "en_US_POSIX")
                fmt.dateFormat = "yyyy:MM:dd HH:mm:ss"
                return fmt.date(from: str)
            }

            // Real GPS if present in EXIF
            var lat: Double? = nil
            var lon: Double? = nil
            if let gps,
               let rawLat = gps[kCGImagePropertyGPSLatitude] as? Double,
               let rawLon = gps[kCGImagePropertyGPSLongitude] as? Double {
                let latRef = (gps[kCGImagePropertyGPSLatitudeRef] as? String) ?? "N"
                let lonRef = (gps[kCGImagePropertyGPSLongitudeRef] as? String) ?? "E"
                lat = (latRef == "S") ? -rawLat : rawLat
                lon = (lonRef == "W") ? -rawLon : rawLon
            }

            // Real Depth Map check
            var hasDepth = false
            if let source {
                if CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeDisparity) != nil ||
                   CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kCGImageAuxiliaryDataTypeDepth) != nil {
                    hasDepth = true
                }
            }

            // Downsample for fast Vision & RGB Histogram computation
            var faceCount = 0
            var sceneLabels: [String] = []
            var hist = RGBHistogramData.empty
            var avgBright = 50
            var contrastLabel = "Trung bình"

            if let smallUI = ImageUtilities.downsample(data: data, maxPixelSize: 512),
               let cgImage = smallUI.cgImage {
                let faceReq = VNDetectFaceRectanglesRequest()
                let classifyReq = VNClassifyImageRequest()
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                try? handler.perform([faceReq, classifyReq])

                faceCount = faceReq.results?.count ?? 0
                let topClassifications = (classifyReq.results ?? [])
                    .filter { $0.confidence >= 0.25 }
                    .prefix(4)
                    .map { translateVisionIdentifier($0.identifier) }
                sceneLabels = Array(topClassifications)

                let stats = computeHistogramAndTone(cgImage: cgImage)
                hist = stats.histogram
                avgBright = stats.avgBrightnessPercent
                contrastLabel = stats.contrastText
            }

            return PhotoAnalysisReport(
                pixelWidth: width,
                pixelHeight: height,
                formatName: formatName,
                fileSizeBytes: Int64(data.count),
                iso: iso,
                shutterSpeedText: shutterText,
                apertureText: apertureText,
                focalLengthText: focalText,
                deviceModel: deviceModel,
                lensModel: lensModel,
                captureDate: captureDate,
                colorProfile: profileName ?? colorModel,
                latitude: lat,
                longitude: lon,
                detectedFaceCount: faceCount,
                sceneLabels: sceneLabels,
                averageBrightnessPercent: avgBright,
                contrastScoreText: contrastLabel,
                hasDepthData: hasDepth,
                histogram: hist
            )
        }.value
    }

    private static func computeHistogramAndTone(cgImage: CGImage) -> (histogram: RGBHistogramData, avgBrightnessPercent: Int, contrastText: String) {
        let w = min(160, cgImage.width)
        let h = min(160, cgImage.height)
        guard w > 0, h > 0 else { return (.empty, 50, "Trung bình") }

        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (.empty, 50, "Trung bình")
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        var rBins = [Double](repeating: 0, count: 64)
        var gBins = [Double](repeating: 0, count: 64)
        var bBins = [Double](repeating: 0, count: 64)
        var lBins = [Double](repeating: 0, count: 64)

        var lumSum = 0.0
        var lumSqSum = 0.0
        let count = Double(w * h)

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i])
            let g = Int(pixels[i + 1])
            let b = Int(pixels[i + 2])
            let lum = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)

            rBins[min(63, r / 4)] += 1
            gBins[min(63, g / 4)] += 1
            bBins[min(63, b / 4)] += 1
            lBins[min(63, Int(lum) / 4)] += 1

            lumSum += lum
            lumSqSum += lum * lum
        }

        let maxBin = max(1.0, max(rBins.max() ?? 1, max(gBins.max() ?? 1, max(bBins.max() ?? 1, lBins.max() ?? 1))))
        let hist = RGBHistogramData(
            red: rBins.map { $0 / maxBin },
            green: gBins.map { $0 / maxBin },
            blue: bBins.map { $0 / maxBin },
            luminance: lBins.map { $0 / maxBin }
        )

        let mean = lumSum / count
        let stdDev = sqrt(max(0.0, lumSqSum / count - mean * mean))
        let avgPct = Int((mean / 255.0 * 100.0).rounded())
        let contrast: String
        if stdDev < 38 {
            contrast = "Dịu nhẹ (Tương phản thấp)"
        } else if stdDev < 68 {
            contrast = "Cân bằng hài hòa"
        } else {
            contrast = "Sắc nét (Tương phản cao)"
        }
        return (hist, avgPct, contrast)
    }

    private static func translateVisionIdentifier(_ id: String) -> String {
        let lower = id.lowercased()
        let map: [String: String] = [
            "portrait": "Chân dung", "person": "Con người", "people": "Con người",
            "sky": "Bầu trời", "cloud": "Mây", "sunset": "Hoàng hôn", "sunrise": "Bình minh",
            "outdoor": "Ngoài trời", "indoor": "Trong nhà", "architecture": "Kiến trúc",
            "building": "Công trình", "street": "Đường phố", "cityscape": "Đô thị",
            "landscape": "Phong cảnh", "nature": "Thiên nhiên", "tree": "Cây xanh",
            "forest": "Rừng cây", "flower": "Hoa lá", "plant": "Thực vật",
            "water": "Mặt nước", "ocean": "Biển cả", "beach": "Bãi biển",
            "mountain": "Núi non", "night": "Cảnh đêm", "food": "Ẩm thực",
            "coffee": "Cà phê", "animal": "Động vật", "cat": "Mèo", "dog": "Chó",
            "vehicle": "Phương tiện", "car": "Xe cộ", "text": "Văn bản"
        ]
        for (k, v) in map where lower.contains(k) {
            return v
        }
        return id.replacingOccurrences(of: "_", with: " ").capitalized
    }
}
