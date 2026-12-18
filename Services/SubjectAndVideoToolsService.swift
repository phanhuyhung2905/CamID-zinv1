import Foundation
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Photos
import UIKit
import Vision

// MARK: - AI Subject Cutout, ID Photo 3x4/4x6 & Magazine Depth Text (iOS 17+ Vision Instance Mask)

enum CutoutBackgroundMode: String, CaseIterable, Identifiable {
    case transparentPNG = "PNG Trong Suốt"
    case dslrBlur = "Xóa Phông DSLR"
    case studioWhite = "Nền Trắng"
    case studioDark = "Nền Đen Sang"
    case idBlue = "Nền Xanh Thẻ"
    case champagneGold = "Nền Vàng Nhạt"

    var id: String { rawValue }
}

enum IDPhotoSizePreset: String, CaseIterable, Identifiable {
    case cm3x4 = "3×4 cm"
    case cm4x6 = "4×6 cm"
    case passport = "Hộ chiếu 3.5×4.5"

    var id: String { rawValue }

    var aspectRatio: CGFloat {
        switch self {
        case .cm3x4: return 3.0 / 4.0
        case .cm4x6: return 4.0 / 6.0
        case .passport: return 3.5 / 4.5
        }
    }
}

enum AISubjectMaskService {
    /// Generates foreground subject mask CIImage aligned to normalized image coordinates using Vision iOS 17+.
    static func generateMaskCI(for image: UIImage) -> CIImage? {
        let norm = ImageUtilities.normalizedOrientation(image)
        guard let cg = norm.cgImage else { return nil }
        let req = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        do {
            try handler.perform([req])
            guard let result = req.results?.first else { return nil }
            let maskPB = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
            let maskCI = CIImage(cvPixelBuffer: maskPB)
            let targetW = CGFloat(cg.width)
            let targetH = CGFloat(cg.height)
            let sx = targetW / max(1, maskCI.extent.width)
            let sy = targetH / max(1, maskCI.extent.height)
            return maskCI.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        } catch {
            return nil
        }
    }

