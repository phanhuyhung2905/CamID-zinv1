import Foundation
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Photos
import UIKit
import Vision

// MARK: - #19 AI Relight 3D Studio (Directional Virtual Lighting on Vision Subject Mask)

enum AIRelightStyle: String, CaseIterable, Identifiable {
    case goldenSun = "Nắng Vàng Cạnh"
    case neonCyber = "Neon Xanh-Hồng"
    case stageSpot = "Spotlight Sân Khấu"
    case softStudioKey = "Đèn Key Studio"

    var id: String { rawValue }
}

enum AIRelightService {
    static func apply(to source: UIImage, style: AIRelightStyle, intensity: Double, lightX: Double) -> UIImage? {
        let norm = ImageUtilities.normalizedOrientation(source)
        guard let cg = norm.cgImage else { return nil }
        let srcCI = CIImage(cgImage: cg)
        let extent = srcCI.extent
        let maskCI = AISubjectMaskService.generateMaskCI(for: norm)
        let amt = CGFloat(max(0.05, min(1.0, intensity)))
        let lx = extent.minX + CGFloat(lightX) * extent.width

        // Build directional virtual light layer
        let lightLayer: CIImage
        switch style {
        case .goldenSun:
            let g = CIFilter.radialGradient()
            g.center = CGPoint(x: lx, y: extent.maxY * 0.72)
            g.radius0 = Float(min(extent.width, extent.height) * 0.08)
            g.radius1 = Float(max(extent.width, extent.height) * 0.75)
            g.color0 = CIColor(red: 1.0, green: 0.78, blue: 0.36, alpha: 0.78 * amt)
            g.color1 = CIColor(red: 0.95, green: 0.45, blue: 0.12, alpha: 0.0)
            lightLayer = g.outputImage?.cropped(to: extent) ?? srcCI
        case .neonCyber:
            let leftG = CIFilter.linearGradient()
            leftG.point0 = CGPoint(x: extent.minX, y: extent.midY)
            leftG.point1 = CGPoint(x: extent.midX, y: extent.midY)
            leftG.color0 = CIColor(red: 0.12, green: 0.85, blue: 1.0, alpha: 0.65 * amt)
            leftG.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)

            let rightG = CIFilter.linearGradient()
            rightG.point0 = CGPoint(x: extent.maxX, y: extent.midY)
            rightG.point1 = CGPoint(x: extent.midX, y: extent.midY)
            rightG.color0 = CIColor(red: 1.0, green: 0.18, blue: 0.65, alpha: 0.65 * amt)
            rightG.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)

            let add = CIFilter.additionCompositing()
            add.inputImage = leftG.outputImage?.cropped(to: extent)
            add.backgroundImage = rightG.outputImage?.cropped(to: extent)
            lightLayer = add.outputImage?.cropped(to: extent) ?? srcCI
        case .stageSpot:
            let g = CIFilter.radialGradient()
            g.center = CGPoint(x: lx, y: extent.maxY * 0.65)
            g.radius0 = Float(min(extent.width, extent.height) * 0.12)
            g.radius1 = Float(max(extent.width, extent.height) * 0.62)
            g.color0 = CIColor(red: 1.0, green: 0.96, blue: 0.88, alpha: 0.55 * amt)
            g.color1 = CIColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)
            lightLayer = g.outputImage?.cropped(to: extent) ?? srcCI
        case .softStudioKey:
            let g = CIFilter.radialGradient()
            g.center = CGPoint(x: lx, y: extent.maxY * 0.68)
            g.radius0 = Float(min(extent.width, extent.height) * 0.18)
            g.radius1 = Float(max(extent.width, extent.height) * 0.85)
            g.color0 = CIColor(red: 1.0, green: 0.94, blue: 0.86, alpha: 0.48 * amt)
            g.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            lightLayer = g.outputImage?.cropped(to: extent) ?? srcCI
        }

        let screen = CIFilter.screenBlendMode()
        screen.inputImage = lightLayer
        screen.backgroundImage = srcCI
        let litSubject = screen.outputImage?.cropped(to: extent) ?? srcCI

        // Dim background slightly for dramatic studio separation when mask is available
        var bgCI = srcCI
        if style == .stageSpot || style == .neonCyber {
            let dim = CIFilter.exposureAdjust()
            dim.inputImage = srcCI
            dim.ev = Float(-0.75 * Double(amt))
            if let d = dim.outputImage { bgCI = d }
        }

        let finalCI: CIImage
        if let maskCI {
            let comp = CIFilter.blendWithMask()
            comp.inputImage = litSubject
            comp.backgroundImage = bgCI
            comp.maskImage = maskCI.cropped(to: extent)
            finalCI = comp.outputImage?.cropped(to: extent) ?? litSubject
        } else {
            finalCI = litSubject
        }

        guard let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(finalCI, from: extent) else { return norm }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }
}

