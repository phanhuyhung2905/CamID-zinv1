import UIKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers

enum ExportImageFormat: String, CaseIterable, Identifiable, Codable {
    case jpeg = "JPEG"
    case heif = "HEIF"
    case png = "PNG"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .jpeg: return "JPEG (Tương thích cao)"
        case .heif: return "HEIF (Dung lượng tối ưu)"
        case .png: return "PNG (Không nén mất dữ liệu)"
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .heif: return "heic"
        case .png: return "png"
        }
    }
}

enum ImageUtilities {
    /// Normalizes UIImage orientation to `.up` safely without bloating memory.
    static func normalizedOrientation(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up { return image }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    /// Downscales an image cleanly for smooth real-time editor previews & preset thumbnails.
    static func downscale(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let w = image.size.width * image.scale
        let h = image.size.height * image.scale
        let longest = max(w, h)
        guard longest > maxDimension, longest > 0 else {
            return normalizedOrientation(image)
        }
        let ratio = maxDimension / longest
        let targetSize = CGSize(width: max(1, (w * ratio).rounded()), height: max(1, (h * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    /// Decodes a memory-efficient UIImage directly from raw image Data using CGImageSource subsampling.
    static func downsample(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixelSize)
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cgImage)
    }

    /// Encodes a UIImage into Data using the selected format and quality (0.5...1.0).
    /// When `stripPrivacyMetadata` is true, guarantees zero GPS/EXIF metadata in the exported file.
    static func encode(
        _ image: UIImage,
        format: ExportImageFormat,
        quality: Double,
        stripPrivacyMetadata: Bool = false,
        sourceDataForEXIF: Data? = nil
    ) -> Data? {
        let clampedQ = max(0.5, min(1.0, quality))
        guard let cgImage = image.cgImage else {
            return format == .png ? image.pngData() : image.jpegData(compressionQuality: clampedQ)
        }

        let uti: CFString
        switch format {
        case .jpeg: uti = UTType.jpeg.identifier as CFString
        case .heif: uti = UTType.heic.identifier as CFString
        case .png: uti = UTType.png.identifier as CFString
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, uti, 1, nil) else {
            return image.jpegData(compressionQuality: clampedQ)
        }

        var props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: clampedQ
        ]

        if !stripPrivacyMetadata,
           let raw = sourceDataForEXIF,
           let src = CGImageSourceCreateWithData(raw as CFData, nil),
           let origProps = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            if let exif = origProps[kCGImagePropertyExifDictionary] {
                props[kCGImagePropertyExifDictionary] = exif
            }
            if let tiff = origProps[kCGImagePropertyTIFFDictionary] {
                props[kCGImagePropertyTIFFDictionary] = tiff
            }
            if let gps = origProps[kCGImagePropertyGPSDictionary] {
                props[kCGImagePropertyGPSDictionary] = gps
            }
        }

        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        if CGImageDestinationFinalize(dest) {
            return mutableData as Data
        }
        return image.jpegData(compressionQuality: clampedQ)
    }

    static func formattedFileSize(_ bytes: Int64) -> String {
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        return fmt.string(fromByteCount: bytes)
    }
}