    static func renderCutout(source: UIImage, mode: CutoutBackgroundMode, blurRadius: Double = 20.0) -> UIImage? {
        let norm = ImageUtilities.normalizedOrientation(source)
        guard let cg = norm.cgImage, let maskCI = generateMaskCI(for: norm) else { return nil }
        let srcCI = CIImage(cgImage: cg)
        let extent = srcCI.extent

        let bgCI: CIImage
        switch mode {
        case .transparentPNG:
            bgCI = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)).cropped(to: extent)
        case .dslrBlur:
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = srcCI.clampedToExtent()
            blur.radius = Float(max(6.0, blurRadius))
            bgCI = blur.outputImage?.cropped(to: extent) ?? srcCI
        case .studioWhite:
            bgCI = CIImage(color: CIColor(red: 0.98, green: 0.98, blue: 0.98, alpha: 1)).cropped(to: extent)
        case .studioDark:
            bgCI = CIImage(color: CIColor(red: 0.06, green: 0.065, blue: 0.08, alpha: 1)).cropped(to: extent)
        case .idBlue:
            bgCI = CIImage(color: CIColor(red: 0.14, green: 0.48, blue: 0.85, alpha: 1)).cropped(to: extent)
        case .champagneGold:
            bgCI = CIImage(color: CIColor(red: 0.88, green: 0.80, blue: 0.64, alpha: 1)).cropped(to: extent)
        }

        let blend = CIFilter.blendWithMask()
        blend.inputImage = srcCI
        blend.backgroundImage = bgCI
        blend.maskImage = maskCI.cropped(to: extent)

        guard let outCI = blend.outputImage?.cropped(to: extent),
              let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(outCI, from: extent) else {
            return nil
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }

    /// Creates a studio ID photo (3x4 / 4x6 / Passport) centered on the detected face, with clean solid background & optional 4-up printable sheet!
    static func renderIDPhoto(source: UIImage, preset: IDPhotoSizePreset, bgColor: UIColor, printSheet4Up: Bool) -> UIImage? {
        let norm = ImageUtilities.normalizedOrientation(source)
        guard let cg = norm.cgImage else { return nil }
        let srcCI = CIImage(cgImage: cg)
        let extent = srcCI.extent

        // Replace background using AI subject mask when available
        var cleaned = norm
        if let maskCI = generateMaskCI(for: norm) {
            let bgCI = CIImage(color: CIColor(color: bgColor)).cropped(to: extent)
            // Gentle portrait brighten on subject
            let cc = CIFilter.colorControls()
            cc.inputImage = srcCI
            cc.brightness = 0.04
            cc.contrast = 1.04
            let fg = cc.outputImage ?? srcCI

            let blend = CIFilter.blendWithMask()
            blend.inputImage = fg
            blend.backgroundImage = bgCI
            blend.maskImage = maskCI.cropped(to: extent)
            if let outCI = blend.outputImage?.cropped(to: extent),
               let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(outCI, from: extent) {
                cleaned = UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
            }
        }

        // Detect face to frame proper head-and-shoulders ID composition
        let ratio = preset.aspectRatio
        let w = cleaned.size.width
        let h = cleaned.size.height
        var cropRect = CGRect(x: 0, y: 0, width: w, height: h)

        let faceReq = VNDetectFaceRectanglesRequest()
        if let cleanedCG = cleaned.cgImage {
            try? VNImageRequestHandler(cgImage: cleanedCG, options: [:]).perform([faceReq])
        }

        if let face = faceReq.results?.first {
            let bb = face.boundingBox
            let faceCenterX = (bb.minX + bb.width * 0.5) * w
            let faceCenterY = (1.0 - (bb.minY + bb.height * 0.5)) * h
            let faceH = bb.height * h
            // Standard ID photo: face occupies ~42% of total height
            let targetH = min(h, max(faceH * 2.35, min(w, h) * 0.5))
            let targetW = min(w, targetH * ratio)
            let finalH = targetW / ratio
            let originX = max(0, min(w - targetW, faceCenterX - targetW / 2))
            let originY = max(0, min(h - finalH, faceCenterY - finalH * 0.42))
            cropRect = CGRect(x: originX, y: originY, width: targetW, height: finalH)
        } else {
            let currentRatio = w / max(1, h)
            if currentRatio > ratio {
                let targetW = h * ratio
                cropRect = CGRect(x: (w - targetW) / 2, y: 0, width: targetW, height: h)
            } else {
                let targetH = w / ratio
                cropRect = CGRect(x: 0, y: (h - targetH) / 2, width: w, height: targetH)
            }
        }

        guard let croppedCG = cleaned.cgImage?.cropping(to: cropRect.integral) else { return cleaned }
        let singleID = UIImage(cgImage: croppedCG, scale: 1.0, orientation: .up)

        if !printSheet4Up {
            return singleID
        }

        // Lay out 4 ready-to-print ID photos on a crisp white 10x15cm (1200x1800px) sheet with faint cut guides
        let sheetSize = CGSize(width: 1200, height: 1800)
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: sheetSize, format: fmt).image { ctx in
            let cgCtx = ctx.cgContext
            UIColor.white.setFill()
            cgCtx.fill(CGRect(origin: .zero, size: sheetSize))

            let pad: CGFloat = 70
            let gap: CGFloat = 46
            let cellW = (sheetSize.width - pad * 2 - gap) / 2
            let cellH = cellW / ratio
            let startY = (sheetSize.height - (cellH * 2 + gap)) / 2

            for r in 0..<2 {
                for c in 0..<2 {
                    let rect = CGRect(
                        x: pad + CGFloat(c) * (cellW + gap),
                        y: startY + CGFloat(r) * (cellH + gap),
                        width: cellW,
                        height: cellH
                    )
                    singleID.draw(in: rect)
                    UIColor(white: 0.78, alpha: 1.0).setStroke()
                    cgCtx.setLineWidth(1.5)
                    cgCtx.stroke(rect)
                }
            }
        }
    }

    /// Magazine Cover Depth Text: renders bold editorial text BEHIND the foreground subject!
    static func renderMagazineDepthText(
        source: UIImage,
        title: String,
        subtitle: String,
        textColor: UIColor,
        yFraction: CGFloat,
        fontScale: CGFloat
    ) -> UIImage? {
        let norm = ImageUtilities.normalizedOrientation(source)
        guard let cg = norm.cgImage else { return nil }
        let maskCI = generateMaskCI(for: norm)
        let size = norm.size

        // 1. Render base photo + big editorial text behind subject
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true
        let withText = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            norm.draw(in: CGRect(origin: .zero, size: size))

            let headline = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "CAMID" : title.uppercased()
            let baseFontSize = size.width * 0.19 * max(0.5, min(1.8, fontScale))
            let titleFont = UIFont.systemFont(ofSize: baseFontSize, weight: .black)
            let para = NSMutableParagraphStyle()
            para.alignment = .center

            let attrs: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: textColor,
                .paragraphStyle: para,
                .kern: baseFontSize * 0.04
            ]
            let textHeight = baseFontSize * 1.25
            let textY = max(20, min(size.height - textHeight - 20, size.height * yFraction - textHeight / 2))
            let rect = CGRect(x: size.width * 0.04, y: textY, width: size.width * 0.92, height: textHeight * 1.4)

            ctx.cgContext.saveGState()
            ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 6), blur: 18, color: UIColor.black.withAlphaComponent(0.45).cgColor)
            headline.draw(in: rect, withAttributes: attrs)
            ctx.cgContext.restoreGState()

            if !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let subFont = UIFont.systemFont(ofSize: max(18, size.width * 0.038), weight: .bold)
                let subAttrs: [NSAttributedString.Key: Any] = [
                    .font: subFont,
                    .foregroundColor: textColor.withAlphaComponent(0.9),
                    .paragraphStyle: para,
                    .kern: 3.0
                ]
                subtitle.uppercased().draw(
                    in: CGRect(x: size.width * 0.08, y: textY - size.width * 0.06, width: size.width * 0.84, height: size.width * 0.07),
                    withAttributes: subAttrs
                )
            }
        }

        // 2. Composite original foreground subject ON TOP of the text using Vision AI mask!
        guard let maskCI, let bgWithTextCG = withText.cgImage else { return withText }
        let srcCI = CIImage(cgImage: cg)
        let bgWithTextCI = CIImage(cgImage: bgWithTextCG)
        let extent = srcCI.extent

        let blend = CIFilter.blendWithMask()
        blend.inputImage = srcCI
        blend.backgroundImage = bgWithTextCI
        blend.maskImage = maskCI.cropped(to: extent)

        guard let outCI = blend.outputImage?.cropped(to: extent),
              let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(outCI, from: extent) else {
            return withText
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }
}