// MARK: - #39 3D Parallax Hologram Layers & 3D Video Exporter

enum Parallax3DService {
    /// Splits a photo into a softly depth-separated background + crisp foreground PNG subject layer!
    static func prepareLayers(from source: UIImage) -> (background: UIImage, foreground: UIImage)? {
        let small = ImageUtilities.downscale(ImageUtilities.normalizedOrientation(source), maxDimension: 1200)
        guard let cg = small.cgImage, let maskCI = AISubjectMaskService.generateMaskCI(for: small) else { return nil }
        let srcCI = CIImage(cgImage: cg)
        let extent = srcCI.extent

        // Foreground transparent cutout
        let clear = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: extent)
        let fgBlend = CIFilter.blendWithMask()
        fgBlend.inputImage = srcCI
        fgBlend.backgroundImage = clear
        fgBlend.maskImage = maskCI.cropped(to: extent)

        // Background softly blurred behind subject to minimize edge halo when shifting in 3D
        let bgBlur = CIFilter.gaussianBlur()
        bgBlur.inputImage = srcCI.clampedToExtent()
        bgBlur.radius = 6.5

        guard let fgOut = fgBlend.outputImage?.cropped(to: extent),
              let fgCG = ImageProcessingEngine.shared.ciContext.createCGImage(fgOut, from: extent),
              let bgOut = bgBlur.outputImage?.cropped(to: extent),
              let bgCG = ImageProcessingEngine.shared.ciContext.createCGImage(bgOut, from: extent) else {
            return nil
        }
        return (UIImage(cgImage: bgCG, scale: 1.0, orientation: .up), UIImage(cgImage: fgCG, scale: 1.0, orientation: .up))
    }

    /// Renders a smooth 3-second looping 3D Parallax motion video (.mov) and saves it to Photos!
    static func exportParallaxVideoToPhotos(background: UIImage, foreground: UIImage) async -> Result<Void, Error> {
        let frames: [UIImage] = await Task.detached(priority: .userInitiated) {
            let outW: CGFloat = 960
            let aspect = max(0.56, min(1.78, background.size.height / max(1, background.size.width)))
            let outH = CGFloat(Int(outW * aspect) & ~1)
            let canvasSize = CGSize(width: outW, height: outH)
            let fmt = UIGraphicsImageRendererFormat.default()
            fmt.scale = 1.0
            fmt.opaque = true

            var seq: [UIImage] = []
            let totalFrames = 60
            for i in 0..<totalFrames {
                let angle = Double(i) / Double(totalFrames) * 2.0 * .pi
                let dx = CGFloat(sin(angle))
                let dy = CGFloat(cos(angle)) * 0.45

                let frame = UIGraphicsImageRenderer(size: canvasSize, format: fmt).image { _ in
                    // Background scales 1.09x and moves opposite
                    let bgScale: CGFloat = 1.10
                    let bgW = outW * bgScale, bgH = outH * bgScale
                    let bgRect = CGRect(
                        x: (outW - bgW) / 2 - dx * 18,
                        y: (outH - bgH) / 2 - dy * 10,
                        width: bgW, height: bgH
                    )
                    background.draw(in: bgRect)

                    // Foreground scales 1.12x and floats boldly in front!
                    let fgScale: CGFloat = 1.13
                    let fgW = outW * fgScale, fgH = outH * fgScale
                    let fgRect = CGRect(
                        x: (outW - fgW) / 2 + dx * 26,
                        y: (outH - fgH) / 2 + dy * 14,
                        width: fgW, height: fgH
                    )
                    foreground.draw(in: fgRect)
                }
                seq.append(frame)
            }
            return seq
        }.value

        return await MovieSequenceWriter.exportSequenceToPhotos(frames: frames, fps: 24, boomerang: false)
    }
}

