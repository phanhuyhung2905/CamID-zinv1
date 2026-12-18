import Foundation
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreVideo
import ImageIO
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

// MARK: - Handheld Multi-Frame Night Stack Pro (Vision Alignment + Noise Averaging)

enum NightStackProcessor {
    /// Aligns 4..8 handheld frames using VNTranslationalImageRegistrationRequest and averages them to crush low-light noise.
    static func merge(frames: [UIImage]) -> UIImage? {
        guard let first = frames.first else { return nil }
        let normFrames = frames.map { ImageUtilities.normalizedOrientation($0) }
        guard let baseCG = normFrames[0].cgImage else { return first }
        let baseCI = CIImage(cgImage: baseCG)
        let extent = baseCI.extent

        var accum = baseCI
        var count: Double = 1.0

        for idx in 1..<normFrames.count {
            guard let nextCG = normFrames[idx].cgImage else { continue }
            var alignedCI = CIImage(cgImage: nextCG)

            // Align slight handheld shake relative to anchor frame
            let regReq = VNTranslationalImageRegistrationRequest(targetedCGImage: baseCG, options: [:])
            let handler = VNImageRequestHandler(cgImage: nextCG, options: [:])
            try? handler.perform([regReq])
            if let obs = regReq.results?.first as? VNImageTranslationAlignmentObservation {
                alignedCI = alignedCI.transformed(by: obs.alignmentTransform)
            }

            let cropped = alignedCI.cropped(to: extent)
            count += 1.0
            let weight = CGFloat(1.0 / count)
            let alphaMat = CIFilter.colorMatrix()
            alphaMat.inputImage = cropped
            alphaMat.aVector = CIVector(x: 0, y: 0, z: 0, w: weight)
            if let weighted = alphaMat.outputImage {
                let comp = CIFilter.sourceOverCompositing()
                comp.inputImage = weighted
                comp.backgroundImage = accum
                if let out = comp.outputImage?.cropped(to: extent) {
                    accum = out
                }
            }
        }

        // Gentle shadow lift + micro-contrast for luminous, clean night shots
        let hs = CIFilter.highlightShadowAdjust()
        hs.inputImage = accum
        hs.shadowAmount = 0.45
        hs.highlightAmount = 0.90
        var finalCI = hs.outputImage?.cropped(to: extent) ?? accum

        let nr = CIFilter.noiseReduction()
        nr.inputImage = finalCI
        nr.noiseLevel = 0.015
        nr.sharpness = 0.55
        if let clean = nr.outputImage?.cropped(to: extent) { finalCI = clean }

        guard let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(finalCI, from: extent) else {
            return first
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }
}

// MARK: - Vision Document Scan & Perspective Flattening

enum DocumentScanProcessor {
    static func scanAndFlatten(_ image: UIImage) -> UIImage {
        let norm = ImageUtilities.normalizedOrientation(image)
        guard let cg = norm.cgImage else { return norm }
        let ci = CIImage(cgImage: cg)
        let extent = ci.extent

        let req = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])

        var resultCI = ci
        if let doc = req.results?.first {
            let tl = CGPoint(x: doc.topLeft.x * extent.width, y: doc.topLeft.y * extent.height)
            let tr = CGPoint(x: doc.topRight.x * extent.width, y: doc.topRight.y * extent.height)
            let bl = CGPoint(x: doc.bottomLeft.x * extent.width, y: doc.bottomLeft.y * extent.height)
            let br = CGPoint(x: doc.bottomRight.x * extent.width, y: doc.bottomRight.y * extent.height)

            let persp = CIFilter.perspectiveCorrection()
            persp.inputImage = ci
            persp.topLeft = tl
            persp.topRight = tr
            persp.bottomLeft = bl
            persp.bottomRight = br
            if let flat = persp.outputImage {
                resultCI = flat
            }
        }

        // Crisp paper contrast & readability boost
        let cc = CIFilter.colorControls()
        cc.inputImage = resultCI
        cc.contrast = 1.28
        cc.brightness = 0.06
        cc.saturation = 0.85
        if let boosted = cc.outputImage { resultCI = boosted }

        let sharp = CIFilter.sharpenLuminance()
        sharp.inputImage = resultCI
        sharp.sharpness = 0.75
        if let crisp = sharp.outputImage { resultCI = crisp }