// MARK: - Privacy Smart Blur & Pixelate Brush Renderer

enum PrivacyBlurStyle: String, CaseIterable, Identifiable {
    case frostedBlur = "Kính mờ"
    case pixelate = "Ô vuông Pixel"
    var id: String { rawValue }
}

struct PrivacyBrushStroke: Identifiable {
    let id = UUID()
    var normalizedPoints: [CGPoint]
    var brushRadiusFraction: CGFloat
    var style: PrivacyBlurStyle
}

enum PrivacyBrushRenderer {
    static func render(base: UIImage, strokes: [PrivacyBrushStroke]) -> UIImage {
        let norm = ImageUtilities.normalizedOrientation(base)
        guard !strokes.isEmpty, let cg = norm.cgImage else { return norm }
        let srcCI = CIImage(cgImage: cg)
        let extent = srcCI.extent
        let size = norm.size

        // Prepare both full-image censored versions once
        let blurFilter = CIFilter.gaussianBlur()
        blurFilter.inputImage = srcCI.clampedToExtent()
        blurFilter.radius = Float(max(12.0, min(size.width, size.height) * 0.025))
        let blurredCI = blurFilter.outputImage?.cropped(to: extent) ?? srcCI

        let pixFilter = CIFilter.pixellate()
        pixFilter.inputImage = srcCI.clampedToExtent()
        pixFilter.scale = Float(max(14.0, min(size.width, size.height) * 0.028))
        let pixellatedCI = pixFilter.outputImage?.cropped(to: extent) ?? srcCI

        func makeMask(for filteredStrokes: [PrivacyBrushStroke]) -> CIImage? {
            guard !filteredStrokes.isEmpty else { return nil }
            let fmt = UIGraphicsImageRendererFormat.default()
            fmt.scale = 1.0
            fmt.opaque = true
            let maskUI = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
                let cgCtx = ctx.cgContext
                UIColor.black.setFill()
                cgCtx.fill(CGRect(origin: .zero, size: size))
                cgCtx.setLineCap(.round)
                cgCtx.setLineJoin(.round)
                UIColor.white.setStroke()
                UIColor.white.setFill()
                let minSide = min(size.width, size.height)
                for st in filteredStrokes {
                    let lw = max(14, st.brushRadiusFraction * minSide)
                    cgCtx.setLineWidth(lw)
                    if st.normalizedPoints.count == 1, let p = st.normalizedPoints.first {
                        let px = p.x * size.width, py = p.y * size.height
                        cgCtx.fillEllipse(in: CGRect(x: px - lw / 2, y: py - lw / 2, width: lw, height: lw))
                    } else if st.normalizedPoints.count > 1 {
                        cgCtx.beginPath()
                        for (i, p) in st.normalizedPoints.enumerated() {
                            let pt = CGPoint(x: p.x * size.width, y: p.y * size.height)
                            if i == 0 { cgCtx.move(to: pt) } else { cgCtx.addLine(to: pt) }
                        }
                        cgCtx.strokePath()
                    }
                }
            }
            guard let mCG = maskUI.cgImage else { return nil }
            return CIImage(cgImage: mCG)
        }

