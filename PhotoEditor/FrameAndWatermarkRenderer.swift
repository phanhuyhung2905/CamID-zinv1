import UIKit
import ImageIO

struct RealEXIFSummary {
    let deviceLine: String?
    let specsLine: String?
    let captureDate: Date?

    static func extract(from rawData: Data?) -> RealEXIFSummary {
        guard let rawData,
              let src = CGImageSourceCreateWithData(rawData as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
            return RealEXIFSummary(deviceLine: nil, specsLine: nil, captureDate: nil)
        }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]

        let model = tiff[kCGImagePropertyTIFFModel] as? String
        var parts: [String] = []
        if let f35 = exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? Double {
            parts.append("\(Int(f35.rounded()))mm")
        } else if let fl = exif[kCGImagePropertyExifFocalLength] as? Double {
            parts.append(String(format: "%.1fmm", fl))
        }
        if let fnum = exif[kCGImagePropertyExifFNumber] as? Double {
            parts.append(String(format: "f/%.1f", fnum))
        }
        if let exp = exif[kCGImagePropertyExifExposureTime] as? Double, exp > 0 {
            if exp >= 0.5 {
                parts.append(String(format: "%.1fs", exp))
            } else {
                parts.append("1/\(max(1, Int((1.0 / exp).rounded())))s")
            }
        }
        if let isos = exif[kCGImagePropertyExifISOSpeedRatings] as? [Int], let iso = isos.first {
            parts.append("ISO \(iso)")
        }

        let dateStr = (exif[kCGImagePropertyExifDateTimeOriginal] as? String) ?? (tiff[kCGImagePropertyTIFFDateTime] as? String)
        let date: Date? = dateStr.flatMap { str in
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy:MM:dd HH:mm:ss"
            return df.date(from: str)
        }

        return RealEXIFSummary(
            deviceLine: model,
            specsLine: parts.isEmpty ? nil : parts.joined(separator: "  ·  "),
            captureDate: date
        )
    }
}

enum FrameAndWatermarkRenderer {
    /// Applies Film Date Stamp, Photographer Watermark, and Leica/Polaroid/35mm EXIF Frame cleanly onto the rendered UIImage.
    static func apply(
        to baseImage: UIImage,
        settings: FramingAndStampSettings,
        rawEXIFData: Data?
    ) -> UIImage {
        if settings.isIdentity { return baseImage }

        var working = baseImage

        // 1. Retro Film Date Stamp (glowing amber/orange film imprint on the photo corner)
        if settings.dateStampEnabled {
            working = drawFilmDateStamp(on: working, customText: settings.dateStampCustomText, rawEXIFData: rawEXIFData)
        }

        // 2. Photographer Watermark (on photo before outer museum border)
        if settings.watermark.isEnabled {
            working = drawWatermark(on: working, wm: settings.watermark)
        }

        // 3. Leica / Polaroid / 35mm EXIF Frame
        if settings.frameStyle != .none {
            working = drawArtFrame(on: working, settings: settings, rawEXIFData: rawEXIFData)
        }

        return working
    }

