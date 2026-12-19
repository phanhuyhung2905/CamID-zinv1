import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import UIKit
import Vision

struct LoadedCustomLUT: Sendable {
    let name: String
    let dimension: Int
    let cubeData: Data
}

struct PaletteColorSwatch: Identifiable, Hashable {
    let id = UUID()
    let r: Double
    let g: Double
    let b: Double

    var hexString: String {
        String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    var uiColor: UIColor {
        UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }
}

final class ImageProcessingEngine: @unchecked Sendable {
    static let shared = ImageProcessingEngine()

    let ciContext: CIContext
    private let srgbColorSpace = CGColorSpaceCreateDeviceRGB()

    private init() {
        if let device = MTLCreateSystemDefaultDevice() {
            self.ciContext = CIContext(
                mtlDevice: device,
                options: [
                    .workingColorSpace: CGColorSpaceCreateDeviceRGB(),
                    .cacheIntermediates: false
                ]
            )
        } else {
            self.ciContext = CIContext(options: [.cacheIntermediates: false])
        }
    }

    // MARK: - Main Non-Destructive Render Pipeline

    func render(
        sourceImage: UIImage,
        rawDataForDepth: Data? = nil,
        formula: ColorFormula,
        transform: CropTransform,
        framing: FramingAndStampSettings = .none,
        customLUT: LoadedCustomLUT? = nil,
        customLUTIntensity: Double = 1.0,
        applyTransform: Bool = true
    ) -> UIImage {
        let normalized = ImageUtilities.normalizedOrientation(sourceImage)
        guard let cgSource = normalized.cgImage else { return normalized }

        var image = CIImage(cgImage: cgSource)
        let originalExtent = image.extent

        if applyTransform && !transform.isIdentity {
            image = applyCropAndTransform(image, transform: transform)
        }

        let hasCustomLUT = (customLUT != nil && customLUTIntensity > 0.005)
        if formula.isIdentity && !hasCustomLUT {
            var baseUI = normalized
            if applyTransform && !transform.isIdentity,
               let outCG = ciContext.createCGImage(image, from: image.extent) {
                baseUI = UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
            }
            return framing.isIdentity
                ? baseUI
                : FrameAndWatermarkRenderer.apply(to: baseUI, settings: framing, rawEXIFData: rawDataForDepth)
        }

        image = applyColorPipeline(
            to: image,
            formula: formula,
            rawDataForDepth: rawDataForDepth,
            originalExtent: originalExtent,
            customLUT: customLUT,
            customLUTIntensity: customLUTIntensity
        )

        guard let cgOut = ciContext.createCGImage(image, from: image.extent) else {
            return normalized
        }
        let gradedUI = UIImage(cgImage: cgOut, scale: 1.0, orientation: .up)
        return framing.isIdentity
            ? gradedUI
            : FrameAndWatermarkRenderer.apply(to: gradedUI, settings: framing, rawEXIFData: rawDataForDepth)
    }

    /// Public GPU pipeline entry point for Video Grading (`AVMutableVideoComposition`).
    func applyFormulaToVideoFrame(
        _ input: CIImage,
        formula: ColorFormula,
        customLUT: LoadedCustomLUT? = nil,
        customLUTIntensity: Double = 1.0
    ) -> CIImage {
        applyColorPipeline(
            to: input,
            formula: formula,
            rawDataForDepth: nil,
            originalExtent: input.extent,
            customLUT: customLUT,
            customLUTIntensity: customLUTIntensity
        )
    }

    // MARK: - Live Camera Frame Processor (Live LUT + AI Auto-Beautify + Peaking + Zebra + Histogram)

    func processLiveCameraFrame(
        pixelBuffer: CVPixelBuffer,
        isFrontCamera: Bool,
        livePreset: ColorFormula?,
        showZebra: Bool,
        showFocusPeaking: Bool,
        showFalseColor: Bool = false,
        computeHistogram: Bool
    ) -> (image: UIImage?, histogram: RGBHistogramData?) {
        var ci = CIImage(cvPixelBuffer: pixelBuffer)
        ci = ci.oriented(isFrontCamera ? .leftMirrored : .right)

        // Crisp Retina live preview (up to 1440px instead of blurry 720px)
        let maxSide = max(ci.extent.width, ci.extent.height)
        if maxSide > 1440 {
            let scale = 1440.0 / maxSide
            ci = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.origin.x, y: -ci.extent.origin.y))
        }

        let extent = ci.extent

        if let presetFormula = livePreset, !presetFormula.isIdentity {
            ci = applyColorPipeline(
                to: ci,
                formula: presetFormula,
                rawDataForDepth: nil,
                originalExtent: extent,
                customLUT: nil,
                customLUTIntensity: 0
            )
        }

        var hist: RGBHistogramData? = nil
        if computeHistogram, let hCG = ciContext.createCGImage(ci, from: extent) {
            hist = computeFastHistogram(from: hCG)
        }

        if showFalseColor {
            ci = applyCinemaFalseColorIRE(to: ci, extent: extent)
        } else {
            if showZebra {
                ci = overlayZebraStripes(on: ci, extent: extent)
            }
            if showFocusPeaking {
                ci = overlayFocusPeaking(on: ci, extent: extent)
            }
        }