// MARK: - #22 Story 9:16 Portfolio Recipe Card Renderer

enum StoryRecipeCardRenderer {
    static func render(
        original: UIImage,
        edited: UIImage,
        presetName: String,
        rawEXIFData: Data?,
        recipe: EditRecipeState
    ) -> UIImage {
        let size = CGSize(width: 1080, height: 1920)
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true

        let exif = RealEXIFSummary.extract(from: rawEXIFData)
        let qrImg = LUTAndQRService.generateQRCodeImage(for: recipe, name: presetName)
        let swatches = extractDominantSwatches(from: edited)

        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            let cg = ctx.cgContext
            // Deep obsidian studio backdrop
            UIColor(red: 0.05, green: 0.055, blue: 0.07, alpha: 1.0).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            // Subtle gold border frame
            let borderRect = CGRect(x: 34, y: 34, width: size.width - 68, height: size.height - 68)
            UIColor(red: 0.84, green: 0.72, blue: 0.47, alpha: 0.35).setStroke()
            let bp = UIBezierPath(roundedRect: borderRect, cornerRadius: 34)
            bp.lineWidth = 2.5
            bp.stroke()

            // Header Brand
            let hdrAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .bold),
                .foregroundColor: UIColor(red: 0.84, green: 0.72, blue: 0.47, alpha: 1.0),
                .kern: 3.5
            ]
            "CAMID · PORTFOLIO RECIPE".draw(at: CGPoint(x: 74, y: 74), withAttributes: hdrAttrs)

            // Main Edited Hero Image
            let heroRect = CGRect(x: 74, y: 136, width: size.width - 148, height: 1120)
            cg.saveGState()
            UIBezierPath(roundedRect: heroRect, cornerRadius: 28).addClip()
            drawAspectFill(edited, in: heroRect)
            cg.restoreGState()

            // Inset Original Before Mini-Card (Bottom-Left of Hero)
            let beforeRect = CGRect(x: heroRect.minX + 24, y: heroRect.maxY - 254, width: 175, height: 230)
            cg.saveGState()
            let beforePath = UIBezierPath(roundedRect: beforeRect, cornerRadius: 16)
            beforePath.addClip()
            drawAspectFill(original, in: beforeRect)
            cg.restoreGState()
            UIColor.white.withAlphaComponent(0.9).setStroke()
            beforePath.lineWidth = 3
            beforePath.stroke()

            let tagAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 18, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            UIColor.black.withAlphaComponent(0.68).setFill()
            UIBezierPath(roundedRect: CGRect(x: beforeRect.minX + 10, y: beforeRect.minY + 10, width: 88, height: 30), cornerRadius: 10).fill()
            "ẢNH GỐC".draw(at: CGPoint(x: beforeRect.minX + 18, y: beforeRect.minY + 14), withAttributes: tagAttrs)

            // 5 Dominant Color Palette Swatches
            let swatchY: CGFloat = 1296
            let swatchSize: CGFloat = 78
            let swatchGap: CGFloat = 26
            let startSX = (size.width - (CGFloat(swatches.count) * swatchSize + CGFloat(max(0, swatches.count - 1)) * swatchGap)) / 2
            for (i, col) in swatches.enumerated() {
                let r = CGRect(x: startSX + CGFloat(i) * (swatchSize + swatchGap), y: swatchY, width: swatchSize, height: swatchSize)
                col.setFill()
                UIBezierPath(ovalIn: r).fill()
                UIColor.white.withAlphaComponent(0.28).setStroke()
                UIBezierPath(ovalIn: r).stroke()
            }

            // Bottom Recipe Info Card + QR Code
            let infoY: CGFloat = 1420
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 48, weight: .bold),
                .foregroundColor: UIColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1.0)
            ]
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 25, weight: .medium),
                .foregroundColor: UIColor(red: 0.84, green: 0.72, blue: 0.47, alpha: 1.0)
            ]
            let mutedAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 23, weight: .regular),
                .foregroundColor: UIColor(white: 0.68, alpha: 1.0)
            ]

            presetName.draw(at: CGPoint(x: 74, y: infoY), withAttributes: titleAttrs)
            let specs = exif.specsLine ?? "Chỉnh màu ngoại tuyến · Core Image & Metal"
            specs.draw(at: CGPoint(x: 74, y: infoY + 72), withAttributes: subAttrs)
            (exif.deviceLine ?? "iPhone · CamID Studio").draw(at: CGPoint(x: 74, y: infoY + 118), withAttributes: mutedAttrs)
            "Quét mã QR bằng CamID để áp công thức màu này".draw(at: CGPoint(x: 74, y: infoY + 178), withAttributes: mutedAttrs)

            if let qrImg {
                let qrBox = CGRect(x: size.width - 74 - 220, y: infoY, width: 220, height: 220)
                UIColor.white.setFill()
                UIBezierPath(roundedRect: qrBox, cornerRadius: 18).fill()
                qrImg.draw(in: qrBox.insetBy(dx: 14, dy: 14))
            }

            // Signature Footer
            let footAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
                .foregroundColor: UIColor(white: 0.55, alpha: 1.0)
            ]
            "CamID · Nhiếp ảnh trong tầm tay  ·  Tác giả: Phan Huy Hùng".draw(at: CGPoint(x: 74, y: size.height - 96), withAttributes: footAttrs)
        }
    }

    private static func drawAspectFill(_ img: UIImage, in rect: CGRect) {
        let sc = max(rect.width / max(1, img.size.width), rect.height / max(1, img.size.height))
        let dw = img.size.width * sc, dh = img.size.height * sc
        img.draw(in: CGRect(x: rect.midX - dw / 2, y: rect.midY - dh / 2, width: dw, height: dh))
    }

    private static func extractDominantSwatches(from image: UIImage) -> [UIColor] {
        let tiny = ImageUtilities.downscale(image, maxDimension: 36)
        guard let cg = tiny.cgImage else { return [.darkGray, .gray, .lightGray, .brown, .white] }
        let w = cg.width, h = cg.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return [.darkGray, .gray, .lightGray, .brown, .white]
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        let samplePoints = [(0.2, 0.2), (0.8, 0.2), (0.5, 0.5), (0.25, 0.8), (0.75, 0.8)]
        return samplePoints.map { (fx, fy) in
            let x = min(w - 1, max(0, Int(Double(w) * fx)))
            let y = min(h - 1, max(0, Int(Double(h) * fy)))
            let idx = (y * w + x) * 4
            return UIColor(
                red: CGFloat(buf[idx]) / 255.0,
                green: CGFloat(buf[idx + 1]) / 255.0,
                blue: CGFloat(buf[idx + 2]) / 255.0,
                alpha: 1.0
            )
        }
    }
}