    private static func drawFilmDateStamp(on image: UIImage, customText: String, rawEXIFData: Data?) -> UIImage {
        let size = image.size
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true

        let exif = RealEXIFSummary.extract(from: rawEXIFData)
        let stampDate = exif.captureDate ?? Date()
        let df = DateFormatter()
        df.dateFormat = "''yy MM dd"
        let text = customText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? df.string(from: stampDate)
            : customText

        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        return renderer.image { ctx in
            image.draw(in: CGRect(origin: .zero, size: size))
            let fontSize = max(14, min(size.width, size.height) * 0.042)
            let font = UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)

            let cg = ctx.cgContext
            cg.saveGState()
            cg.setShadow(
                offset: .zero,
                blur: fontSize * 0.45,
                color: UIColor(red: 1.0, green: 0.28, blue: 0.05, alpha: 0.92).cgColor
            )
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: UIColor(red: 1.0, green: 0.54, blue: 0.14, alpha: 0.95),
                .kern: fontSize * 0.14
            ]
            let txtSize = text.size(withAttributes: attrs)
            let marginX = size.width * 0.05
            let marginY = size.height * 0.045
            let origin = CGPoint(x: size.width - txtSize.width - marginX, y: size.height - txtSize.height - marginY)
            text.draw(at: origin, withAttributes: attrs)
            cg.restoreGState()
        }
    }

    private static func drawWatermark(on image: UIImage, wm: WatermarkSettings) -> UIImage {
        let size = image.size
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true

        let text = wm.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "CamID · ZIN" : wm.text
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        return renderer.image { ctx in
            image.draw(in: CGRect(origin: .zero, size: size))

            let baseUnit = min(size.width, size.height)
            let fontSize = max(12, baseUnit * 0.028 * CGFloat(wm.sizeScale))
            let font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
            let alpha = CGFloat(max(0.1, min(1.0, wm.opacity)))

            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: UIColor.white.withAlphaComponent(alpha),
                .kern: fontSize * 0.08
            ]
            let textSize = text.size(withAttributes: attrs)
            let logoSide: CGFloat = wm.showLogo ? fontSize * 1.35 : 0
            let gap: CGFloat = wm.showLogo ? fontSize * 0.45 : 0
            let totalW = logoSide + gap + textSize.width
            let totalH = max(logoSide, textSize.height)
            let pad = baseUnit * 0.04

            let origin: CGPoint
            switch wm.position {
            case .bottomRight:
                origin = CGPoint(x: size.width - totalW - pad, y: size.height - totalH - pad)
            case .bottomLeft:
                origin = CGPoint(x: pad, y: size.height - totalH - pad)
            case .bottomCenter:
                origin = CGPoint(x: (size.width - totalW) / 2, y: size.height - totalH - pad)
            case .topLeft:
                origin = CGPoint(x: pad, y: pad)
            case .topRight:
                origin = CGPoint(x: size.width - totalW - pad, y: pad)
            }

            let cg = ctx.cgContext
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: 1), blur: 5, color: UIColor.black.withAlphaComponent(0.55 * alpha).cgColor)

            // Option A: User's Custom Hand-Drawn Signature PNG
            if wm.useHandwrittenSignature, let sigImg = SignatureStore.shared.signatureImage {
                let sigW = baseUnit * 0.28 * CGFloat(wm.sizeScale)
                let aspect = max(0.25, sigImg.size.height / max(1, sigImg.size.width))
                let sigH = sigW * aspect
                let sigOrigin: CGPoint
                switch wm.position {
                case .bottomRight:
                    sigOrigin = CGPoint(x: size.width - sigW - pad, y: size.height - sigH - pad)
                case .bottomLeft:
                    sigOrigin = CGPoint(x: pad, y: size.height - sigH - pad)
                case .bottomCenter:
                    sigOrigin = CGPoint(x: (size.width - sigW) / 2, y: size.height - sigH - pad)
                case .topLeft:
                    sigOrigin = CGPoint(x: pad, y: pad)
                case .topRight:
                    sigOrigin = CGPoint(x: size.width - sigW - pad, y: pad)
                }
                sigImg.draw(in: CGRect(origin: sigOrigin, size: CGSize(width: sigW, height: sigH)), blendMode: .normal, alpha: alpha)
                cg.restoreGState()
                return
            }

            if wm.showLogo, let avatar = UIImage(named: "BrandAvatar") {
                let logoRect = CGRect(x: origin.x, y: origin.y + (totalH - logoSide) / 2, width: logoSide, height: logoSide)
                let path = UIBezierPath(roundedRect: logoRect, cornerRadius: logoSide * 0.24)
                cg.saveGState()
                path.addClip()
                avatar.draw(in: logoRect, blendMode: .normal, alpha: alpha)
                cg.restoreGState()
            }

            let textPt = CGPoint(x: origin.x + logoSide + gap, y: origin.y + (totalH - textSize.height) / 2)
            text.draw(at: textPt, withAttributes: attrs)
            cg.restoreGState()
        }
    }

    private static func drawArtFrame(on image: UIImage, settings: FramingAndStampSettings, rawEXIFData: Data?) -> UIImage {
        let w = image.size.width
        let h = image.size.height
        let minSide = min(w, h)
        let exif = RealEXIFSummary.extract(from: rawEXIFData)

        let sidePad: CGFloat
        let topPad: CGFloat
        let bottomPad: CGFloat
        let bgColor: UIColor
        let primaryTextColor: UIColor
        let secondaryTextColor: UIColor

        switch settings.frameStyle {
        case .none:
            return image
        case .leicaWhite:
            sidePad = minSide * 0.045
            topPad = minSide * 0.045
            bottomPad = minSide * 0.16
            bgColor = UIColor(red: 0.97, green: 0.97, blue: 0.96, alpha: 1.0)
            primaryTextColor = UIColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1.0)
            secondaryTextColor = UIColor(red: 0.42, green: 0.44, blue: 0.48, alpha: 1.0)
        case .leicaDark:
            sidePad = minSide * 0.045
            topPad = minSide * 0.045
            bottomPad = minSide * 0.16
            bgColor = UIColor(red: 0.06, green: 0.065, blue: 0.08, alpha: 1.0)
            primaryTextColor = UIColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1.0)
            secondaryTextColor = UIColor(red: 0.84, green: 0.72, blue: 0.47, alpha: 1.0)
        case .polaroid:
            sidePad = minSide * 0.06
            topPad = minSide * 0.06
            bottomPad = minSide * 0.24
            bgColor = UIColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 1.0)
            primaryTextColor = UIColor(red: 0.12, green: 0.12, blue: 0.14, alpha: 1.0)
            secondaryTextColor = UIColor(red: 0.45, green: 0.45, blue: 0.48, alpha: 1.0)
        case .film35mm:
            sidePad = minSide * 0.065
            topPad = minSide * 0.09
            bottomPad = minSide * 0.12
            bgColor = UIColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1.0)
            primaryTextColor = UIColor(red: 0.96, green: 0.68, blue: 0.25, alpha: 1.0)
            secondaryTextColor = UIColor(red: 0.78, green: 0.78, blue: 0.80, alpha: 1.0)
        }

        let canvasSize = CGSize(width: w + sidePad * 2, height: h + topPad + bottomPad)
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true

        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: fmt)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            bgColor.setFill()
            cg.fill(CGRect(origin: .zero, size: canvasSize))

            // Draw 35mm sprocket holes on top & bottom for film35mm
            if settings.frameStyle == .film35mm {
                let holeW = minSide * 0.036
                let holeH = minSide * 0.024
                let step = holeW * 1.85
                UIColor(white: 0.16, alpha: 1.0).setFill()
                var x = sidePad
                while x < canvasSize.width - sidePad - holeW {
                    UIBezierPath(roundedRect: CGRect(x: x, y: topPad * 0.32, width: holeW, height: holeH), cornerRadius: holeH * 0.2).fill()
                    UIBezierPath(roundedRect: CGRect(x: x, y: canvasSize.height - bottomPad * 0.45, width: holeW, height: holeH), cornerRadius: holeH * 0.2).fill()
                    x += step
                }
            }

            // Draw Photo
            let photoRect = CGRect(x: sidePad, y: topPad, width: w, height: h)
            image.draw(in: photoRect)

            // Subtle hairline border around photo
            UIColor.black.withAlphaComponent(0.14).setStroke()
            cg.setLineWidth(max(1, minSide * 0.0015))
            cg.stroke(photoRect)

            // Footer Typography (Leica / Polaroid / 35mm)
            let footerTop = topPad + h
            let footerMidY = footerTop + bottomPad * 0.5

            let titleFont = UIFont.systemFont(ofSize: max(13, minSide * 0.028), weight: .bold)
            let subFont = UIFont.monospacedDigitSystemFont(ofSize: max(10, minSide * 0.020), weight: .medium)

            let customCap = settings.customCaption.trimmingCharacters(in: .whitespacesAndNewlines)
            let leftTitle = !customCap.isEmpty ? customCap : (settings.showEXIFInFrame ? (exif.deviceLine ?? "CamID Studio") : "CamID Studio")
            let specsText = settings.showEXIFInFrame ? (exif.specsLine ?? "Nhiếp ảnh trong tầm tay") : "Nhiếp ảnh trong tầm tay"

            if settings.frameStyle == .polaroid {
                // Centered elegant Polaroid footer
                let titleAttrs: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: primaryTextColor]
                let subAttrs: [NSAttributedString.Key: Any] = [.font: subFont, .foregroundColor: secondaryTextColor]
                let ts = leftTitle.size(withAttributes: titleAttrs)
                let ss = specsText.size(withAttributes: subAttrs)
                leftTitle.draw(at: CGPoint(x: (canvasSize.width - ts.width) / 2, y: footerMidY - ts.height * 0.9), withAttributes: titleAttrs)
                specsText.draw(at: CGPoint(x: (canvasSize.width - ss.width) / 2, y: footerMidY + ts.height * 0.25), withAttributes: subAttrs)
            } else if settings.frameStyle == .film35mm {
                // Film strip markings at bottom-left & bottom-right
                let filmAttrs: [NSAttributedString.Key: Any] = [.font: subFont, .foregroundColor: primaryTextColor, .kern: 1.5]
                let leftTag = "CAMID 400 · \(leftTitle.uppercased())"
                leftTag.draw(at: CGPoint(x: sidePad, y: footerTop + bottomPad * 0.14), withAttributes: filmAttrs)
                let rightSize = specsText.size(withAttributes: filmAttrs)
                specsText.draw(at: CGPoint(x: canvasSize.width - sidePad - rightSize.width, y: footerTop + bottomPad * 0.14), withAttributes: filmAttrs)
            } else {
                // Leica White / Dark: Left = BrandAvatar + Device/Caption; Right = Real EXIF specs
                let logoSize = minSide * 0.056
                var leftX = sidePad
                if let avatar = UIImage(named: "BrandAvatar") {
                    let lr = CGRect(x: leftX, y: footerMidY - logoSize / 2, width: logoSize, height: logoSize)
                    cg.saveGState()
                    UIBezierPath(roundedRect: lr, cornerRadius: logoSize * 0.24).addClip()
                    avatar.draw(in: lr)
                    cg.restoreGState()
                    leftX += logoSize + minSide * 0.022
                }

                let titleAttrs: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: primaryTextColor]
                let subAttrs: [NSAttributedString.Key: Any] = [.font: subFont, .foregroundColor: secondaryTextColor]
                let ts = leftTitle.size(withAttributes: titleAttrs)
                leftTitle.draw(at: CGPoint(x: leftX, y: footerMidY - ts.height * 0.55), withAttributes: titleAttrs)

                let ss = specsText.size(withAttributes: subAttrs)
                specsText.draw(at: CGPoint(x: canvasSize.width - sidePad - ss.width, y: footerMidY - ss.height * 0.5), withAttributes: subAttrs)
            }
        }
    }
}