        guard let outCG = ciContext.createCGImage(ci, from: extent) else {
            return (nil, hist)
        }
        return (UIImage(cgImage: outCG, scale: 1.0, orientation: .up), hist)
    }

    /// Combines sequential burst frames into a smooth handheld Long Exposure photograph.
    func synthesizeLongExposure(from pixelBuffers: [CVPixelBuffer], isFrontCamera: Bool) -> UIImage? {
        guard !pixelBuffers.isEmpty else { return nil }
        var accumulator: CIImage? = nil
        var count: Double = 0

        for pb in pixelBuffers {
            let frame = CIImage(cvPixelBuffer: pb).oriented(isFrontCamera ? .leftMirrored : .right)
            if let acc = accumulator {
                count += 1.0
                accumulator = blend(overlay: frame, over: acc, alpha: 1.0 / count)
            } else {
                accumulator = frame
                count = 1.0
            }
        }

        guard let finalCI = accumulator,
              let cg = ciContext.createCGImage(finalCI, from: finalCI.extent) else {
            return nil
        }
        return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
    }

    /// Crops a captured photo to match the live Cinema Aspect Ratio mask (e.g. 2.39:1, 16:9, 4:5, 1:1).
    func cropImage(_ image: UIImage, toAspectRatio targetRatio: CGFloat) -> UIImage {
        let normalized = ImageUtilities.normalizedOrientation(image)
        guard let cg = normalized.cgImage else { return normalized }
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        let current = w / max(1, h)
        let cropRect: CGRect
        if current > targetRatio {
            let nw = h * targetRatio
            cropRect = CGRect(x: (w - nw) / 2, y: 0, width: nw, height: h)
        } else {
            let nh = w / targetRatio
            cropRect = CGRect(x: 0, y: (h - nh) / 2, width: w, height: nh)
        }
        guard let out = cg.cropping(to: cropRect.integral) else { return normalized }
        return UIImage(cgImage: out, scale: 1.0, orientation: .up)
    }

    // MARK: - Color Transfer (Learn & Transfer Color Mood from Any Reference Photo)

    func transferColor(source: UIImage, reference: UIImage, strength: Double) -> UIImage {
        let t = max(0.0, min(1.0, strength))
        guard t > 0.01 else { return source }
        let srcNorm = ImageUtilities.normalizedOrientation(source)
        let refNorm = ImageUtilities.normalizedOrientation(reference)
        guard let srcCG = srcNorm.cgImage, let refCG = refNorm.cgImage else { return srcNorm }

        let srcStats = computeRGBMeanStd(cgImage: srcCG)
        let refStats = computeRGBMeanStd(cgImage: refCG)

        let sr = (refStats.stdR / max(0.04, srcStats.stdR))
        let sg = (refStats.stdG / max(0.04, srcStats.stdG))
        let sb = (refStats.stdB / max(0.04, srcStats.stdB))

        let clampedSR = min(max(sr, 0.55), 1.65)
        let clampedSG = min(max(sg, 0.55), 1.65)
        let clampedSB = min(max(sb, 0.55), 1.65)

        let br = refStats.meanR - srcStats.meanR * clampedSR
        let bg = refStats.meanG - srcStats.meanG * clampedSG
        let bb = refStats.meanB - srcStats.meanB * clampedSB

        let ciSrc = CIImage(cgImage: srcCG)
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = ciSrc
        matrix.rVector = CIVector(x: CGFloat(1.0 + (clampedSR - 1.0) * t), y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: CGFloat(1.0 + (clampedSG - 1.0) * t), z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: CGFloat(1.0 + (clampedSB - 1.0) * t), w: 0)
        matrix.biasVector = CIVector(x: CGFloat(br * t), y: CGFloat(bg * t), z: CGFloat(bb * t), w: 0)

        guard let outCI = matrix.outputImage?.cropped(to: ciSrc.extent),
              let outCG = ciContext.createCGImage(outCI, from: ciSrc.extent) else {
            return srcNorm
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }

    // MARK: - Dominant 5-Color Palette Extractor (For Color Palette Poster Card)

    func extractDominantColors(from image: UIImage, count: Int = 5) -> [PaletteColorSwatch] {
        let small = ImageUtilities.downscale(image, maxDimension: 96)
        guard let cg = small.cgImage else { return [] }
        let w = cg.width, h = cg.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w * 4, space: srgbColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        // Quantize into 5x5x5 RGB buckets, pick distinct top buckets sorted by frequency & chromatic diversity
        struct Bucket { var count = 0; var rSum = 0.0; var gSum = 0.0; var bSum = 0.0 }
        var buckets: [Int: Bucket] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255.0
            let g = Double(pixels[i + 1]) / 255.0
            let b = Double(pixels[i + 2]) / 255.0
            let key = (Int(r * 4.99) << 8) | (Int(g * 4.99) << 4) | Int(b * 4.99)
            var bk = buckets[key] ?? Bucket()
            bk.count += 1
            bk.rSum += r
            bk.gSum += g
            bk.bSum += b
            buckets[key] = bk
        }

        let sorted = buckets.values.sorted { $0.count > $1.count }
        var chosen: [PaletteColorSwatch] = []
        for bk in sorted {
            let c = Double(max(1, bk.count))
            let swatch = PaletteColorSwatch(r: bk.rSum / c, g: bk.gSum / c, b: bk.bSum / c)
            let tooClose = chosen.contains { existing in
                let dr = existing.r - swatch.r
                let dg = existing.g - swatch.g
                let db = existing.b - swatch.b
                return sqrt(dr * dr + dg * dg + db * db) < 0.16
            }
            if !tooClose {
                chosen.append(swatch)
                if chosen.count >= count { break }
            }
        }
        return chosen
    }

    // MARK: - Core Color Grading & Pro Repair Pipeline

    private func applyColorPipeline(
        to input: CIImage,
        formula: ColorFormula,
        rawDataForDepth: Data?,
        originalExtent: CGRect,
        customLUT: LoadedCustomLUT?,
        customLUTIntensity: Double
    ) -> CIImage {
        var image = input
        var workingExtent = image.extent

        // 0A. Perspective Correction (Vertical / Horizontal Architecture Straighten)
        if abs(formula.perspectiveVertical) > 0.005 || abs(formula.perspectiveHorizontal) > 0.005 {
            image = applyPerspectiveCorrection(
                to: image,
                vertical: formula.perspectiveVertical,
                horizontal: formula.perspectiveHorizontal
            )
            workingExtent = image.extent
        }

        // 0B. 1-Tap Apple Auto Enhance Pro
        if formula.autoEnhance {
            let autoFilters = image.autoAdjustmentFilters(options: [.redEye: false])
            for filter in autoFilters {
                filter.setValue(image, forKey: kCIInputImageKey)
                if let out = filter.outputImage {
                    image = out.cropped(to: workingExtent)
                }
            }
        }

        // 0C. Noise Reduction (Night ISO Cleanup)
        if formula.noiseReduction > 0.005 {
            let nr = CIFilter.noiseReduction()
            nr.inputImage = image
            nr.noiseLevel = Float(0.01 + formula.noiseReduction * 0.08)
            nr.sharpness = Float(max(0.1, 0.5 - formula.noiseReduction * 0.2))
            if let out = nr.outputImage?.cropped(to: workingExtent) { image = out }
        }

        // 0D. Spot Healing Points (Clean small blemishes / dust / distractions)
        if !formula.spotHealPoints.isEmpty {
            image = applySpotHealing(to: image, extent: workingExtent, points: formula.spotHealPoints)
        }

        // 0E. Vision Face Landmarks Portrait Retouch (Skin Smooth + Bright Eyes + Rosy Tone)
        if !formula.portraitRetouch.isIdentity {
            image = applyVisionPortraitRetouch(to: image, extent: workingExtent, settings: formula.portraitRetouch)
        }

        // 0F. Dehaze (Atmospheric Clarity & Deep Black Recovery)
        if formula.dehaze > 0.005 {
            let dehazeCurve = ToneCurvePoints(
                p0: 0.0,
                p1: max(0.08, 0.25 - formula.dehaze * 0.08),
                p2: max(0.38, 0.50 - formula.dehaze * 0.05),
                p3: min(0.84, 0.75 + formula.dehaze * 0.03),
                p4: 1.0
            )
            image = applyToneCurve(image, points: dehazeCurve)
            let cc = CIFilter.colorControls()
            cc.inputImage = image
            cc.contrast = Float(1.0 + formula.dehaze * 0.22)
            cc.saturation = Float(1.0 + formula.dehaze * 0.18)
            if let out = cc.outputImage { image = out }
        }

        // 1. Exposure
        if abs(formula.exposure) > 0.001 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = image
            f.ev = Float(formula.exposure)
            if let out = f.outputImage { image = out }
        }

        // 2. White Balance
        if abs(formula.temperature) > 0.001 || abs(formula.tint) > 0.001 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = image
            let targetTemp = CGFloat(6500.0 - formula.temperature * 2400.0)
            let targetTint = CGFloat(formula.tint * 80.0)
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: targetTemp, y: targetTint)
            if let out = f.outputImage { image = out }
        }

        // 3. Highlights & Shadows
        if abs(formula.highlights) > 0.001 || abs(formula.shadows) > 0.001 {
            let f = CIFilter.highlightShadowAdjust()
            f.inputImage = image
            f.highlightAmount = Float(max(0.0, min(1.0, 1.0 - max(0.0, -formula.highlights) * 0.75)))
            f.shadowAmount = Float(max(-1.0, min(1.0, formula.shadows * 0.85)))
            if let out = f.outputImage { image = out }

            if formula.highlights > 0.01 {
                let lift = CIFilter.toneCurve()
                lift.inputImage = image
                lift.point0 = CGPoint(x: 0.0, y: 0.0)
                lift.point1 = CGPoint(x: 0.25, y: 0.25)
                lift.point2 = CGPoint(x: 0.50, y: 0.50)
                lift.point3 = CGPoint(x: 0.75, y: min(0.95, 0.75 + formula.highlights * 0.10))
                lift.point4 = CGPoint(x: 1.0, y: 1.0)
                if let out = lift.outputImage { image = out }
            }
        }

        // 4. Brightness, Contrast, Saturation
        if abs(formula.brightness) > 0.001 || abs(formula.contrast) > 0.001 || abs(formula.saturation) > 0.001 {
            let f = CIFilter.colorControls()
            f.inputImage = image
            f.brightness = Float(formula.brightness * 0.35)
            f.contrast = Float(max(0.25, 1.0 + formula.contrast * 0.45))
            f.saturation = Float(max(0.0, 1.0 + formula.saturation))
            if let out = f.outputImage { image = out }
        }

        // 5. Vibrance
        if abs(formula.vibrance) > 0.001 {
            let f = CIFilter.vibrance()
            f.inputImage = image
            f.amount = Float(formula.vibrance * 0.9)
            if let out = f.outputImage { image = out }
        }

        // 6. Whites, Blacks & Master RGB Tone Curve
        var masterCurve = formula.curves.master
        if abs(formula.blacks) > 0.001 {
            masterCurve.p0 = min(max(masterCurve.p0 + formula.blacks * 0.14, 0.0), 0.35)
            masterCurve.p1 = min(max(masterCurve.p1 + formula.blacks * 0.07, 0.02), 0.45)
        }
        if abs(formula.whites) > 0.001 {
            masterCurve.p4 = min(max(masterCurve.p4 + formula.whites * 0.12, 0.72), 1.0)
            masterCurve.p3 = min(max(masterCurve.p3 + formula.whites * 0.06, 0.55), 0.98)
        }
        if !masterCurve.isIdentity {
            image = applyToneCurve(image, points: masterCurve)
        }

        // 7. Per-Channel R/G/B Curves
        if !formula.curves.red.isIdentity || !formula.curves.green.isIdentity || !formula.curves.blue.isIdentity {
            image = applyPerChannelCurves(image, curves: formula.curves)
        }

        // 8. GPU 3D LUT for 8-Band HSL + Split Toning + Selective Color + Color Splash
        if !formula.hsl.isIdentity || !formula.splitToning.isIdentity || !formula.selectiveColor.isIdentity || formula.colorSplash.isEnabled {
            if let cubeData = buildColorCubeData(
                hsl: formula.hsl,
                splitToning: formula.splitToning,
                selective: formula.selectiveColor,
                colorSplash: formula.colorSplash
            ) {
                let cube = CIFilter.colorCubeWithColorSpace()
                cube.inputImage = image
                cube.cubeDimension = 24
                cube.cubeData = cubeData
                cube.colorSpace = srgbColorSpace
                if let out = cube.outputImage { image = out }
            }
        }

        // 9. Optional Imported External .cube 3D LUT & Flagship Camera Science 3D LUT (#41)
        if formula.cameraProfile != .none && formula.cameraProfileIntensity > 0.005 {
            image = applyFlagshipCameraProfileLUT(to: image, profile: formula.cameraProfile, intensity: formula.cameraProfileIntensity)
        }
        if let lut = customLUT, customLUTIntensity > 0.005 {
            let cube = CIFilter.colorCubeWithColorSpace()
            cube.inputImage = image
            cube.cubeDimension = Float(lut.dimension)
            cube.cubeData = lut.cubeData
            cube.colorSpace = srgbColorSpace
            if let lutOut = cube.outputImage {
                image = customLUTIntensity >= 0.995 ? lutOut : blend(overlay: lutOut, over: image, alpha: customLUTIntensity)
            }
        }

        // 10. Local Masking (Subject + Top Sky Linear Gradient)
        if !formula.masking.isIdentity {
            image = applyLocalMasking(to: image, extent: workingExtent, masking: formula.masking)
        }

        // 11. Monochrome / Sepia
        if formula.monochromeStrength > 0.002 {
            let mono = CIFilter.colorControls()
            mono.inputImage = image
            mono.saturation = 0.0
            if let monoOut = mono.outputImage {
                image = blend(overlay: monoOut, over: image, alpha: formula.monochromeStrength)
            }
        }
        if formula.sepiaStrength > 0.002 {
            let sepia = CIFilter.sepiaTone()
            sepia.inputImage = image
            sepia.intensity = Float(min(1.0, formula.sepiaStrength))
            if let out = sepia.outputImage { image = out }
        }

        // 12. Clarity & Sharpness
        if formula.clarity > 0.005 {
            let unsharp = CIFilter.unsharpMask()
            unsharp.inputImage = image
            unsharp.radius = 12.0
            unsharp.intensity = Float(formula.clarity * 0.55)
            if let out = unsharp.outputImage { image = out }
        } else if formula.clarity < -0.005 {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = image.clampedToExtent()
            blur.radius = Float(abs(formula.clarity) * 4.5)
            if let blurred = blur.outputImage?.cropped(to: workingExtent) {
                image = blend(overlay: blurred, over: image, alpha: abs(formula.clarity) * 0.35)
            }
        }
        if formula.sharpness > 0.005 {
            let sharp = CIFilter.sharpenLuminance()
            sharp.inputImage = image
            sharp.sharpness = Float(formula.sharpness * 1.1)
            sharp.radius = 1.6
            if let out = sharp.outputImage { image = out }
        }

        // 13. Soft Dreamy Glow
        if formula.softBlur > 0.005 {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = image.clampedToExtent()
            blur.radius = Float(4.0 + formula.softBlur * 10.0)
            if let glow = blur.outputImage?.cropped(to: workingExtent) {
                image = blend(overlay: glow, over: image, alpha: formula.softBlur * 0.42)
            }
        }

        // 14. Depth / Portrait Background Blur
        if formula.backgroundBlur > 0.01 {
            image = applyBackgroundBlur(
                to: image, extent: workingExtent, strength: formula.backgroundBlur,
                rawDataForDepth: rawDataForDepth, originalExtent: originalExtent
            )
        }

        // 15. Tilt-Shift Miniature Lens Blur, Vintage Lens Lab & Motion/Zoom Blur
        if !formula.tiltShift.isIdentity {
            image = applyTiltShift(to: image, extent: workingExtent, settings: formula.tiltShift)
        }
        if formula.vintageLensStyle != .none && formula.vintageLensIntensity > 0.005 {
            image = applyVintageLens(to: image, extent: workingExtent, style: formula.vintageLensStyle, intensity: formula.vintageLensIntensity)
        }
        if formula.motionBlurAmount > 0.005 {
            let mb = CIFilter.motionBlur()
            mb.inputImage = image.clampedToExtent()
            mb.radius = Float(formula.motionBlurAmount * 28.0)
            mb.angle = Float(formula.motionBlurAngle * .pi / 180.0)
            if let out = mb.outputImage?.cropped(to: workingExtent) { image = out }
        }
        if formula.zoomBlurAmount > 0.005 {
            let zb = CIFilter.zoomBlur()
            zb.inputImage = image.clampedToExtent()
            zb.center = CGPoint(x: workingExtent.midX, y: workingExtent.midY)
            zb.amount = Float(formula.zoomBlurAmount * 24.0)
            if let out = zb.outputImage?.cropped(to: workingExtent) { image = out }
        }
        if formula.photoRestoreAmount > 0.005 {
            image = applyRetroPhotoRestorer(to: image, extent: workingExtent, amount: formula.photoRestoreAmount)
        }
        if formula.vhsRetroAmount > 0.005 {
            image = applyVHSGlitchRetro(to: image, extent: workingExtent, amount: formula.vhsRetroAmount)
        }
        if formula.godRaysIntensity > 0.005 {
            image = applyVolumetricGodRays(to: image, extent: workingExtent, intensity: formula.godRaysIntensity, normX: formula.godRaysX, normY: formula.godRaysY)
        }
        if formula.prismFlareIntensity > 0.005 {
            image = applyPrismLensFlare(to: image, extent: workingExtent, intensity: formula.prismFlareIntensity)
        }

        // 16. Halation, Light Leak, Artistic Texture Overlay (Bokeh/Sun/Rain)
        if formula.halation > 0.005 {
            image = applyHalation(to: image, extent: workingExtent, amount: formula.halation)
        }
        if formula.lightLeakStyle != .none && formula.lightLeakIntensity > 0.005 {
            image = applyLightLeak(to: image, extent: workingExtent, style: formula.lightLeakStyle, intensity: formula.lightLeakIntensity)
        }
        if formula.textureOverlayStyle != .none && formula.textureOverlayIntensity > 0.005 {
            image = applyTextureOverlay(to: image, extent: workingExtent, style: formula.textureOverlayStyle, intensity: formula.textureOverlayIntensity)
        }

        // 17. Film Grain & Film Dust
        if formula.grain > 0.005 {
            image = applyFilmGrain(to: image, extent: workingExtent, amount: formula.grain)
        }
        if formula.filmDust > 0.005 {
            image = applyFilmDust(to: image, extent: workingExtent, amount: formula.filmDust)
        }

        // 18. Vignette
        if formula.vignette > 0.005 {
            let vig = CIFilter.vignette()
            vig.inputImage = image
            vig.intensity = Float(formula.vignette * 1.9)
            vig.radius = Float(1.5 - formula.vignette * 0.35)
            if let out = vig.outputImage { image = out }
        }

        return image.cropped(to: workingExtent)
    }

    // MARK: - Vintage Lens Lab (Anamorphic Blue Streak, Helios Swirl, Leica Glow, Lomo)

    private func applyVintageLens(to image: CIImage, extent: CGRect, style: VintageLensStyle, intensity: Double) -> CIImage {
        let amt = max(0.0, min(1.0, intensity))
        switch style {
        case .none:
            return image

        case .anamorphicBlue:
            // Extract bright highlights -> stretch horizontally with motion blur -> tint cinema blue -> screen blend!
            let hi = CIFilter.colorMatrix()
            hi.inputImage = image
            hi.rVector = CIVector(x: 1.8, y: 0, z: 0, w: 0)
            hi.gVector = CIVector(x: 0, y: 1.8, z: 0, w: 0)
            hi.bVector = CIVector(x: 0, y: 0, z: 1.8, w: 0)
            hi.biasVector = CIVector(x: -1.45, y: -1.45, z: -1.45, w: 0)

            let streak = CIFilter.motionBlur()
            streak.inputImage = hi.outputImage?.clampedToExtent()
            streak.radius = Float(24.0 + amt * 65.0)
            streak.angle = 0.0

            let tint = CIFilter.colorMatrix()
            tint.inputImage = streak.outputImage?.cropped(to: extent)
            tint.rVector = CIVector(x: 0.18, y: 0, z: 0, w: 0)
            tint.gVector = CIVector(x: 0, y: 0.62, z: 0, w: 0)
            tint.bVector = CIVector(x: 0, y: 0, z: 1.35, w: 0)
            tint.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(amt * 0.92))

            let screen = CIFilter.screenBlendMode()
            screen.inputImage = tint.outputImage
            screen.backgroundImage = image
            return screen.outputImage?.cropped(to: extent) ?? image

        case .heliosSwirl:
            // Classic Helios 44-2 swirly bokeh around a crisp subject center!
            let minSide = Float(min(extent.width, extent.height))
            let twirl = CIFilter.twirlDistortion()
            twirl.inputImage = image.clampedToExtent()
            twirl.center = CGPoint(x: extent.midX, y: extent.midY)
            twirl.radius = minSide * 0.62
            twirl.angle = Float(amt * 0.55)

            let blur = CIFilter.gaussianBlur()
            blur.inputImage = (twirl.outputImage ?? image).clampedToExtent()
            blur.radius = Float(4.0 + amt * 12.0)
            guard let swirled = blur.outputImage?.cropped(to: extent) else { return image }

            // Radial mask keeping center tack sharp, edges swirling smoothly
            let mask = CIFilter.radialGradient()
            mask.center = CGPoint(x: extent.midX, y: extent.midY)
            mask.radius0 = minSide * 0.24
            mask.radius1 = minSide * 0.56
            mask.color0 = CIColor.black
            mask.color1 = CIColor.white

            let comp = CIFilter.blendWithMask()
            comp.inputImage = swirled
            comp.backgroundImage = image
            comp.maskImage = mask.outputImage?.cropped(to: extent)
            return comp.outputImage?.cropped(to: extent) ?? image

        case .leicaGlow:
            // Iconic Noctilux subtle dreamy highlight bloom + gentle micro-contrast
            let bloom = CIFilter.bloom()
            bloom.inputImage = image.clampedToExtent()
            bloom.radius = Float(10.0 + amt * 18.0)
            bloom.intensity = Float(amt * 0.58)
            var out = bloom.outputImage?.cropped(to: extent) ?? image
            let vig = CIFilter.vignette()
            vig.inputImage = out
            vig.intensity = Float(amt * 0.65)
            vig.radius = 1.65
            if let v = vig.outputImage?.cropped(to: extent) { out = v }
            return out

        case .lomoVignette:
            // Lomo LC-A punchy saturation, warm contrast + deep artistic tunnel vignette
            let cc = CIFilter.colorControls()
            cc.inputImage = image
            cc.contrast = Float(1.0 + amt * 0.28)
            cc.saturation = Float(1.0 + amt * 0.35)
            var out = cc.outputImage ?? image
            let vig = CIFilter.vignette()
            vig.inputImage = out
            vig.intensity = Float(amt * 2.15)
            vig.radius = Float(1.35 - amt * 0.30)
            if let v = vig.outputImage?.cropped(to: extent) { out = v }
            return out
        }
    }

    // MARK: - #34 Retro Photo Restorer (Denoise + Faded Contrast Recovery + Micro-Sharpen)

    private func applyRetroPhotoRestorer(to image: CIImage, extent: CGRect, amount: Double) -> CIImage {
        let amt = max(0.0, min(1.0, amount))
        var out = image
        let nr = CIFilter.noiseReduction()
        nr.inputImage = out
        nr.noiseLevel = Float(0.018 + amt * 0.045)
        nr.sharpness = Float(0.45 + amt * 0.45)
        if let clean = nr.outputImage?.cropped(to: extent) { out = clean }

        // Recover faded blacks & washed highlights
        let restoreCurve = ToneCurvePoints(
            p0: 0.0,
            p1: max(0.14, 0.25 - amt * 0.08),
            p2: 0.50,
            p3: min(0.84, 0.75 + amt * 0.06),
            p4: 1.0
        )
        out = applyToneCurve(out, points: restoreCurve)

        let cc = CIFilter.colorControls()
        cc.inputImage = out
        cc.contrast = Float(1.0 + amt * 0.18)
        cc.saturation = Float(1.0 + amt * 0.22)
        if let boosted = cc.outputImage?.cropped(to: extent) { out = boosted }

        let sharp = CIFilter.unsharpMask()
        sharp.inputImage = out
        sharp.radius = 2.4
        sharp.intensity = Float(amt * 0.85)
        return sharp.outputImage?.cropped(to: extent) ?? out
    }

    // MARK: - #33 VHS 90s / Glitch RGB Chromatic Aberration & CRT Scanlines

    private func applyVHSGlitchRetro(to image: CIImage, extent: CGRect, amount: Double) -> CIImage {
        let amt = max(0.0, min(1.0, amount))
        let shift = CGFloat(max(2.0, min(extent.width, extent.height) * 0.011 * amt))

        // RGB Chromatic Aberration split
        let rCh = isolateChannel(image.transformed(by: CGAffineTransform(translationX: shift, y: 0)), r: 1, g: 0, b: 0)
        let gCh = isolateChannel(image, r: 0, g: 1, b: 0)
        let bCh = isolateChannel(image.transformed(by: CGAffineTransform(translationX: -shift, y: 0)), r: 0, g: 0, b: 1)

        let rg = CIFilter.additionCompositing()
        rg.inputImage = rCh
        rg.backgroundImage = gCh
        let rgb = CIFilter.additionCompositing()
        rgb.inputImage = bCh
        rgb.backgroundImage = rg.outputImage ?? image
        var out = rgb.outputImage?.cropped(to: extent) ?? image

        // Retro CRT horizontal scanlines
        let stripes = CIFilter.stripesGenerator()
        stripes.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: CGFloat(0.28 * amt))
        stripes.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0.0)
        stripes.width = Float(max(2.0, extent.height / 240.0))
        if let lines = stripes.outputImage?.transformed(by: CGAffineTransform(rotationAngle: .pi / 2.0)).cropped(to: extent) {
            let over = CIFilter.sourceOverCompositing()
            over.inputImage = lines
            over.backgroundImage = out
            if let scanned = over.outputImage?.cropped(to: extent) { out = scanned }
        }

        // Subtle VHS color bleed & tape grain
        let grain = applyFilmGrain(to: out, extent: extent, amount: amt * 0.55)
        return grain.cropped(to: extent)
    }

    // MARK: - #40 Cinema ARRI / RED False Color IRE Exposure Map (Real-time GPU LUT)

    private lazy var falseColorCubeData: Data? = {
        let dim = 16
        var cube = [Float](repeating: 0, count: dim * dim * dim * 4)
        var i = 0
        for b in 0..<dim {
            let bf = Float(b) / Float(dim - 1)
            for g in 0..<dim {
                let gf = Float(g) / Float(dim - 1)
                for r in 0..<dim {
                    let rf = Float(r) / Float(dim - 1)
                    let ire = (0.2126 * rf + 0.7152 * gf + 0.0722 * bf) * 100.0
                    let rgb: (Float, Float, Float)
                    if ire < 5.0 {
                        rgb = (0.45, 0.08, 0.85) // Crushed blacks -> Deep Violet
                    } else if ire < 18.0 {
                        rgb = (0.12, 0.35, 0.92) // Deep shadows -> Cobalt Blue
                    } else if ire < 42.0 {
                        rgb = (ire / 100.0, ire / 100.0, ire / 100.0) // Neutral gray
                    } else if ire < 54.0 {
                        rgb = (0.16, 0.82, 0.32) // Middle gray 45-52 IRE -> ARRI Green
                    } else if ire < 66.0 {
                        rgb = (0.96, 0.55, 0.72) // Ideal Skin Tone 55-65 IRE -> Cinema Pink
                    } else if ire < 84.0 {
                        rgb = (ire / 100.0, ire / 100.0, ire / 100.0) // Bright neutral
                    } else if ire < 94.0 {
                        rgb = (0.98, 0.84, 0.14) // Near highlight clip -> Warning Yellow
                    } else {
                        rgb = (0.95, 0.12, 0.12) // Clipped highlights -> Pure Red
                    }
                    cube[i] = rgb.0; cube[i + 1] = rgb.1; cube[i + 2] = rgb.2; cube[i + 3] = 1.0
                    i += 4
                }
            }
        }
        return Data(bytes: cube, count: cube.count * MemoryLayout<Float>.size)
    }()

    private func applyCinemaFalseColorIRE(to image: CIImage, extent: CGRect) -> CIImage {
        guard let data = falseColorCubeData else { return image }
        let cube = CIFilter.colorCubeWithColorSpace()
        cube.inputImage = image
        cube.cubeDimension = 16
        cube.cubeData = data
        cube.colorSpace = srgbColorSpace
        return cube.outputImage?.cropped(to: extent) ?? image
    }

    // MARK: - #20 Vision AI Horizon Auto-Straighten Angle Detector

    func detectHorizonStraightenDegrees(for image: UIImage) -> Double? {
        let norm = ImageUtilities.normalizedOrientation(image)
        guard let cg = norm.cgImage else { return nil }
        let req = VNDetectHorizonRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        guard let obs = req.results?.first, obs.confidence > 0.25 else { return nil }
        let deg = Double(obs.angle) * 180.0 / .pi
        return max(-25.0, min(25.0, deg))
    }

    // MARK: - #41 Flagship Camera Science 3D LUT Emulations (24x24x24 GPU Cube Cache)

    private var cameraProfileLUTCache: [FlagshipCameraProfile: Data] = [:]
    private let profileCacheLock = NSLock()

    private func applyFlagshipCameraProfileLUT(to image: CIImage, profile: FlagshipCameraProfile, intensity: Double) -> CIImage {
        profileCacheLock.lock()
        var cubeData = cameraProfileLUTCache[profile]
        profileCacheLock.unlock()

        if cubeData == nil {
            let built = buildFlagshipCameraCube(profile: profile)
            profileCacheLock.lock()
            cameraProfileLUTCache[profile] = built
            profileCacheLock.unlock()
            cubeData = built
        }
        guard let cubeData else { return image }
        let cube = CIFilter.colorCubeWithColorSpace()
        cube.inputImage = image
        cube.cubeDimension = 20
        cube.cubeData = cubeData
        cube.colorSpace = srgbColorSpace
        guard let graded = cube.outputImage else { return image }
        let amt = max(0.0, min(1.0, intensity))
        return amt >= 0.995 ? graded : blend(overlay: graded, over: image, alpha: amt)
    }

    private func buildFlagshipCameraCube(profile: FlagshipCameraProfile) -> Data {
        let dim = 20
        var cube = [Float](repeating: 0, count: dim * dim * dim * 4)
        var idx = 0
        for bI in 0..<dim {
            let bf = Double(bI) / Double(dim - 1)
            for gI in 0..<dim {
                let gf = Double(gI) / Double(dim - 1)
                for rI in 0..<dim {
                    let rf = Double(rI) / Double(dim - 1)
                    var r = rf, g = gf, b = bf
                    let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b

                    switch profile {
                    case .none:
                        break
                    case .fujiClassicChrome:
                        // Iconic Fujifilm Classic Chrome: muted deep greens, cyan-shifted blues, punchy documentary shadows, warm ivory highlights
                        let s = 1.0 - 0.14 * smoothstep(luma)
                        r = luma + (r - luma) * (s + 0.05)
                        g = luma + (g - luma) * (s - 0.08)
                        b = luma + (b - luma) * (s + 0.04)
                        // Cyan shift in blues & subtle filmic contrast S-curve
                        if b > r && b > g * 0.9 { g += (b - r) * 0.14; b -= (b - r) * 0.04 }
                        r = pow(max(0, r), 1.06) + 0.015 * luma
                        g = pow(max(0, g), 1.08) + 0.010 * luma
                        b = pow(max(0, b), 1.09) - 0.012 * (1.0 - luma)
                    case .fujiClassicNeg:
                        // Fujifilm Classic Negative: emerald-teal shadows, rich crimson reds, warm golden highlights
                        let shW = pow(1.0 - luma, 1.8)
                        let hiW = pow(luma, 1.6)
                        r = r * 1.06 - 0.03 * shW + 0.03 * hiW
                        g = g * 1.02 + 0.025 * shW + 0.01 * hiW
                        b = b * 0.96 + 0.035 * shW - 0.03 * hiW
                        // High midtone contrast pop
                        r = r + 0.08 * sin((r - 0.5) * .pi)
                        g = g + 0.06 * sin((g - 0.5) * .pi)
                        b = b + 0.05 * sin((b - 0.5) * .pi)
                    case .leicaM11:
                        // Leica M11 Look: deep velvet blacks, rich crimson & gold micro-contrast, luminous skin highlights
                        r = pow(max(0, r), 1.12) * 1.05
                        g = pow(max(0, g), 1.14) * 1.02
                        b = pow(max(0, b), 1.16) * 0.99
                        let hiRoll = pow(luma, 2.2) * 0.04
                        r += hiRoll; g += hiRoll * 0.85; b += hiRoll * 0.55
                    case .ricohGRPositive:
                        // Ricoh GR IIIx Positive Film: street-photography punchy saturation, deep contrasty blacks, cool crisp highlights
                        let sat = 1.24
                        r = luma + (r - luma) * sat
                        g = luma + (g - luma) * sat
                        b = luma + (b - luma) * sat
                        r = pow(max(0, min(1, r)), 1.15)
                        g = pow(max(0, min(1, g)), 1.13)
                        b = pow(max(0, min(1, b)), 1.09) + 0.015 * (1.0 - luma)
                    case .hasselbladNatural:
                        // Hasselblad HNCS: extraordinarily smooth skin transition, natural olive-emerald foliage, clean neutral grays
                        if g > r && g > b { r += (g - r) * 0.08; b -= (g - b) * 0.04 }
                        if r > g && g > b { g += (r - b) * 0.04 } // creamy skin tones
                        let hiSmooth = luma > 0.78 ? (luma - 0.78) * 0.12 : 0.0
                        r -= hiSmooth * 0.3; g -= hiSmooth * 0.25; b -= hiSmooth * 0.2
                    case .kodakPortra400:
                        // Kodak Portra 400: lifted pastel shadows, warm peach skin tones, airy warm highlights, gentle saturation
                        let lift = 0.032 * pow(1.0 - luma, 2.0)
                        r = r * 0.98 + lift * 1.15 + 0.025 * luma
                        g = g * 0.97 + lift * 1.05 + 0.015 * luma
                        b = b * 0.95 + lift * 1.25 - 0.015 * luma
                        let sat = 0.94
                        let nl = 0.2126 * r + 0.7152 * g + 0.0722 * b
                        r = nl + (r - nl) * sat
                        g = nl + (g - nl) * sat
                        b = nl + (b - nl) * sat
                    }

                    cube[idx] = Float(max(0, min(1, r)))
                    cube[idx + 1] = Float(max(0, min(1, g)))
                    cube[idx + 2] = Float(max(0, min(1, b)))
                    cube[idx + 3] = 1.0
                    idx += 4
                }
            }
        }
        return Data(bytes: cube, count: cube.count * MemoryLayout<Float>.size)
    }

    // MARK: - #43 Physical Volumetric God Rays & Rainbow Prism Flare

    private func applyVolumetricGodRays(to image: CIImage, extent: CGRect, intensity: Double, normX: Double, normY: Double) -> CIImage {
        let amt = max(0.0, min(1.0, intensity))
        let lightPt = CGPoint(x: extent.minX + CGFloat(normX) * extent.width, y: extent.minY + CGFloat(normY) * extent.height)

        // 1. Extract real bright sky/window gaps from the photo & stretch radially into volumetric light shafts!
        let hiExtract = CIFilter.colorMatrix()
        hiExtract.inputImage = image
        hiExtract.rVector = CIVector(x: 1.9, y: 0, z: 0, w: 0)
        hiExtract.gVector = CIVector(x: 0, y: 1.7, z: 0, w: 0)
        hiExtract.bVector = CIVector(x: 0, y: 0, z: 1.3, w: 0)
        hiExtract.biasVector = CIVector(x: -1.15, y: -1.15, z: -1.15, w: 0)

        let shafts = CIFilter.zoomBlur()
        shafts.inputImage = hiExtract.outputImage?.clampedToExtent()
        shafts.center = lightPt
        shafts.amount = Float(28.0 + amt * 62.0)

        // 2. Warm solar core scatter using CISunbeamsGenerator
        let beams = CIFilter.sunbeamsGenerator()
        beams.center = lightPt
        beams.color = CIColor(red: 1.0, green: 0.84, blue: 0.52, alpha: CGFloat(0.45 * amt))
        beams.sunRadius = Float(min(extent.width, extent.height) * 0.06)
        beams.maxStriationRadius = 2.6
        beams.striationStrength = Float(0.35 + amt * 0.45)
        beams.striationContrast = 1.25
        beams.time = 0.2

        var out = image
        if let shaftCI = shafts.outputImage?.cropped(to: extent) {
            let tint = CIFilter.colorMatrix()
            tint.inputImage = shaftCI
            tint.rVector = CIVector(x: 1.15, y: 0, z: 0, w: 0)
            tint.gVector = CIVector(x: 0, y: 0.92, z: 0, w: 0)
            tint.bVector = CIVector(x: 0, y: 0, z: 0.58, w: 0)
            tint.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(amt * 0.88))
            let screen = CIFilter.screenBlendMode()
            screen.inputImage = tint.outputImage
            screen.backgroundImage = out
            if let s = screen.outputImage?.cropped(to: extent) { out = s }
        }
        if let sunCI = beams.outputImage?.cropped(to: extent) {
            let screen = CIFilter.screenBlendMode()
            screen.inputImage = sunCI
            screen.backgroundImage = out
            if let s = screen.outputImage?.cropped(to: extent) { out = s }
        }
        return out
    }

    private func applyPrismLensFlare(to image: CIImage, extent: CGRect, intensity: Double) -> CIImage {
        let amt = CGFloat(max(0.0, min(1.0, intensity)))
        let w = extent.width, h = extent.height
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0; fmt.opaque = false
        let rw = min(640, max(240, w))
        let rh = rw * (h / max(1, w))
        let prismUI = UIGraphicsImageRenderer(size: CGSize(width: rw, height: rh), format: fmt).image { ctx in
            let cg = ctx.cgContext
            let colors: [CGColor] = [
                UIColor(red: 1.0, green: 0.25, blue: 0.35, alpha: 0.0).cgColor,
                UIColor(red: 1.0, green: 0.35, blue: 0.25, alpha: 0.55 * amt).cgColor,
                UIColor(red: 1.0, green: 0.85, blue: 0.22, alpha: 0.50 * amt).cgColor,
                UIColor(red: 0.20, green: 0.95, blue: 0.65, alpha: 0.45 * amt).cgColor,
                UIColor(red: 0.22, green: 0.58, blue: 1.0, alpha: 0.52 * amt).cgColor,
                UIColor(red: 0.72, green: 0.28, blue: 1.0, alpha: 0.0).cgColor
            ]
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0.0, 0.22, 0.40, 0.58, 0.78, 1.0]) {
                // Diagonal rainbow crystal prism streak across upper-left & lower-right edge
                cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: rh * 0.08), end: CGPoint(x: rw * 0.48, y: rh * 0.46), options: [])
                cg.drawLinearGradient(grad, start: CGPoint(x: rw, y: rh * 0.88), end: CGPoint(x: rw * 0.58, y: rh * 0.54), options: [])
            }
        }
        guard let pCG = prismUI.cgImage else { return image }
        let pCI = CIImage(cgImage: pCG)
            .transformed(by: CGAffineTransform(scaleX: w / rw, y: h / rh))
            .transformed(by: CGAffineTransform(translationX: extent.origin.x, y: extent.origin.y))
        let screen = CIFilter.screenBlendMode()
        screen.inputImage = pCI
        screen.backgroundImage = image
        return screen.outputImage?.cropped(to: extent) ?? image
    }

    // MARK: - Perspective Correction (Architecture Straighten)

    private func applyPerspectiveCorrection(to image: CIImage, vertical: Double, horizontal: Double) -> CIImage {
        let ext = image.extent
        let w = ext.width
        let h = ext.height
        let vx = CGFloat(vertical) * w * 0.14
        let hy = CGFloat(horizontal) * h * 0.14

        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = image
        filter.topLeft = CGPoint(x: ext.minX + max(0, vx), y: ext.maxY - max(0, hy))
        filter.topRight = CGPoint(x: ext.maxX - max(0, vx), y: ext.maxY - max(0, -hy))
        filter.bottomLeft = CGPoint(x: ext.minX + max(0, -vx), y: ext.minY + max(0, hy))
        filter.bottomRight = CGPoint(x: ext.maxX - max(0, -vx), y: ext.minY + max(0, -hy))

        guard let corrected = filter.outputImage else { return image }
        return corrected.transformed(by: CGAffineTransform(translationX: -corrected.extent.origin.x, y: -corrected.extent.origin.y))
    }

    // MARK: - Spot Healing Brush

    private func applySpotHealing(to image: CIImage, extent: CGRect, points: [SpotHealPoint]) -> CIImage {
        var current = image
        let minSide = min(extent.width, extent.height)

        for pt in points {
            let cx = extent.minX + CGFloat(pt.normalizedX) * extent.width
            let cy = extent.minY + (1.0 - CGFloat(pt.normalizedY)) * extent.height
            let radius = max(8.0, CGFloat(pt.radiusFraction) * minSide)

            let blur = CIFilter.gaussianBlur()
            blur.inputImage = current.clampedToExtent()
            blur.radius = Float(radius * 0.85)
            guard let smoothPatch = blur.outputImage?.cropped(to: extent) else { continue }

            let mask = CIFilter.radialGradient()
            mask.center = CGPoint(x: cx, y: cy)
            mask.radius0 = Float(radius * 0.45)
            mask.radius1 = Float(radius * 1.15)
            mask.color0 = CIColor.white
            mask.color1 = CIColor.black
            guard let maskImg = mask.outputImage?.cropped(to: extent) else { continue }

            let comp = CIFilter.blendWithMask()
            comp.inputImage = smoothPatch
            comp.backgroundImage = current
            comp.maskImage = maskImg
            if let out = comp.outputImage?.cropped(to: extent) {
                current = out
            }
        }
        return current
    }

    // MARK: - Vision Face Landmarks Portrait Retouch

    private func applyVisionPortraitRetouch(to image: CIImage, extent: CGRect, settings: PortraitRetouchSettings) -> CIImage {
        guard let cg = ciContext.createCGImage(image, from: extent) else { return image }
        let req = VNDetectFaceLandmarksRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        guard let faces = req.results, !faces.isEmpty else { return image }

        var working = image

        // 1. Skin Smooth & Rosy Tone inside Face bounding ellipses
        if settings.skinSmooth > 0.005 || settings.rosySkin > 0.005 {
            var smoothed = working
            if settings.skinSmooth > 0.005 {
                let nr = CIFilter.noiseReduction()
                nr.inputImage = smoothed
                nr.noiseLevel = Float(0.02 + settings.skinSmooth * 0.06)
                nr.sharpness = 0.25
                if let o = nr.outputImage?.cropped(to: extent) { smoothed = o }

                let soft = CIFilter.gaussianBlur()
                soft.inputImage = smoothed.clampedToExtent()
                soft.radius = Float(1.5 + settings.skinSmooth * 3.8)
                if let b = soft.outputImage?.cropped(to: extent) {
                    smoothed = blend(overlay: b, over: smoothed, alpha: settings.skinSmooth * 0.45)
                }
            }
            if settings.rosySkin > 0.005 {
                let tint = CIFilter.temperatureAndTint()
                tint.inputImage = smoothed
                tint.neutral = CIVector(x: 6500, y: 0)
                tint.targetNeutral = CIVector(x: CGFloat(6500 - settings.rosySkin * 450), y: CGFloat(settings.rosySkin * 24))
                if let o = tint.outputImage?.cropped(to: extent) { smoothed = o }
            }

            for face in faces {
                let bb = face.boundingBox
                let cx = extent.minX + bb.midX * extent.width
                let cy = extent.minY + bb.midY * extent.height
                let rad = max(12.0, max(bb.width * extent.width, bb.height * extent.height) * 0.48)

                let mask = CIFilter.radialGradient()
                mask.center = CGPoint(x: cx, y: cy)
                mask.radius0 = Float(rad * 0.45)
                mask.radius1 = Float(rad)
                mask.color0 = CIColor.white
                mask.color1 = CIColor.black
                if let mImg = mask.outputImage?.cropped(to: extent) {
                    let comp = CIFilter.blendWithMask()
                    comp.inputImage = smoothed
                    comp.backgroundImage = working
                    comp.maskImage = mImg
                    if let out = comp.outputImage?.cropped(to: extent) { working = out }
                }
            }
        }

        // 2. Eye Brighten & Clarity Lift at Vision leftEye / rightEye landmarks
        if settings.eyeBrighten > 0.005 {
            let brightened: CIImage = {
                let exp = CIFilter.exposureAdjust()
                exp.inputImage = working
                exp.ev = Float(settings.eyeBrighten * 0.55)
                let base = exp.outputImage ?? working
                let sh = CIFilter.sharpenLuminance()
                sh.inputImage = base
                sh.sharpness = Float(settings.eyeBrighten * 0.9)
                return sh.outputImage?.cropped(to: extent) ?? base
            }()

            for face in faces {
                let bb = face.boundingBox
                let eyeRegions = [face.landmarks?.leftEye, face.landmarks?.rightEye].compactMap { $0 }
                for eye in eyeRegions where eye.pointCount > 0 {
                    let pts = eye.normalizedPoints
                    let avgX = pts.reduce(0.0) { $0 + Double($1.x) } / Double(pts.count)
                    let avgY = pts.reduce(0.0) { $0 + Double($1.y) } / Double(pts.count)
                    let cx = extent.minX + (bb.origin.x + CGFloat(avgX) * bb.width) * extent.width
                    let cy = extent.minY + (bb.origin.y + CGFloat(avgY) * bb.height) * extent.height
                    let eyeRad = max(6.0, bb.width * extent.width * 0.14)

                    let mask = CIFilter.radialGradient()
                    mask.center = CGPoint(x: cx, y: cy)
                    mask.radius0 = Float(eyeRad * 0.35)
                    mask.radius1 = Float(eyeRad)
                    mask.color0 = CIColor.white
                    mask.color1 = CIColor.black
                    if let mImg = mask.outputImage?.cropped(to: extent) {
                        let comp = CIFilter.blendWithMask()
                        comp.inputImage = brightened
                        comp.backgroundImage = working
                        comp.maskImage = mImg
                        if let out = comp.outputImage?.cropped(to: extent) { working = out }
                    }
                }
            }
        }

        return working
    }

    // MARK: - Tilt-Shift Miniature Lens Blur

    private func applyTiltShift(to image: CIImage, extent: CGRect, settings: TiltShiftSettings) -> CIImage {
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = image.clampedToExtent()
        blur.radius = Float(4.0 + settings.strength * 14.0)
        guard let blurred = blur.outputImage?.cropped(to: extent) else { return image }

        let centerY = extent.minY + (1.0 - CGFloat(settings.focusY)) * extent.height
        let bandHalf = extent.height * 0.14

        // Top blur mask
        let topGrad = CIFilter.linearGradient()
        topGrad.point0 = CGPoint(x: extent.midX, y: centerY + bandHalf * 2.2)
        topGrad.point1 = CGPoint(x: extent.midX, y: centerY + bandHalf * 0.6)
        topGrad.color0 = CIColor.white
        topGrad.color1 = CIColor.black

        // Bottom blur mask
        let botGrad = CIFilter.linearGradient()
        botGrad.point0 = CGPoint(x: extent.midX, y: centerY - bandHalf * 2.2)
        botGrad.point1 = CGPoint(x: extent.midX, y: centerY - bandHalf * 0.6)
        botGrad.color0 = CIColor.white
        botGrad.color1 = CIColor.black

        guard let topM = topGrad.outputImage?.cropped(to: extent),
              let botM = botGrad.outputImage?.cropped(to: extent) else { return image }

        let add = CIFilter.maximumCompositing()
        add.inputImage = topM
        add.backgroundImage = botM
        guard let fullMask = add.outputImage?.cropped(to: extent) else { return image }

        let comp = CIFilter.blendWithMask()
        comp.inputImage = blurred
        comp.backgroundImage = image
        comp.maskImage = fullMask
        return comp.outputImage?.cropped(to: extent) ?? image
    }

    // MARK: - Artistic Texture Overlays (Night Bokeh, Dappled Sunlight, Rain Glass)

    private func applyTextureOverlay(to image: CIImage, extent: CGRect, style: TextureOverlayStyle, intensity: Double) -> CIImage {
        let w = Int(max(240, min(800, extent.width)))
        let h = Int(max(240, min(800, extent.height)))
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = false

        let overlayUI = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { ctx in
            let cg = ctx.cgContext
            var seed: UInt64 = 123456789
            func rand() -> CGFloat {
                seed = (seed &* 6364136223846793005) &+ 1442695040888963407
                return CGFloat((seed >> 33) & 0xFFFF) / 65535.0
            }

            switch style {
            case .none:
                break
            case .nightBokeh:
                let colors = [
                    UIColor(red: 1.0, green: 0.78, blue: 0.35, alpha: 1),
                    UIColor(red: 0.98, green: 0.42, blue: 0.56, alpha: 1),
                    UIColor(red: 0.35, green: 0.85, blue: 0.98, alpha: 1),
                    UIColor(red: 1.0, green: 0.92, blue: 0.74, alpha: 1)
                ]
                for i in 0..<28 {
                    let r = CGFloat(w) * (0.025 + rand() * 0.085)
                    let x = rand() * CGFloat(w)
                    let y = rand() * CGFloat(h)
                    let col = colors[i % colors.count].withAlphaComponent((0.12 + rand() * 0.28) * CGFloat(intensity))
                    col.setFill()
                    cg.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                }
            case .dappledSunlight:
                // Diagonal warm golden sunbeams across frame
                cg.saveGState()
                cg.rotate(by: -0.35)
                for i in 0..<6 {
                    let y = CGFloat(i) * CGFloat(h) * 0.22
                    let beamH = CGFloat(h) * (0.06 + rand() * 0.07)
                    UIColor(red: 1.0, green: 0.88, blue: 0.62, alpha: 0.26 * CGFloat(intensity)).setFill()
                    cg.fill(CGRect(x: -CGFloat(w) * 0.3, y: y, width: CGFloat(w) * 1.8, height: beamH))
                }
                cg.restoreGState()
            case .rainGlass:
                // Delicate translucent glass rain droplets & streaks
                for _ in 0..<65 {
                    let x = rand() * CGFloat(w)
                    let y = rand() * CGFloat(h)
                    let r = 1.8 + rand() * 5.2
                    UIColor(white: 1.0, alpha: (0.14 + rand() * 0.28) * CGFloat(intensity)).setFill()
                    cg.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r * (1.2 + rand() * 0.6)))
                }
            }
        }

        guard let oCG = overlayUI.cgImage else { return image }
        var oCI = CIImage(cgImage: oCG)
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = oCI
        blur.radius = style == .dappledSunlight ? 18.0 : (style == .nightBokeh ? 4.5 : 1.2)
        if let b = blur.outputImage?.cropped(to: oCI.extent) { oCI = b }

        oCI = oCI
            .transformed(by: CGAffineTransform(scaleX: extent.width / CGFloat(w), y: extent.height / CGFloat(h)))
            .transformed(by: CGAffineTransform(translationX: extent.origin.x, y: extent.origin.y))

        let screen = CIFilter.screenBlendMode()
        screen.inputImage = oCI
        screen.backgroundImage = image
        return screen.outputImage?.cropped(to: extent) ?? image
    }

    // MARK: - Local Masking, Halation, Light Leak, Film Dust, Live Overlays

    private func applyLocalMasking(to image: CIImage, extent: CGRect, masking: LocalMaskingSettings) -> CIImage {
        var out = image
        if !masking.skyGradient.isIdentity {
            let gradedSky = applyMaskLayerGrades(to: out, adj: masking.skyGradient)
            let grad = CIFilter.linearGradient()
            grad.point0 = CGPoint(x: extent.midX, y: extent.maxY)
            grad.point1 = CGPoint(x: extent.midX, y: extent.maxY - extent.height * CGFloat(max(0.15, min(0.9, masking.skyFeather))))
            grad.color0 = CIColor.white
            grad.color1 = CIColor.black
            if let maskCI = grad.outputImage?.cropped(to: extent) {
                let comp = CIFilter.blendWithMask()
                comp.inputImage = gradedSky
                comp.backgroundImage = out
                comp.maskImage = maskCI
                if let blended = comp.outputImage { out = blended }
            }
        }
        if !masking.subject.isIdentity {
            let gradedSubject = applyMaskLayerGrades(to: out, adj: masking.subject)
            var subjectMask: CIImage? = nil
            if let cgImg = ciContext.createCGImage(out, from: extent) {
                let req = VNGeneratePersonSegmentationRequest()
                req.qualityLevel = .fast
                req.outputPixelFormat = kCVPixelFormatType_OneComponent8
                try? VNImageRequestHandler(cgImage: cgImg, options: [:]).perform([req])
                if let pb = req.results?.first?.pixelBuffer {
                    let rawMask = CIImage(cvPixelBuffer: pb)
                    let sx = extent.width / max(1, rawMask.extent.width)
                    let sy = extent.height / max(1, rawMask.extent.height)
                    subjectMask = rawMask.transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: extent)
                }
            }
            if subjectMask == nil {
                let rad = CIFilter.radialGradient()
                rad.center = CGPoint(x: extent.midX, y: extent.midY)
                rad.radius0 = Float(min(extent.width, extent.height) * 0.22)
                rad.radius1 = Float(min(extent.width, extent.height) * 0.56)
                rad.color0 = CIColor.white
                rad.color1 = CIColor.black
                subjectMask = rad.outputImage?.cropped(to: extent)
            }
            if let mask = subjectMask {
                let comp = CIFilter.blendWithMask()
                comp.inputImage = gradedSubject
                comp.backgroundImage = out
                comp.maskImage = mask
                if let blended = comp.outputImage { out = blended }
            }
        }
        return out
    }

    private func applyMaskLayerGrades(to input: CIImage, adj: MaskLayerAdjustment) -> CIImage {
        var img = input
        if abs(adj.exposure) > 0.005 {
            let f = CIFilter.exposureAdjust(); f.inputImage = img; f.ev = Float(adj.exposure)
            if let o = f.outputImage { img = o }
        }
        if abs(adj.contrast) > 0.005 || abs(adj.saturation) > 0.005 {
            let f = CIFilter.colorControls(); f.inputImage = img
            f.contrast = Float(max(0.3, 1.0 + adj.contrast * 0.45))
            f.saturation = Float(max(0.0, 1.0 + adj.saturation))
            if let o = f.outputImage { img = o }
        }
        if abs(adj.temperature) > 0.005 {
            let f = CIFilter.temperatureAndTint(); f.inputImage = img
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: CGFloat(6500.0 - adj.temperature * 2000.0), y: 0)
            if let o = f.outputImage { img = o }
        }
        return img
    }

    private func applyHalation(to image: CIImage, extent: CGRect, amount: Double) -> CIImage {
        let clamp = CIFilter.colorMatrix()
        clamp.inputImage = image
        clamp.rVector = CIVector(x: 4.0, y: 0, z: 0, w: 0)
        clamp.gVector = CIVector(x: 0, y: 4.0, z: 0, w: 0)
        clamp.bVector = CIVector(x: 0, y: 0, z: 4.0, w: 0)
        clamp.biasVector = CIVector(x: -3.2, y: -3.2, z: -3.2, w: 0)
        guard let hiOnly = clamp.outputImage?.cropped(to: extent) else { return image }

        let tint = CIFilter.colorMatrix()
        tint.inputImage = hiOnly
        tint.rVector = CIVector(x: 1.0, y: 0.4, z: 0.2, w: 0)
        tint.gVector = CIVector(x: 0.22, y: 0.14, z: 0.04, w: 0)
        tint.bVector = CIVector(x: 0.04, y: 0.02, z: 0.02, w: 0)
        tint.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(amount * 0.72))
        guard let tinted = tint.outputImage else { return image }

        let blur = CIFilter.gaussianBlur()
        blur.inputImage = tinted.clampedToExtent()
        blur.radius = Float(max(8.0, min(extent.width, extent.height) * 0.022))
        guard let halo = blur.outputImage?.cropped(to: extent) else { return image }

        let screen = CIFilter.screenBlendMode()
        screen.inputImage = halo
        screen.backgroundImage = image
        return screen.outputImage?.cropped(to: extent) ?? image
    }

    private func applyLightLeak(to image: CIImage, extent: CGRect, style: LightLeakStyle, intensity: Double) -> CIImage {
        let primary: CIColor, secondary: CIColor, startPt: CGPoint, endPt: CGPoint
        switch style {
        case .none: return image
        case .warmAmber:
            primary = CIColor(red: 1.0, green: 0.48, blue: 0.12, alpha: CGFloat(0.68 * intensity))
            secondary = CIColor(red: 1.0, green: 0.22, blue: 0.08, alpha: 0.0)
            startPt = CGPoint(x: extent.minX, y: extent.maxY * 0.75)
            endPt = CGPoint(x: extent.width * 0.58, y: extent.height * 0.25)
        case .classicRed:
            primary = CIColor(red: 0.96, green: 0.16, blue: 0.12, alpha: CGFloat(0.65 * intensity))
            secondary = CIColor(red: 1.0, green: 0.55, blue: 0.15, alpha: 0.0)
            startPt = CGPoint(x: extent.maxX, y: extent.midY)
            endPt = CGPoint(x: extent.width * 0.35, y: extent.midY)
        case .twilightViolet:
            primary = CIColor(red: 0.68, green: 0.25, blue: 0.96, alpha: CGFloat(0.62 * intensity))
            secondary = CIColor(red: 0.15, green: 0.65, blue: 0.98, alpha: 0.0)
            startPt = CGPoint(x: extent.minX, y: extent.minY)
            endPt = CGPoint(x: extent.width * 0.65, y: extent.height * 0.75)
        case .goldenEdge:
            primary = CIColor(red: 1.0, green: 0.76, blue: 0.25, alpha: CGFloat(0.66 * intensity))
            secondary = CIColor(red: 1.0, green: 0.42, blue: 0.10, alpha: 0.0)
            startPt = CGPoint(x: extent.maxX, y: extent.maxY)
            endPt = CGPoint(x: extent.width * 0.32, y: extent.height * 0.30)
        }
        let grad = CIFilter.linearGradient()
        grad.point0 = startPt; grad.point1 = endPt; grad.color0 = primary; grad.color1 = secondary
        guard let leakCI = grad.outputImage?.cropped(to: extent) else { return image }
        let screen = CIFilter.screenBlendMode()
        screen.inputImage = leakCI; screen.backgroundImage = image
        return screen.outputImage?.cropped(to: extent) ?? image
    }

    private func applyFilmDust(to image: CIImage, extent: CGRect, amount: Double) -> CIImage {
        let w = Int(max(200, min(900, extent.width)))
        let h = Int(max(200, min(900, extent.height)))
        let fmt = UIGraphicsImageRendererFormat.default(); fmt.scale = 1.0; fmt.opaque = false
        let dustUI = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { ctx in
            let cg = ctx.cgContext
            var seed: UInt64 = 987654321
            func nextRand() -> CGFloat {
                seed = (seed &* 6364136223846793005) &+ 1442695040888963407
                return CGFloat((seed >> 33) & 0xFFFF) / 65535.0
            }
            for i in 0..<Int(28 + amount * 95) {
                let x = nextRand() * CGFloat(w), y = nextRand() * CGFloat(h)
                let alpha = (0.18 + nextRand() * 0.42) * CGFloat(amount)
                UIColor(white: 0.96, alpha: alpha).setFill()
                UIColor(white: 0.94, alpha: alpha * 0.7).setStroke()
                if i % 9 == 0 {
                    let len = 4.0 + nextRand() * 14.0, angle = nextRand() * .pi * 2
                    cg.setLineWidth(0.7); cg.move(to: CGPoint(x: x, y: y))
                    cg.addLine(to: CGPoint(x: x + cos(angle) * len, y: y + sin(angle) * len)); cg.strokePath()
                } else {
                    let r = 0.6 + nextRand() * 1.8
                    cg.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
                }
            }
        }
        guard let dustCG = dustUI.cgImage else { return image }
        let dustCI = CIImage(cgImage: dustCG)
            .transformed(by: CGAffineTransform(scaleX: extent.width / CGFloat(w), y: extent.height / CGFloat(h)))
            .transformed(by: CGAffineTransform(translationX: extent.origin.x, y: extent.origin.y))
        let screen = CIFilter.screenBlendMode()
        screen.inputImage = dustCI; screen.backgroundImage = image
        return screen.outputImage?.cropped(to: extent) ?? image
    }

    private func overlayZebraStripes(on image: CIImage, extent: CGRect) -> CIImage {
        let lumaMask = CIFilter.colorMatrix()
        lumaMask.inputImage = image
        lumaMask.rVector = CIVector(x: 16, y: 16, z: 16, w: 0)
        lumaMask.gVector = CIVector(x: 16, y: 16, z: 16, w: 0)
        lumaMask.bVector = CIVector(x: 16, y: 16, z: 16, w: 0)
        lumaMask.biasVector = CIVector(x: -44.5, y: -44.5, z: -44.5, w: 0)
        guard let mask = lumaMask.outputImage?.cropped(to: extent) else { return image }
        let stripes = CIFilter.stripesGenerator()
        stripes.color0 = CIColor(red: 0.95, green: 0.25, blue: 0.20, alpha: 0.78)
        stripes.color1 = CIColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)
        stripes.width = 6
        guard let pattern = stripes.outputImage?.transformed(by: CGAffineTransform(rotationAngle: .pi / 4)).cropped(to: extent) else { return image }
        let comp = CIFilter.blendWithMask()
        comp.inputImage = pattern; comp.backgroundImage = image; comp.maskImage = mask
        return comp.outputImage?.cropped(to: extent) ?? image
    }

    private func overlayFocusPeaking(on image: CIImage, extent: CGRect) -> CIImage {
        let edges = CIFilter.edges(); edges.inputImage = image; edges.intensity = 6.5
        guard let edgeOut = edges.outputImage?.cropped(to: extent) else { return image }
        let tint = CIFilter.colorMatrix()
        tint.inputImage = edgeOut
        tint.rVector = CIVector(x: 0.0, y: 0.0, z: 0.0, w: 0)
        tint.gVector = CIVector(x: 0.5, y: 1.4, z: 0.3, w: 0)
        tint.bVector = CIVector(x: 0.1, y: 0.3, z: 0.1, w: 0)
        tint.aVector = CIVector(x: 0.35, y: 0.55, z: 0.2, w: 0)
        guard let greenEdges = tint.outputImage else { return image }
        let comp = CIFilter.sourceOverCompositing()
        comp.inputImage = greenEdges; comp.backgroundImage = image
        return comp.outputImage?.cropped(to: extent) ?? image
    }

    private func computeFastHistogram(from cgImage: CGImage) -> RGBHistogramData {
        let w = 96, h = 96
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgbColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .empty }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        var r = [Double](repeating: 0, count: 64), g = [Double](repeating: 0, count: 64), b = [Double](repeating: 0, count: 64), l = [Double](repeating: 0, count: 64)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let rv = Int(pixels[i]), gv = Int(pixels[i + 1]), bv = Int(pixels[i + 2])
            let lv = Int(0.2126 * Double(rv) + 0.7152 * Double(gv) + 0.0722 * Double(bv))
            r[min(63, rv / 4)] += 1; g[min(63, gv / 4)] += 1; b[min(63, bv / 4)] += 1; l[min(63, lv / 4)] += 1
        }
        let mx = max(1.0, max(r.max() ?? 1, max(g.max() ?? 1, max(b.max() ?? 1, l.max() ?? 1))))
        return RGBHistogramData(red: r.map { $0 / mx }, green: g.map { $0 / mx }, blue: b.map { $0 / mx }, luminance: l.map { $0 / mx })
    }

    private func computeRGBMeanStd(cgImage: CGImage) -> (meanR: Double, meanG: Double, meanB: Double, stdR: Double, stdG: Double, stdB: Double) {
        let w = 64, h = 64
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgbColorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return (0.5, 0.5, 0.5, 0.2, 0.2, 0.2)
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        let n = Double(w * h)
        var sR = 0.0, sG = 0.0, sB = 0.0, qR = 0.0, qG = 0.0, qB = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[i]) / 255.0, g = Double(px[i + 1]) / 255.0, b = Double(px[i + 2]) / 255.0
            sR += r; sG += g; sB += b
            qR += r * r; qG += g * g; qB += b * b
        }
        let mR = sR / n, mG = sG / n, mB = sB / n
        return (mR, mG, mB, sqrt(max(0.0001, qR / n - mR * mR)), sqrt(max(0.0001, qG / n - mG * mG)), sqrt(max(0.0001, qB / n - mB * mB)))
    }

    // MARK: - Geometry, Curves, GPU 3D Cube (HSL + SplitTone + Selective + Color Splash)

    private func applyCropAndTransform(_ input: CIImage, transform: CropTransform) -> CIImage {
        var img = input
        if transform.flipHorizontal || transform.flipVertical {
            let sx: CGFloat = transform.flipHorizontal ? -1 : 1
            let sy: CGFloat = transform.flipVertical ? -1 : 1
            let ext = img.extent
            let t = CGAffineTransform(translationX: ext.midX, y: ext.midY).scaledBy(x: sx, y: sy).translatedBy(x: -ext.midX, y: -ext.midY)
            img = img.transformed(by: t)
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.origin.x, y: -img.extent.origin.y))
        }
        let turns = ((transform.quarterTurns % 4) + 4) % 4
        if turns > 0 {
            img = img.transformed(by: CGAffineTransform(rotationAngle: -CGFloat(turns) * (.pi / 2.0)))
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.origin.x, y: -img.extent.origin.y))
        }
        if abs(transform.straightenDegrees) > 0.1 {
            let rad = CGFloat(-transform.straightenDegrees) * .pi / 180.0
            let origSize = img.extent.size
            let rotated = img.transformed(by: CGAffineTransform(rotationAngle: rad))
            let scale = max(1.0, (origSize.width * abs(cos(rad)) + origSize.height * abs(sin(rad))) / max(1, origSize.width))
            let cropW = origSize.width / scale, cropH = origSize.height / scale
            img = rotated.cropped(to: CGRect(x: rotated.extent.midX - cropW / 2, y: rotated.extent.midY - cropH / 2, width: cropW, height: cropH))
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.origin.x, y: -img.extent.origin.y))
        }
        let nr = transform.normalizedRect
        if nr.origin.x > 0.002 || nr.origin.y > 0.002 || nr.width < 0.998 || nr.height < 0.998 {
            let w = img.extent.width, h = img.extent.height
            let cropRect = CGRect(
                x: img.extent.origin.x + nr.origin.x * w,
                y: img.extent.origin.y + (1.0 - nr.origin.y - nr.height) * h,
                width: max(16, nr.width * w),
                height: max(16, nr.height * h)
            ).intersection(img.extent)
            if !cropRect.isEmpty {
                img = img.cropped(to: cropRect)
                img = img.transformed(by: CGAffineTransform(translationX: -img.extent.origin.x, y: -img.extent.origin.y))
            }
        }
        return img
    }

    private func applyToneCurve(_ input: CIImage, points: ToneCurvePoints) -> CIImage {
        let f = CIFilter.toneCurve(); f.inputImage = input
        f.point0 = CGPoint(x: 0.0, y: points.p0); f.point1 = CGPoint(x: 0.25, y: points.p1)
        f.point2 = CGPoint(x: 0.50, y: points.p2); f.point3 = CGPoint(x: 0.75, y: points.p3); f.point4 = CGPoint(x: 1.0, y: points.p4)
        return f.outputImage ?? input
    }

    private func applyPerChannelCurves(_ input: CIImage, curves: RGBToneCurves) -> CIImage {
        let rCurved = curves.red.isIdentity ? input : applyToneCurve(input, points: curves.red)
        let gCurved = curves.green.isIdentity ? input : applyToneCurve(input, points: curves.green)
        let bCurved = curves.blue.isIdentity ? input : applyToneCurve(input, points: curves.blue)
        let rg = CIFilter.additionCompositing()
        rg.inputImage = isolateChannel(rCurved, r: 1, g: 0, b: 0)
        rg.backgroundImage = isolateChannel(gCurved, r: 0, g: 1, b: 0)
        guard let rgOut = rg.outputImage else { return input }
        let rgb = CIFilter.additionCompositing()
        rgb.inputImage = isolateChannel(bCurved, r: 0, g: 0, b: 1)
        rgb.backgroundImage = rgOut
        return rgb.outputImage ?? input
    }

    private func isolateChannel(_ input: CIImage, r: CGFloat, g: CGFloat, b: CGFloat) -> CIImage {
        let m = CIFilter.colorMatrix(); m.inputImage = input
        m.rVector = CIVector(x: r, y: 0, z: 0, w: 0); m.gVector = CIVector(x: 0, y: g, z: 0, w: 0)
        m.bVector = CIVector(x: 0, y: 0, z: b, w: 0); m.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        return m.outputImage ?? input
    }

    private func buildColorCubeData(
        hsl: HSLSettings,
        splitToning: SplitToning,
        selective: SelectiveColorSettings,
        colorSplash: ColorSplashSettings
    ) -> Data? {
        let dim = 24
        var cube = [Float](repeating: 0, count: dim * dim * dim * 4)
        let activeHSL = hsl.adjustments.filter { !$0.value.isZero }
        let hasSplit = !splitToning.isIdentity
        let hasSelective = !selective.isIdentity
        let hasSplash = colorSplash.isEnabled

        let hiRGB = hasSplit ? hsvToRGB(h: splitToning.highlightHue / 360.0, s: 1.0, v: 1.0) : (0.0, 0.0, 0.0)
        let shRGB = hasSplit ? hsvToRGB(h: splitToning.shadowHue / 360.0, s: 1.0, v: 1.0) : (0.0, 0.0, 0.0)

        var idx = 0
        for bIndex in 0..<dim {
            let bf = Double(bIndex) / Double(dim - 1)
            for gIndex in 0..<dim {
                let gf = Double(gIndex) / Double(dim - 1)
                for rIndex in 0..<dim {
                    let rf = Double(rIndex) / Double(dim - 1)
                    var (h, s, l) = rgbToHSL(r: rf, g: gf, b: bf)
                    let hueDeg = h * 360.0

                    if !activeHSL.isEmpty && s > 0.02 {
                        var dh = 0.0, ds = 0.0, dl = 0.0
                        for (channel, adj) in activeHSL {
                            let dist = circularHueDistance(hueDeg, channel.centerHueDegrees)
                            if dist < 46.0 {
                                let w = smoothstep(1.0 - dist / 46.0)
                                dh += adj.hue * (28.0 / 360.0) * w
                                ds += adj.saturation * w
                                dl += adj.luminance * 0.28 * w
                            }
                        }
                        h = (h + dh).truncatingRemainder(dividingBy: 1.0)
                        if h < 0 { h += 1.0 }
                        s = min(max(s * (1.0 + ds), 0.0), 1.0)
                        l = min(max(l + dl * (0.35 + 0.65 * s), 0.0), 1.0)
                    }

                    if hasSelective && s > 0.02 {
                        let dist = circularHueDistance(h * 360.0, selective.targetHueDegrees)
                        let range = max(12.0, selective.hueRange)
                        if dist < range {
                            let w = smoothstep(1.0 - dist / range)
                            h = (h + selective.hueShift * (45.0 / 360.0) * w).truncatingRemainder(dividingBy: 1.0)
                            if h < 0 { h += 1.0 }
                            s = min(max(s * (1.0 + selective.saturationShift * w), 0.0), 1.0)
                            l = min(max(l + selective.luminanceShift * 0.30 * w, 0.0), 1.0)
                        }
                    }

                    // Color Splash: preserve ONLY hues near targetHueDegrees, smoothly desaturate all else!
                    if hasSplash {
                        let dist = circularHueDistance(h * 360.0, colorSplash.targetHueDegrees)
                        let tol = max(10.0, colorSplash.toleranceDegrees)
                        let keepFactor = smoothstep(1.0 - min(1.0, dist / tol))
                        s = s * keepFactor
                    }

                    var (nr, ng, nb) = hslToRGB(h: h, s: s, l: l)

                    if hasSplit {
                        let lum = 0.2126 * nr + 0.7152 * ng + 0.0722 * nb
                        let pivot = 0.5 - splitToning.balance * 0.28
                        let hiWeight = smoothstep(min(max((lum - pivot) / max(0.15, 1.0 - pivot), 0.0), 1.0)) * splitToning.highlightSaturation * 0.36
                        let shWeight = smoothstep(min(max((pivot - lum) / max(0.15, pivot), 0.0), 1.0)) * splitToning.shadowSaturation * 0.38
                        nr = nr * (1.0 - hiWeight) + (nr * 0.55 + hiRGB.0 * 0.45) * hiWeight
                        ng = ng * (1.0 - hiWeight) + (ng * 0.55 + hiRGB.1 * 0.45) * hiWeight
                        nb = nb * (1.0 - hiWeight) + (nb * 0.55 + hiRGB.2 * 0.45) * hiWeight
                        nr = nr * (1.0 - shWeight) + (nr * 0.50 + shRGB.0 * 0.50) * shWeight
                        ng = ng * (1.0 - shWeight) + (ng * 0.50 + shRGB.1 * 0.50) * shWeight
                        nb = nb * (1.0 - shWeight) + (nb * 0.50 + shRGB.2 * 0.50) * shWeight
                    }

                    cube[idx] = Float(min(max(nr, 0.0), 1.0))
                    cube[idx + 1] = Float(min(max(ng, 0.0), 1.0))
                    cube[idx + 2] = Float(min(max(nb, 0.0), 1.0))
                    cube[idx + 3] = 1.0
                    idx += 4
                }
            }
        }
        return cube.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    private func applyBackgroundBlur(to image: CIImage, extent: CGRect, strength: Double, rawDataForDepth: Data?, originalExtent: CGRect) -> CIImage {
        let blurFilter = CIFilter.gaussianBlur(); blurFilter.inputImage = image.clampedToExtent(); blurFilter.radius = Float(3.0 + strength * 18.0)
        guard let blurred = blurFilter.outputImage?.cropped(to: extent) else { return image }
        if let rawData = rawDataForDepth,
           let depthCI = CIImage(data: rawData, options: [.auxiliaryDisparity: true]) ?? CIImage(data: rawData, options: [.auxiliaryDepth: true]) {
            let scaledMask = depthCI.transformed(by: CGAffineTransform(scaleX: extent.width / max(1, depthCI.extent.width), y: extent.height / max(1, depthCI.extent.height))).cropped(to: extent)
            let blend = CIFilter.blendWithMask(); blend.inputImage = image; blend.backgroundImage = blurred; blend.maskImage = scaledMask
            if let out = blend.outputImage { return out }
        }
        if let cgImg = ciContext.createCGImage(image, from: extent) {
            let req = VNGeneratePersonSegmentationRequest(); req.qualityLevel = .balanced; req.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try? VNImageRequestHandler(cgImage: cgImg, options: [:]).perform([req])
            if let maskBuffer = req.results?.first?.pixelBuffer {
                let maskCI = CIImage(cvPixelBuffer: maskBuffer)
                let scaledMask = maskCI.transformed(by: CGAffineTransform(scaleX: extent.width / max(1, maskCI.extent.width), y: extent.height / max(1, maskCI.extent.height))).cropped(to: extent)
                let blend = CIFilter.blendWithMask(); blend.inputImage = image; blend.backgroundImage = blurred; blend.maskImage = scaledMask
                if let out = blend.outputImage { return out }
            }
        }
        return image
    }

    private func applyFilmGrain(to image: CIImage, extent: CGRect, amount: Double) -> CIImage {
        guard let noise = CIFilter.randomGenerator().outputImage?.cropped(to: extent) else { return image }
        let monoNoise = CIFilter.colorMatrix(); monoNoise.inputImage = noise
        monoNoise.rVector = CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0); monoNoise.gVector = CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0)
        monoNoise.bVector = CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0); monoNoise.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(amount * 0.20))
        guard let grainLayer = monoNoise.outputImage else { return image }
        let comp = CIFilter.softLightBlendMode(); comp.inputImage = grainLayer; comp.backgroundImage = image
        return comp.outputImage?.cropped(to: extent) ?? image
    }

    private func blend(overlay: CIImage, over background: CIImage, alpha: Double) -> CIImage {
        let matrix = CIFilter.colorMatrix(); matrix.inputImage = overlay; matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(max(0.0, min(1.0, alpha))))
        guard let faded = matrix.outputImage else { return background }
        let comp = CIFilter.sourceOverCompositing(); comp.inputImage = faded; comp.backgroundImage = background
        return comp.outputImage ?? background
    }

    private func circularHueDistance(_ a: Double, _ b: Double) -> Double {
        let diff = abs(a - b).truncatingRemainder(dividingBy: 360.0)
        return min(diff, 360.0 - diff)
    }

    private func smoothstep(_ x: Double) -> Double {
        let t = min(max(x, 0.0), 1.0); return t * t * (3.0 - 2.0 * t)
    }

    private func rgbToHSL(r: Double, g: Double, b: Double) -> (Double, Double, Double) {
        let maxC = max(r, max(g, b)), minC = min(r, min(g, b)), l = (maxC + minC) * 0.5, d = maxC - minC
        if d < 0.00001 { return (0.0, 0.0, l) }
        let s = l > 0.5 ? d / (2.0 - maxC - minC) : d / (maxC + minC)
        var h: Double
        if maxC == r { h = (g - b) / d + (g < b ? 6.0 : 0.0) }
        else if maxC == g { h = (b - r) / d + 2.0 }
        else { h = (r - g) / d + 4.0 }
        return (h / 6.0, s, l)
    }

    private func hslToRGB(h: Double, s: Double, l: Double) -> (Double, Double, Double) {
        if s < 0.00001 { return (l, l, l) }
        func hue2rgb(_ p: Double, _ q: Double, _ tIn: Double) -> Double {
            var t = tIn; if t < 0 { t += 1 }; if t > 1 { t -= 1 }
            if t < 1.0 / 6.0 { return p + (q - p) * 6.0 * t }
            if t < 1.0 / 2.0 { return q }
            if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6.0 }
            return p
        }
        let q = l < 0.5 ? l * (1.0 + s) : l + s - l * s, p = 2.0 * l - q
        return (hue2rgb(p, q, h + 1.0 / 3.0), hue2rgb(p, q, h), hue2rgb(p, q, h - 1.0 / 3.0))
    }

    private func hsvToRGB(h: Double, s: Double, v: Double) -> (Double, Double, Double) {
        let i = floor(h * 6.0), f = h * 6.0 - i, p = v * (1.0 - s), q = v * (1.0 - f * s), t = v * (1.0 - (1.0 - f) * s)
        switch Int(i) % 6 {
        case 0: return (v, t, p); case 1: return (q, v, p); case 2: return (p, v, t)
        case 3: return (p, q, v); case 4: return (t, p, v); default: return (v, p, q)
        }
    }
}