// MARK: - #23 Slideshow Reel 9:16 Maker (Ken Burns Zoom + Cross-Dissolve + Optional Audio Track!)

enum SlideshowReelService {
    static func exportReelToPhotos(images: [UIImage], preset: ColorPreset?, audioURL: URL?) async -> Result<Void, Error> {
        guard images.count >= 2 else {
            return .failure(NSError(domain: "CamID", code: 23, userInfo: [NSLocalizedDescriptionKey: "Chọn ít nhất 2 ảnh để dựng Video Reel."]))
        }

        let frames: [UIImage] = await Task.detached(priority: .userInitiated) {
            let graded: [UIImage] = images.map { img in
                let base = ImageUtilities.downscale(ImageUtilities.normalizedOrientation(img), maxDimension: 1280)
                if let p = preset {
                    return ImageProcessingEngine.shared.render(sourceImage: base, formula: p.formula, transform: .identity, applyTransform: false)
                }
                return base
            }

            let outSize = CGSize(width: 720, height: 1280)
            let fmt = UIGraphicsImageRendererFormat.default()
            fmt.scale = 1.0
            fmt.opaque = true
            let framesPerPhoto = 36 // 1.8s @ 20fps
            let transitionFrames = 8
            var result: [UIImage] = []

            for (idx, img) in graded.enumerated() {
                let nextImg = idx + 1 < graded.count ? graded[idx + 1] : nil
                for f in 0..<framesPerPhoto {
                    let progress = CGFloat(f) / CGFloat(framesPerPhoto)
                    let zoom = 1.0 + progress * 0.11 // Smooth Ken Burns slow push-in
                    let panX = (idx % 2 == 0 ? 1.0 : -1.0) * (progress - 0.5) * 24.0

                    let frameImg = UIGraphicsImageRenderer(size: outSize, format: fmt).image { _ in
                        UIColor.black.setFill()
                        UIRectFill(CGRect(origin: .zero, size: outSize))

                        let sc = max(outSize.width / max(1, img.size.width), outSize.height / max(1, img.size.height)) * zoom
                        let dw = img.size.width * sc, dh = img.size.height * sc
                        img.draw(in: CGRect(x: (outSize.width - dw) / 2 + panX, y: (outSize.height - dh) / 2, width: dw, height: dh))

                        // Smooth cross-dissolve into next photo at tail
                        if let nextImg, f >= framesPerPhoto - transitionFrames {
                            let alpha = CGFloat(f - (framesPerPhoto - transitionFrames)) / CGFloat(transitionFrames)
                            let nsc = max(outSize.width / max(1, nextImg.size.width), outSize.height / max(1, nextImg.size.height))
                            let ndw = nextImg.size.width * nsc, ndh = nextImg.size.height * nsc
                            nextImg.draw(in: CGRect(x: (outSize.width - ndw) / 2, y: (outSize.height - ndh) / 2, width: ndw, height: ndh), blendMode: .normal, alpha: alpha)
                        }
                    }
                    result.append(frameImg)
                }
            }
            return result
        }.value

        // If no custom audio, export straight via MovieSequenceWriter
        guard let audioURL else {
            return await MovieSequenceWriter.exportSequenceToPhotos(frames: frames, fps: 20, boomerang: false)
        }

        // Write silent video first, then mux optional user audio file!
        let silentURL = FileManager.default.temporaryDirectory.appendingPathComponent("CamID_ReelSilent_\(UUID().uuidString.prefix(5)).mov")
        let finalURL = FileManager.default.temporaryDirectory.appendingPathComponent("CamID_ReelAudio_\(UUID().uuidString.prefix(5)).mp4")
        try? FileManager.default.removeItem(at: silentURL)
        try? FileManager.default.removeItem(at: finalURL)

        let writeOK = await writeFramesToURL(frames: frames, fps: 20, outURL: silentURL)
        guard writeOK else {
            return await MovieSequenceWriter.exportSequenceToPhotos(frames: frames, fps: 20, boomerang: false)
        }

        let accessed = audioURL.startAccessingSecurityScopedResource()
        defer { if accessed { audioURL.stopAccessingSecurityScopedResource() } }

        do {
            let comp = AVMutableComposition()
            let vAsset = AVURLAsset(url: silentURL)
            let vDuration = try await vAsset.load(.duration)
            if let vTrack = try await vAsset.loadTracks(withMediaType: .video).first,
               let compV = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try compV.insertTimeRange(CMTimeRange(start: .zero, duration: vDuration), of: vTrack, at: .zero)
            }
            let aAsset = AVURLAsset(url: audioURL)
            let aDuration = try await aAsset.load(.duration)
            if let aTrack = try await aAsset.loadTracks(withMediaType: .audio).first,
               let compA = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let dur = CMTimeMinimum(vDuration, aDuration)
                try compA.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: aTrack, at: .zero)
            }

            guard let exporter = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else {
                throw NSError(domain: "CamID", code: 24, userInfo: [NSLocalizedDescriptionKey: "Không thể trộn âm thanh vào video."])
            }
            exporter.outputURL = finalURL
            exporter.outputFileType = .mp4
            await exporter.export()

            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: finalURL)
            }
            try? FileManager.default.removeItem(at: silentURL)
            try? FileManager.default.removeItem(at: finalURL)
            return .success(())
        } catch {
            try? FileManager.default.removeItem(at: silentURL)
            try? FileManager.default.removeItem(at: finalURL)
            return .failure(error)
        }
    }

    private static func writeFramesToURL(frames: [UIImage], fps: Int32, outURL: URL) async -> Bool {
        guard let first = frames.first else { return false }
        let width = max(2, Int(first.size.width) & ~1)
        let height = max(2, Int(first.size.height) & ~1)
        guard let writer = try? AVAssetWriter(outputURL: outURL, fileType: .mov) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32ARGB),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ])
        guard writer.canAdd(input) else { return false }
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let dur = CMTime(value: 1, timescale: fps)

        for (i, ui) in frames.enumerated() {
            while !input.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 10_000_000) }
            var pbOut: CVPixelBuffer?
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32ARGB, nil, &pbOut)
            if let pb = pbOut {
                CVPixelBufferLockBaseAddress(pb, [])
                if let base = CVPixelBufferGetBaseAddress(pb),
                   let ctx = CGContext(data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue),
                   let cg = ui.cgImage {
                    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
                }
                CVPixelBufferUnlockBaseAddress(pb, [])
                adaptor.append(pb, withPresentationTime: CMTimeMultiply(dur, multiplier: Int32(i)))
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed
    }
}