        var result = srcCI
        let blurStrokes = strokes.filter { $0.style == .frostedBlur }
        if let m1 = makeMask(for: blurStrokes) {
            let b = CIFilter.blendWithMask()
            b.inputImage = blurredCI
            b.backgroundImage = result
            b.maskImage = m1.cropped(to: extent)
            if let out = b.outputImage?.cropped(to: extent) { result = out }
        }

        let pixStrokes = strokes.filter { $0.style == .pixelate }
        if let m2 = makeMask(for: pixStrokes) {
            let b = CIFilter.blendWithMask()
            b.inputImage = pixellatedCI
            b.backgroundImage = result
            b.maskImage = m2.cropped(to: extent)
            if let out = b.outputImage?.cropped(to: extent) { result = out }
        }

        guard let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(result, from: extent) else {
            return norm
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }
}

// MARK: - Classic Perforated 35mm Film Strip Renderer

enum FilmStripStock: String, CaseIterable, Identifiable {
    case kodakPortra = "KODAK PORTRA 400"
    case fujiPro = "FUJIFILM PRO 400H"
    case cinestill = "CINESTILL 800T"
    case ilfordBW = "ILFORD HP5 PLUS"
    var id: String { rawValue }
}

enum FilmStrip35mmRenderer {
    static func renderStrip(images: [UIImage], stock: FilmStripStock, showDate: Bool) -> UIImage? {
        guard !images.isEmpty else { return nil }
        let frames = Array(images.prefix(4))
        let stripW: CGFloat = 1080
        let sprocketMargin: CGFloat = 108
        let photoW = stripW - sprocketMargin * 2
        let photoH = photoW * 0.68 // Classic 35mm 3:2 frame aspect
        let gapY: CGFloat = 38
        let topPad: CGFloat = 70
        let bottomPad: CGFloat = 86
        let stripH = topPad + CGFloat(frames.count) * photoH + CGFloat(max(0, frames.count - 1)) * gapY + bottomPad

        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true

        let df = DateFormatter()
        df.dateFormat = "''yy MM dd"
        let dateStr = df.string(from: Date())

        return UIGraphicsImageRenderer(size: CGSize(width: stripW, height: stripH), format: fmt).image { ctx in
            let cg = ctx.cgContext
            // Deep matte film celluloid black
            UIColor(red: 0.045, green: 0.045, blue: 0.052, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: stripW, height: stripH))

            // Sprocket holes along BOTH left and right rails
            let holeW: CGFloat = 42
            let holeH: CGFloat = 54
            let stepY: CGFloat = 96
            UIColor(red: 0.14, green: 0.14, blue: 0.16, alpha: 1.0).setFill()
            var sy: CGFloat = 34
            while sy < stripH - holeH - 20 {
                UIBezierPath(roundedRect: CGRect(x: 26, y: sy, width: holeW, height: holeH), cornerRadius: 8).fill()
                UIBezierPath(roundedRect: CGRect(x: stripW - 26 - holeW, y: sy, width: holeW, height: holeH), cornerRadius: 8).fill()
                sy += stepY
            }

            let markAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 18, weight: .bold),
                .foregroundColor: UIColor(red: 0.96, green: 0.68, blue: 0.24, alpha: 0.90),
                .kern: 1.8
            ]
            let frameNumAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 20, weight: .bold),
                .foregroundColor: UIColor(red: 0.96, green: 0.68, blue: 0.24, alpha: 0.85)
            ]

            for (idx, img) in frames.enumerated() {
                let y = topPad + CGFloat(idx) * (photoH + gapY)
                let rect = CGRect(x: sprocketMargin, y: y, width: photoW, height: photoH)

                cg.saveGState()
                UIBezierPath(roundedRect: rect, cornerRadius: 6).addClip()
                let sc = max(rect.width / max(1, img.size.width), rect.height / max(1, img.size.height))
                let dw = img.size.width * sc
                let dh = img.size.height * sc
                img.draw(in: CGRect(x: rect.midX - dw / 2, y: rect.midY - dh / 2, width: dw, height: dh))
                cg.restoreGState()

                // Retro date stamp on frame corner if enabled
                if showDate {
                    let dAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.monospacedDigitSystemFont(ofSize: 24, weight: .bold),
                        .foregroundColor: UIColor(red: 1.0, green: 0.48, blue: 0.14, alpha: 0.92)
                    ]
                    let ds = dateStr.size(withAttributes: dAttrs)
                    dateStr.draw(at: CGPoint(x: rect.maxX - ds.width - 24, y: rect.maxY - ds.height - 16), withAttributes: dAttrs)
                }

                // Frame number & film stock mark between frames
                let tag = "\(idx + 1)A"
                tag.draw(at: CGPoint(x: sprocketMargin + 8, y: rect.maxY + 8), withAttributes: frameNumAttrs)
                let sSize = stock.rawValue.size(withAttributes: markAttrs)
                stock.rawValue.draw(at: CGPoint(x: rect.maxX - sSize.width - 8, y: rect.maxY + 9), withAttributes: markAttrs)
            }

            // Bottom CamID Film Credit
            let footer = "CAMID 35MM FILM  ·  \(stock.rawValue)"
            let fs = footer.size(withAttributes: markAttrs)
            footer.draw(at: CGPoint(x: (stripW - fs.width) / 2, y: stripH - 44), withAttributes: markAttrs)
        }
    }
}

