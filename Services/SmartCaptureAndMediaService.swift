import Foundation
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import Photos
import UIKit
import Vision

// MARK: - Pack 12: AI Smart Culling (Laplacian Sharpness + Vision Face Capture Quality)

enum SmartPhotoScoringService {
    /// Computes an objective 0..100 quality score combining Laplacian sharpness and Vision Face Capture Quality.
    static func scoreImage(_ image: UIImage) -> Int {
        let small = ImageUtilities.downscale(image, maxDimension: 320)
        guard let cg = small.cgImage else { return 50 }

        // 1. Laplacian variance sharpness score (0...1)
        let sharpnessScore = computeLaplacianSharpness(cgImage: cg)

        // 2. Vision Face Capture Quality (detects sharp eyes, open eyes, good face lighting)
        var faceQuality: Double? = nil
        let faceReq = VNDetectFaceCaptureQualityRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([faceReq])
        if let faces = faceReq.results, !faces.isEmpty {
            let quals = faces.compactMap { $0.faceCaptureQuality }.map { Double($0) }
            if !quals.isEmpty {
                faceQuality = quals.reduce(0, +) / Double(quals.count)
            }
        }

        let combined: Double
        if let fq = faceQuality {
            combined = sharpnessScore * 0.45 + fq * 0.55
        } else {
            combined = sharpnessScore
        }
        return max(10, min(99, Int((combined * 100.0).rounded())))
    }

    private static func computeLaplacianSharpness(cgImage: CGImage) -> Double {
        let w = min(160, cgImage.width)
        let h = min(160, cgImage.height)
        guard w > 4, h > 4 else { return 0.5 }
        var gray = [UInt8](repeating: 0, count: w * h)
        let cs = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &gray, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w, space: cs, bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return 0.5 }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        var sum = 0.0
        var sqSum = 0.0
        var count = 0.0
        for y in 1..<(h - 1) {
            let row = y * w
            for x in 1..<(w - 1) {
                let c = Int(gray[row + x])
                let lap = Double(
                    -4 * c
                    + Int(gray[row + x - 1])
                    + Int(gray[row + x + 1])
                    + Int(gray[row - w + x])
                    + Int(gray[row + w + x])
                )
                sum += lap
                sqSum += lap * lap
                count += 1
            }
        }
        let mean = sum / max(1, count)
        let variance = max(0, sqSum / max(1, count) - mean * mean)
        // Map typical sharp smartphone variance (100..2200) cleanly to 0.15..0.98
        return min(0.98, max(0.15, log10(max(10.0, variance)) / 3.45))
    }
}

// MARK: - Pack 11: Real 3-Frame HDR Exposure Fusion (-1.5 / 0 / +1.5 EV)