// MARK: - #24 Magazine PDF Photobook Generator

enum PDFPhotobookRenderer {
    static func createPDF(images: [UIImage], title: String, subtitle: String) -> URL? {
        guard !images.isEmpty else { return nil }
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842) // Standard A4 @ 72dpi
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CamID_Photobook_\(UUID().uuidString.prefix(5)).pdf")
        try? FileManager.default.removeItem(at: outURL)

        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let df = DateFormatter()
        df.dateFormat = "dd/MM/yyyy"
        let dateText = df.string(from: Date())

        do {
            try renderer.writePDF(to: outURL) { ctx in
                // Page 1: Editorial Luxury Cover
                ctx.beginPage()
                UIColor(red: 0.06, green: 0.065, blue: 0.08, alpha: 1.0).setFill()
                ctx.fill(pageRect)

                if let cover = images.first {
                    let coverRect = CGRect(x: 44, y: 120, width: pageRect.width - 88, height: 500)
                    ctx.cgContext.saveGState()
                    UIBezierPath(roundedRect: coverRect, cornerRadius: 16).addClip()
                    let sc = max(coverRect.width / max(1, cover.size.width), coverRect.height / max(1, cover.size.height))
                    let dw = cover.size.width * sc, dh = cover.size.height * sc
                    cover.draw(in: CGRect(x: coverRect.midX - dw / 2, y: coverRect.midY - dh / 2, width: dw, height: dh))
                    ctx.cgContext.restoreGState()
                }

                let tAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 32, weight: .bold),
                    .foregroundColor: UIColor.white
                ]
                let sAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 15, weight: .medium),
                    .foregroundColor: UIColor(red: 0.84, green: 0.72, blue: 0.47, alpha: 1.0)
                ]
                let bookTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Ký Sự Ảnh CamID" : title
                bookTitle.draw(at: CGPoint(x: 44, y: 654), withAttributes: tAttrs)
                let sub = subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "\(images.count) bức ảnh tuyển chọn · \(dateText)" : subtitle
                sub.draw(at: CGPoint(x: 44, y: 702), withAttributes: sAttrs)
                "CAMID PHOTOBOOK · TÁC GIẢ: PHAN HUY HÙNG".draw(at: CGPoint(x: 44, y: 785), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 10, weight: .bold),
                    .foregroundColor: UIColor(white: 0.55, alpha: 1.0)
                ])

                // Interior Pages: 2 Photos per clean gallery page
                var idx = 0
                var pageNum = 2
                while idx < images.count {
                    ctx.beginPage()
                    UIColor(red: 0.98, green: 0.975, blue: 0.965, alpha: 1.0).setFill()
                    ctx.fill(pageRect)

                    let headerAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 10, weight: .semibold),
                        .foregroundColor: UIColor(white: 0.45, alpha: 1.0)
                    ]
                    bookTitle.uppercased().draw(at: CGPoint(x: 44, y: 28), withAttributes: headerAttrs)
                    "Trang \(pageNum)".draw(at: CGPoint(x: pageRect.width - 96, y: 28), withAttributes: headerAttrs)

                    let slotH: CGFloat = 340
                    for slot in 0..<2 where idx < images.count {
                        let img = images[idx]
                        let y = 74 + CGFloat(slot) * (slotH + 34)
                        let rect = CGRect(x: 44, y: y, width: pageRect.width - 88, height: slotH)
                        ctx.cgContext.saveGState()
                        UIBezierPath(roundedRect: rect, cornerRadius: 8).addClip()
                        let sc = max(rect.width / max(1, img.size.width), rect.height / max(1, img.size.height))
                        let dw = img.size.width * sc, dh = img.size.height * sc
                        img.draw(in: CGRect(x: rect.midX - dw / 2, y: rect.midY - dh / 2, width: dw, height: dh))
                        ctx.cgContext.restoreGState()

                        "Ảnh #\(idx + 1)".draw(at: CGPoint(x: 44, y: rect.maxY + 6), withAttributes: headerAttrs)
                        idx += 1
                    }
                    pageNum += 1
                }
            }
            return outURL
        } catch {
            return nil
        }
    }
}

