import Foundation
import CoreLocation

struct RGBHistogramData: Equatable {
    let red: [Double]   // 64 normalized bins 0...1
    let green: [Double]
    let blue: [Double]
    let luminance: [Double]

    static let empty = RGBHistogramData(
        red: Array(repeating: 0, count: 64),
        green: Array(repeating: 0, count: 64),
        blue: Array(repeating: 0, count: 64),
        luminance: Array(repeating: 0, count: 64)
    )
}

struct PhotoAnalysisReport {
    // Core file properties (only real measured data)
    let pixelWidth: Int
    let pixelHeight: Int
    let formatName: String
    let fileSizeBytes: Int64?

    // Real EXIF fields (nil when absent — never fabricated)
    let iso: Int?
    let shutterSpeedText: String?
    let apertureText: String?
    let focalLengthText: String?
    let deviceModel: String?
    let lensModel: String?
    let captureDate: Date?
    let colorProfile: String?

    // Real GPS coordinates (nil when absent or permission not granted)
    let latitude: Double?
    let longitude: Double?

    // Vision framework real computed insights
    let detectedFaceCount: Int
    let sceneLabels: [String]
    let averageBrightnessPercent: Int
    let contrastScoreText: String
    let hasDepthData: Bool

    // Histogram
    let histogram: RGBHistogramData

    var resolutionText: String {
        let mp = Double(pixelWidth * pixelHeight) / 1_000_000.0
        return "\(pixelWidth) × \(pixelHeight) (\(String(format: "%.1f", mp)) MP)"
    }
}