// MARK: - Album Color Consistency Sync (Balances Exposure & White Balance Across a Trip Album)

enum AlbumColorSyncService {
    /// Balances exposure & color cast of an image toward a clean neutral baseline before applying the unified CamID preset.
    static func normalizeAndApplyPreset(image: UIImage, preset: ColorPreset, intensity: Double = 0.85) -> UIImage {
        let norm = ImageUtilities.normalizedOrientation(image)
        guard let cg = norm.cgImage else { return norm }
        let ci = CIImage(cgImage: cg)
        let extent = ci.extent

        // Sample average RGB across image via CIAreaAverage
        let avg = CIFilter.areaAverage()
        avg.inputImage = ci
        avg.extent = extent
        var rMean: Double = 0.5, gMean: Double = 0.5, bMean: Double = 0.5
        if let avgOut = avg.outputImage {
            var pixel = [UInt8](repeating: 0, count: 4)
            ImageProcessingEngine.shared.ciContext.render(
                avgOut,
                toBitmap: &pixel,
                rowBytes: 4,
                bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                format: .RGBA8,
                colorSpace: CGColorSpaceCreateDeviceRGB()
            )
            rMean = Double(pixel[0]) / 255.0
            gMean = Double(pixel[1]) / 255.0
            bMean = Double(pixel[2]) / 255.0
        }

        let luma = 0.2126 * rMean + 0.7152 * gMean + 0.0722 * bMean
        // Gently nudge dark/overexposed trip shots toward balanced 0.46 target luma
        let evDelta = max(-0.65, min(0.75, (0.46 - luma) * 1.45))
        // Gently counter yellow/blue cast differences across locations
        let warmBias = (rMean - bMean)
        let tempCorrection = max(-0.35, min(0.35, -warmBias * 0.65))

        var balanceFormula = ColorFormula.identity
        balanceFormula.exposure = evDelta
        balanceFormula.temperature = tempCorrection

        let combined = balanceFormula.combined(with: preset.formula.scaled(by: intensity))
        return ImageProcessingEngine.shared.render(sourceImage: norm, formula: combined, transform: .identity, applyTransform: false)
    }
}

// MARK: - 4K Video Frame Extractor

enum VideoFrameExtractorService {
    static func loadDurationSeconds(url: URL) async -> Double {
        let asset = AVURLAsset(url: url)
        if let dur = try? await asset.load(.duration) {
            return max(0.1, CMTimeGetSeconds(dur))
        }
        return 1.0
    }

    static func extractFrame(url: URL, at seconds: Double) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            let asset = AVURLAsset(url: url)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.requestedTimeToleranceBefore = .zero
            gen.requestedTimeToleranceAfter = .zero
            let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
            guard let cg = try? gen.copyCGImage(at: time, actualTime: nil) else { return nil }
            return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
        }.value
    }
}