        guard let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(resultCI, from: resultCI.extent) else {
            return norm
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }
}

// MARK: - Animated GIF & Multi-Step Action Sequence Exporter

enum GIFAndActionExporter {
    /// Creates a real animated GIF file from burst frames and saves directly into iPhone Photos!
    static func exportGIFToPhotos(frames: [UIImage], fps: Double = 8.0) async -> Result<Void, Error> {
        guard frames.count >= 2 else {
            return .failure(NSError(domain: "CamID", code: 10, userInfo: [NSLocalizedDescriptionKey: "Cần ít nhất 2 ảnh để tạo ảnh động GIF."]))
        }

        let gifData: Data? = await Task.detached(priority: .userInitiated) {
            let data = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(data, "com.compuserve.gif" as CFString, frames.count, nil) else {
                return nil
            }
            let fileProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
            ]
            CGImageDestinationSetProperties(dest, fileProps as CFDictionary)

            let delay = max(0.05, 1.0 / max(1.0, fps))
            let frameProps: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]
            ]

            for f in frames {
                let small = ImageUtilities.downscale(f, maxDimension: 720)
                if let cg = small.cgImage {
                    CGImageDestinationAddImage(dest, cg, frameProps as CFDictionary)
                }
            }
            guard CGImageDestinationFinalize(dest) else { return nil }
            return data as Data
        }.value

        guard let gifData else {
            return .failure(NSError(domain: "CamID", code: 11, userInfo: [NSLocalizedDescriptionKey: "Không thể đóng gói tệp ảnh động GIF."]))
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let req = PHAssetCreationRequest.forAsset()
                let opts = PHAssetResourceCreationOptions()
                opts.uniformTypeIdentifier = "com.compuserve.gif"
                req.addResource(with: .photo, data: gifData, options: opts)
            }
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    /// Blends multiple stages of a moving subject across a burst sequence into 1 dramatic Action Sequence photo!
    static func synthesizeActionSequence(frames: [UIImage]) -> UIImage? {
        guard frames.count >= 2 else { return frames.first }
        // Sample up to 6 evenly spaced motion stages
        let step = max(1, frames.count / 6)
        var picked: [UIImage] = []
        var i = 0
        while i < frames.count && picked.count < 6 {
            picked.append(ImageUtilities.downscale(ImageUtilities.normalizedOrientation(frames[i]), maxDimension: 1600))
            i += step
        }
        guard let baseCG = picked[0].cgImage else { return frames.first }
        let baseCI = CIImage(cgImage: baseCG)
        let extent = baseCI.extent
        var composite = baseCI

        for idx in 1..<picked.count {
            guard let nextCG = picked[idx].cgImage else { continue }
            let nextCI = CIImage(cgImage: nextCG).cropped(to: extent)

            // Compute pixel difference against base frame so only the moving subject is composited cleanly!
            let diff = CIFilter.differenceBlendMode()
            diff.inputImage = nextCI
            diff.backgroundImage = baseCI
            guard let diffOut = diff.outputImage else { continue }

            // Boost motion mask & threshold
            let maskMat = CIFilter.colorMatrix()
            maskMat.inputImage = diffOut
            maskMat.rVector = CIVector(x: 4.5, y: 4.5, z: 4.5, w: 0)
            maskMat.gVector = CIVector(x: 4.5, y: 4.5, z: 4.5, w: 0)
            maskMat.bVector = CIVector(x: 4.5, y: 4.5, z: 4.5, w: 0)
            maskMat.biasVector = CIVector(x: -0.55, y: -0.55, z: -0.55, w: 0)

            let smooth = CIFilter.gaussianBlur()
            smooth.inputImage = maskMat.outputImage?.clampedToExtent()
            smooth.radius = 4.0

            if let motionMask = smooth.outputImage?.cropped(to: extent) {
                let blend = CIFilter.blendWithMask()
                blend.inputImage = nextCI
                blend.backgroundImage = composite
                blend.maskImage = motionMask
                if let out = blend.outputImage?.cropped(to: extent) {
                    composite = out
                }
            }
        }

        guard let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(composite, from: extent) else {
            return picked[0]
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }
}