enum ExposureFusionHDR {
    /// Fuses 3 bracketed exposures (dark -1.5 EV, normal 0 EV, bright +1.5 EV) into a single high-dynamic-range image.
    static func merge(dark: UIImage, normal: UIImage, bright: UIImage) -> UIImage {
        let dNorm = ImageUtilities.normalizedOrientation(dark)
        let nNorm = ImageUtilities.normalizedOrientation(normal)
        let bNorm = ImageUtilities.normalizedOrientation(bright)
        guard let dCG = dNorm.cgImage, let nCG = nNorm.cgImage, let bCG = bNorm.cgImage else {
            return nNorm
        }

        let dCI = CIImage(cgImage: dCG)
        let nCI = CIImage(cgImage: nCG)
        let bCI = CIImage(cgImage: bCG)
        let extent = nCI.extent

        // 1. Highlight mask from normal image (bright areas pull crisp sky detail from -1.5 EV dark shot)
        let hiMaskF = CIFilter.colorMatrix()
        hiMaskF.inputImage = nCI
        hiMaskF.rVector = CIVector(x: 0.7, y: 0.7, z: 0.7, w: 0)
        hiMaskF.gVector = CIVector(x: 0.7, y: 0.7, z: 0.7, w: 0)
        hiMaskF.bVector = CIVector(x: 0.7, y: 0.7, z: 0.7, w: 0)
        hiMaskF.biasVector = CIVector(x: -1.2, y: -1.2, z: -1.2, w: 0)

        let hiBlur = CIFilter.gaussianBlur()
        hiBlur.inputImage = hiMaskF.outputImage?.clampedToExtent()
        hiBlur.radius = 18.0

        var fused = nCI
        if let hiMask = hiBlur.outputImage?.cropped(to: extent) {
            let blendHi = CIFilter.blendWithMask()
            blendHi.inputImage = dCI
            blendHi.backgroundImage = fused
            blendHi.maskImage = hiMask
            if let out = blendHi.outputImage?.cropped(to: extent) { fused = out }
        }

        // 2. Shadow mask from normal image (dark areas pull clean shadow detail from +1.5 EV bright shot)
        let shMaskF = CIFilter.colorMatrix()
        shMaskF.inputImage = nCI
        shMaskF.rVector = CIVector(x: -0.65, y: -0.65, z: -0.65, w: 0)
        shMaskF.gVector = CIVector(x: -0.65, y: -0.65, z: -0.65, w: 0)
        shMaskF.bVector = CIVector(x: -0.65, y: -0.65, z: -0.65, w: 0)
        shMaskF.biasVector = CIVector(x: 0.85, y: 0.85, z: 0.85, w: 0)

        let shBlur = CIFilter.gaussianBlur()
        shBlur.inputImage = shMaskF.outputImage?.clampedToExtent()
        shBlur.radius = 18.0

        if let shMask = shBlur.outputImage?.cropped(to: extent) {
            let blendSh = CIFilter.blendWithMask()
            blendSh.inputImage = bCI
            blendSh.backgroundImage = fused
            blendSh.maskImage = shMask
            if let out = blendSh.outputImage?.cropped(to: extent) { fused = out }
        }

        // Gentle local micro-contrast finish
        let unsharp = CIFilter.unsharpMask()
        unsharp.inputImage = fused
        unsharp.radius = 8.0
        unsharp.intensity = 0.22
        let finalCI = unsharp.outputImage?.cropped(to: extent) ?? fused

        guard let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(finalCI, from: extent) else {
            return nNorm
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }
}

// MARK: - Pack 11 & 12: Native AVAssetWriter for Time-Lapse & Boomerang Videos

enum MovieSequenceWriter {
    /// Writes a sequence of UIImages into a crisp H.264 `.mov` video and saves it directly to Photos.
    static func exportSequenceToPhotos(
        frames: [UIImage],
        fps: Int32,
        boomerang: Bool
    ) async -> Result<Void, Error> {
        guard !frames.isEmpty else {
            return .failure(NSError(domain: "CamID", code: 1, userInfo: [NSLocalizedDescriptionKey: "Không có khung hình nào để tạo video."]))
        }

        var sequence = frames
        if boomerang && frames.count >= 2 {
            let reversed = Array(frames.dropLast().dropFirst().reversed())
            let oneLoop = frames + reversed
            sequence = oneLoop + oneLoop // 2 smooth back-and-forth loops
        }

        let first = ImageUtilities.downscale(sequence[0], maxDimension: 1280)
        // H.264 requires even pixel dimensions
        let width = max(2, Int(first.size.width) & ~1)
        let height = max(2, Int(first.size.height) & ~1)

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CamID_\(boomerang ? "Boomerang" : "TimeLapse")_\(UUID().uuidString.prefix(6)).mov")
        try? FileManager.default.removeItem(at: outURL)

        do {
            let writer = try AVAssetWriter(outputURL: outURL, fileType: .mov)
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height
            ]
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            input.expectsMediaDataInRealTime = false

            let pbAttrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32ARGB),
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: pbAttrs)
            guard writer.canAdd(input) else {
                throw NSError(domain: "CamID", code: 2, userInfo: [NSLocalizedDescriptionKey: "Không thể cấu hình bộ ghi video."])
            }
            writer.add(input)
            writer.startWriting()
            writer.startSession(atSourceTime: .zero)

            let frameDuration = CMTime(value: 1, timescale: max(1, fps))

            for (idx, frameUI) in sequence.enumerated() {
                while !input.isReadyForMoreMediaData {
                    try await Task.sleep(nanoseconds: 10_000_000)
                }
                if let pb = makePixelBuffer(from: frameUI, width: width, height: height, pool: adaptor.pixelBufferPool) {
                    let pts = CMTimeMultiply(frameDuration, multiplier: Int32(idx))
                    adaptor.append(pb, withPresentationTime: pts)
                }
            }

            input.markAsFinished()
            await writer.finishWriting()

            guard writer.status == .completed else {
                throw writer.error ?? NSError(domain: "CamID", code: 3, userInfo: [NSLocalizedDescriptionKey: "Xuất video thất bại."])
            }

            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: outURL)
            }
            try? FileManager.default.removeItem(at: outURL)
            return .success(())
        } catch {
            try? FileManager.default.removeItem(at: outURL)
            return .failure(error)
        }
    }

    private static func makePixelBuffer(from image: UIImage, width: Int, height: Int, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var pbOut: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pbOut)
        } else {
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32ARGB, nil, &pbOut)
        }
        guard let pb = pbOut else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }

        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: base, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: cs,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
        ) else { return nil }

        let norm = ImageUtilities.normalizedOrientation(image)
        guard let cg = norm.cgImage else { return nil }

        // Aspect fill into exact video frame
        let scale = max(CGFloat(width) / CGFloat(cg.width), CGFloat(height) / CGFloat(cg.height))
        let dw = CGFloat(cg.width) * scale
        let dh = CGFloat(cg.height) * scale
        let drawRect = CGRect(x: (CGFloat(width) - dw) / 2, y: (CGFloat(height) - dh) / 2, width: dw, height: dh)
        ctx.draw(cg, in: drawRect)
        return pb
    }
}