// MARK: - #32 White-Outline Die-Cut Sticker Maker (PNG Transparent)

enum StickerMakerService {
    static func createDieCutSticker(from source: UIImage, outlineRadius: Double = 14.0) -> UIImage? {
        let norm = ImageUtilities.downscale(ImageUtilities.normalizedOrientation(source), maxDimension: 1200)
        guard let cg = norm.cgImage, let maskCI = AISubjectMaskService.generateMaskCI(for: norm) else { return nil }
        let srcCI = CIImage(cgImage: cg)
        let extent = srcCI.extent

        // Dilate mask outward for crisp white sticker border
        let dilate = CIFilter.morphologyMaximum()
        dilate.inputImage = maskCI.cropped(to: extent)
        dilate.radius = Float(max(4.0, outlineRadius))
        let dilatedMask = dilate.outputImage?.cropped(to: extent) ?? maskCI

        let clear = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: extent)
        let white = CIImage(color: CIColor(red: 1, green: 1, blue: 1, alpha: 1)).cropped(to: extent)

        // White border silhouette
        let borderBlend = CIFilter.blendWithMask()
        borderBlend.inputImage = white
        borderBlend.backgroundImage = clear
        borderBlend.maskImage = dilatedMask
        guard let whiteSilhouette = borderBlend.outputImage?.cropped(to: extent) else { return nil }

        // Subject on top of white border silhouette
        let finalBlend = CIFilter.blendWithMask()
        finalBlend.inputImage = srcCI
        finalBlend.backgroundImage = whiteSilhouette
        finalBlend.maskImage = maskCI.cropped(to: extent)

        guard let outCI = finalBlend.outputImage?.cropped(to: extent),
              let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(outCI, from: extent) else {
            return nil
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }
}

// MARK: - #30 Vietnamese Vision OCR Scanner

enum VietnameseOCRService {
    static func recognizeText(in image: UIImage) -> String {
        let norm = ImageUtilities.normalizedOrientation(image)
        guard let cg = norm.cgImage else { return "" }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.recognitionLanguages = ["vi-VN", "en-US"]
        req.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        let lines = (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n")
    }
}
