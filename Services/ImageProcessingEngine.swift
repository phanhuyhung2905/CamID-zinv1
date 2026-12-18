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

final class ImageProcessingEngine: @unchecked Sendable {
    static let shared = ImageProcessingEngine()

    private let ciContext: CIContext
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

    // MARK: - Main Non-Destructive Render Pipeline (Thread-Safe, Runs Off Main Thread)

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

    // MARK: - Live Camera Frame Processor (Live LUT + Focus Peaking + Zebra + Histogram)

    func processLiveCameraFrame(
        pixelBuffer: CVPixelBuffer,
        isFrontCamera: Bool,
        livePreset: ColorFormula?,
        showZebra: Bool,
        showFocusPeaking: Bool,
        computeHistogram: Bool
    ) -> (image: UIImage?, histogram: RGBHistogramData?) {
        var ci = CIImage(cvPixelBuffer: pixelBuffer)
        // Portrait orientation for iPhone back/front camera sensor
        ci = ci.oriented(isFrontCamera ? .leftMirrored : .right)

        // Downscale live overlay for silky 30fps Metal preview
        let maxSide = max(ci.extent.width, ci.extent.height)
        if maxSide > 720 {
            let scale = 720.0 / maxSide
            ci = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            ci = ci.transformed(by: CGAffineTransform(translationX: -ci.extent.origin.x, y: -ci.extent.origin.y))
        }

        let extent = ci.extent

        // 1. Apply Live Preset Filter if active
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

        // Compute Histogram BEFORE drawing zebra/peaking overlays so readings stay accurate
        var hist: RGBHistogramData? = nil
        if computeHistogram, let hCG = ciContext.createCGImage(ci, from: extent) {
            hist = computeFastHistogram(from: hCG)
        }

        // 2. Real Zebra Overexposure Warning Stripes (luma > 94%)
        if showZebra {
            ci = overlayZebraStripes(on: ci, extent: extent)
        }

        // 3. Real Focus Peaking (High-frequency edge highlight overlay)
        if showFocusPeaking {
            ci = overlayFocusPeaking(on: ci, extent: extent)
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
                let weight = 1.0 / count
                accumulator = blend(overlay: frame, over: acc, alpha: weight)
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

    // MARK: - Core Color Grading Pipeline

    private func applyColorPipeline(
        to input: CIImage,
        formula: ColorFormula,
        rawDataForDepth: Data?,
        originalExtent: CGRect,
        customLUT: LoadedCustomLUT?,
        customLUTIntensity: Double
    ) -> CIImage {
        var image = input
        let workingExtent = image.extent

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

        // 8. GPU 3D LUT for 8-Band HSL + Split Toning + Selective Color
        if !formula.hsl.isIdentity || !formula.splitToning.isIdentity || !formula.selectiveColor.isIdentity {
            if let cubeData = buildColorCubeData(
                hsl: formula.hsl,
                splitToning: formula.splitToning,
                selective: formula.selectiveColor
            ) {
                let cube = CIFilter.colorCubeWithColorSpace()
                cube.inputImage = image
                cube.cubeDimension = 24
                cube.cubeData = cubeData
                cube.colorSpace = srgbColorSpace
                if let out = cube.outputImage { image = out }
            }
        }

        // 9. Optional Imported External .cube 3D LUT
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

        // 10. Local Masking (Subject Mask + Top Linear Sky Gradient Mask)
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
                to: image,
                extent: workingExtent,
                strength: formula.backgroundBlur,
                rawDataForDepth: rawDataForDepth,
                originalExtent: originalExtent
            )
        }

        // 15. CineStill Halation (Crimson/Orange Bloom Around Bright Lights)
        if formula.halation > 0.005 {
            image = applyHalation(to: image, extent: workingExtent, amount: formula.halation)
        }

        // 16. Optical Light Leak Overlay
        if formula.lightLeakStyle != .none && formula.lightLeakIntensity > 0.005 {
            image = applyLightLeak(to: image, extent: workingExtent, style: formula.lightLeakStyle, intensity: formula.lightLeakIntensity)
        }

        // 17. Film Grain & Organic Vintage Film Dust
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

    // MARK: - Local Masking (Subject + Top Sky Linear Gradient)

    private func applyLocalMasking(to image: CIImage, extent: CGRect, masking: LocalMaskingSettings) -> CIImage {
        var out = image

        // A. Sky / Top Linear Gradient Mask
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

        // B. Subject Mask (Vision Person Segmentation with Radial Center Fallback)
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
            let f = CIFilter.exposureAdjust()
            f.inputImage = img
            f.ev = Float(adj.exposure)
            if let o = f.outputImage { img = o }
        }
        if abs(adj.contrast) > 0.005 || abs(adj.saturation) > 0.005 {
            let f = CIFilter.colorControls()
            f.inputImage = img
            f.contrast = Float(max(0.3, 1.0 + adj.contrast * 0.45))
            f.saturation = Float(max(0.0, 1.0 + adj.saturation))
            if let o = f.outputImage { img = o }
        }
        if abs(adj.temperature) > 0.005 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = img
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: CGFloat(6500.0 - adj.temperature * 2000.0), y: 0)
            if let o = f.outputImage { img = o }
        }
        return img
    }

    // MARK: - CineStill Halation, Light Leak & Film Dust

    private func applyHalation(to image: CIImage, extent: CGRect, amount: Double) -> CIImage {
        // Isolate bright specular highlights > 0.80
        let clamp = CIFilter.colorMatrix()
        clamp.inputImage = image
        clamp.rVector = CIVector(x: 4.0, y: 0, z: 0, w: 0)
        clamp.gVector = CIVector(x: 0, y: 4.0, z: 0, w: 0)
        clamp.bVector = CIVector(x: 0, y: 0, z: 4.0, w: 0)
        clamp.biasVector = CIVector(x: -3.2, y: -3.2, z: -3.2, w: 0)
        guard let hiOnly = clamp.outputImage?.cropped(to: extent) else { return image }

        // Tint crimson/orange CineStill 800T red halo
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
        let primary: CIColor
        let secondary: CIColor
        let startPt: CGPoint
        let endPt: CGPoint

        switch style {
        case .none:
            return image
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
        grad.point0 = startPt
        grad.point1 = endPt
        grad.color0 = primary
        grad.color1 = secondary

        guard let leakCI = grad.outputImage?.cropped(to: extent) else { return image }
        let screen = CIFilter.screenBlendMode()
        screen.inputImage = leakCI
        screen.backgroundImage = image
        return screen.outputImage?.cropped(to: extent) ?? image
    }

    private func applyFilmDust(to image: CIImage, extent: CGRect, amount: Double) -> CIImage {
        let w = Int(max(200, min(900, extent.width)))
        let h = Int(max(200, min(900, extent.height)))
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = false

        let dustUI = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { ctx in
            let cg = ctx.cgContext
            let speckCount = Int(28 + amount * 95)
            // Deterministic pseudo-random seed so preview doesn't flicker wildly during slider drags
            var seed: UInt64 = 987654321
            func nextRand() -> CGFloat {
                seed = (seed &* 6364136223846793005) &+ 1442695040888963407
                return CGFloat((seed >> 33) & 0xFFFF) / 65535.0
            }

            for i in 0..<speckCount {
                let x = nextRand() * CGFloat(w)
                let y = nextRand() * CGFloat(h)
                let alpha = (0.18 + nextRand() * 0.42) * CGFloat(amount)
                UIColor(white: 0.96, alpha: alpha).setFill()
                UIColor(white: 0.94, alpha: alpha * 0.7).setStroke()

                if i % 9 == 0 {
                    // Subtle micro film scratch / hair
                    let len = 4.0 + nextRand() * 14.0
                    let angle = nextRand() * .pi * 2
                    cg.setLineWidth(0.7)
                    cg.move(to: CGPoint(x: x, y: y))
                    cg.addLine(to: CGPoint(x: x + cos(angle) * len, y: y + sin(angle) * len))
                    cg.strokePath()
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
        screen.inputImage = dustCI
        screen.backgroundImage = image
        return screen.outputImage?.cropped(to: extent) ?? image
    }

    // MARK: - Live Camera Overlays (Zebra Stripes & Focus Peaking)

    private func overlayZebraStripes(on image: CIImage, extent: CGRect) -> CIImage {
        // Mask pixels where brightness > ~94%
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
        guard let pattern = stripes.outputImage?
            .transformed(by: CGAffineTransform(rotationAngle: .pi / 4))
            .cropped(to: extent) else { return image }

        let comp = CIFilter.blendWithMask()
        comp.inputImage = pattern
        comp.backgroundImage = image
        comp.maskImage = mask
        return comp.outputImage?.cropped(to: extent) ?? image
    }

    private func overlayFocusPeaking(on image: CIImage, extent: CGRect) -> CIImage {
        let edges = CIFilter.edges()
        edges.inputImage = image
        edges.intensity = 6.5
        guard let edgeOut = edges.outputImage?.cropped(to: extent) else { return image }

        // Map strong edges to bright emerald/gold focus peaking lines
        let tint = CIFilter.colorMatrix()
        tint.inputImage = edgeOut
        tint.rVector = CIVector(x: 0.0, y: 0.0, z: 0.0, w: 0)
        tint.gVector = CIVector(x: 0.5, y: 1.4, z: 0.3, w: 0)
        tint.bVector = CIVector(x: 0.1, y: 0.3, z: 0.1, w: 0)
        tint.aVector = CIVector(x: 0.35, y: 0.55, z: 0.2, w: 0)
        guard let greenEdges = tint.outputImage else { return image }

        let comp = CIFilter.sourceOverCompositing()
        comp.inputImage = greenEdges
        comp.backgroundImage = image
        return comp.outputImage?.cropped(to: extent) ?? image
    }

    private func computeFastHistogram(from cgImage: CGImage) -> RGBHistogramData {
        let w = 96
        let h = 96
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: srgbColorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return .empty }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        var r = [Double](repeating: 0, count: 64)
        var g = [Double](repeating: 0, count: 64)
        var b = [Double](repeating: 0, count: 64)
        var l = [Double](repeating: 0, count: 64)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let rv = Int(pixels[i]), gv = Int(pixels[i + 1]), bv = Int(pixels[i + 2])
            let lv = Int(0.2126 * Double(rv) + 0.7152 * Double(gv) + 0.0722 * Double(bv))
            r[min(63, rv / 4)] += 1
            g[min(63, gv / 4)] += 1
            b[min(63, bv / 4)] += 1
            l[min(63, lv / 4)] += 1
        }
        let mx = max(1.0, max(r.max() ?? 1, max(g.max() ?? 1, max(b.max() ?? 1, l.max() ?? 1))))
        return RGBHistogramData(
            red: r.map { $0 / mx },
            green: g.map { $0 / mx },
            blue: b.map { $0 / mx },
            luminance: l.map { $0 / mx }
        )
    }

    // MARK: - Geometry (Crop, Rotate, Flip, Straighten)

    private func applyCropAndTransform(_ input: CIImage, transform: CropTransform) -> CIImage {
        var img = input

        if transform.flipHorizontal || transform.flipVertical {
            let sx: CGFloat = transform.flipHorizontal ? -1 : 1
            let sy: CGFloat = transform.flipVertical ? -1 : 1
            let ext = img.extent
            let t = CGAffineTransform(translationX: ext.midX, y: ext.midY)
                .scaledBy(x: sx, y: sy)
                .translatedBy(x: -ext.midX, y: -ext.midY)
            img = img.transformed(by: t)
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.origin.x, y: -img.extent.origin.y))
        }

        let turns = ((transform.quarterTurns % 4) + 4) % 4
        if turns > 0 {
            let radians = -CGFloat(turns) * (.pi / 2.0)
            img = img.transformed(by: CGAffineTransform(rotationAngle: radians))
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.origin.x, y: -img.extent.origin.y))
        }

        if abs(transform.straightenDegrees) > 0.1 {
            let rad = CGFloat(-transform.straightenDegrees) * .pi / 180.0
            let origSize = img.extent.size
            let rotated = img.transformed(by: CGAffineTransform(rotationAngle: rad))
            let cosA = abs(cos(rad))
            let sinA = abs(sin(rad))
            let scale = max(1.0, (origSize.width * cosA + origSize.height * sinA) / max(1, origSize.width))
            let cropW = origSize.width / scale
            let cropH = origSize.height / scale
            let cx = rotated.extent.midX - cropW / 2
            let cy = rotated.extent.midY - cropH / 2
            img = rotated.cropped(to: CGRect(x: cx, y: cy, width: cropW, height: cropH))
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.origin.x, y: -img.extent.origin.y))
        }

        let nr = transform.normalizedRect
        if nr.origin.x > 0.002 || nr.origin.y > 0.002 || nr.width < 0.998 || nr.height < 0.998 {
            let w = img.extent.width
            let h = img.extent.height
            let ciX = img.extent.origin.x + nr.origin.x * w
            let ciW = max(16, nr.width * w)
            let ciH = max(16, nr.height * h)
            let ciY = img.extent.origin.y + (1.0 - nr.origin.y - nr.height) * h
            let cropRect = CGRect(x: ciX, y: ciY, width: ciW, height: ciH).intersection(img.extent)
            if !cropRect.isEmpty {
                img = img.cropped(to: cropRect)
                img = img.transformed(by: CGAffineTransform(translationX: -img.extent.origin.x, y: -img.extent.origin.y))
            }
        }

        return img
    }

    // MARK: - Tone Curves

    private func applyToneCurve(_ input: CIImage, points: ToneCurvePoints) -> CIImage {
        let f = CIFilter.toneCurve()
        f.inputImage = input
        f.point0 = CGPoint(x: 0.0, y: points.p0)
        f.point1 = CGPoint(x: 0.25, y: points.p1)
        f.point2 = CGPoint(x: 0.50, y: points.p2)
        f.point3 = CGPoint(x: 0.75, y: points.p3)
        f.point4 = CGPoint(x: 1.0, y: points.p4)
        return f.outputImage ?? input
    }

    private func applyPerChannelCurves(_ input: CIImage, curves: RGBToneCurves) -> CIImage {
        let rCurved = curves.red.isIdentity ? input : applyToneCurve(input, points: curves.red)
        let gCurved = curves.green.isIdentity ? input : applyToneCurve(input, points: curves.green)
        let bCurved = curves.blue.isIdentity ? input : applyToneCurve(input, points: curves.blue)

        let rOnly = isolateChannel(rCurved, r: 1, g: 0, b: 0)
        let gOnly = isolateChannel(gCurved, r: 0, g: 1, b: 0)
        let bOnly = isolateChannel(bCurved, r: 0, g: 0, b: 1)

        let rg = CIFilter.additionCompositing()
        rg.inputImage = rOnly
        rg.backgroundImage = gOnly
        guard let rgOut = rg.outputImage else { return input }

        let rgb = CIFilter.additionCompositing()
        rgb.inputImage = bOnly
        rgb.backgroundImage = rgOut
        return rgb.outputImage ?? input
    }

    private func isolateChannel(_ input: CIImage, r: CGFloat, g: CGFloat, b: CGFloat) -> CIImage {
        let m = CIFilter.colorMatrix()
        m.inputImage = input
        m.rVector = CIVector(x: r, y: 0, z: 0, w: 0)
        m.gVector = CIVector(x: 0, y: g, z: 0, w: 0)
        m.bVector = CIVector(x: 0, y: 0, z: b, w: 0)
        m.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        return m.outputImage ?? input
    }

    // MARK: - 24x24x24 GPU Color Cube

    private func buildColorCubeData(
        hsl: HSLSettings,
        splitToning: SplitToning,
        selective: SelectiveColorSettings
    ) -> Data? {
        let dim = 24
        var cube = [Float](repeating: 0, count: dim * dim * dim * 4)
        let activeHSL = hsl.adjustments.filter { !$0.value.isZero }
        let hasSplit = !splitToning.isIdentity
        let hasSelective = !selective.isIdentity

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
                            let width = 46.0
                            if dist < width {
                                let w = smoothstep(1.0 - dist / width)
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

    // MARK: - Depth / Portrait Background Blur

    private func applyBackgroundBlur(
        to image: CIImage,
        extent: CGRect,
        strength: Double,
        rawDataForDepth: Data?,
        originalExtent: CGRect
    ) -> CIImage {
        let blurFilter = CIFilter.gaussianBlur()
        blurFilter.inputImage = image.clampedToExtent()
        blurFilter.radius = Float(3.0 + strength * 18.0)
        guard let blurred = blurFilter.outputImage?.cropped(to: extent) else { return image }

        if let rawData = rawDataForDepth,
           let depthCI = CIImage(data: rawData, options: [.auxiliaryDisparity: true]) ?? CIImage(data: rawData, options: [.auxiliaryDepth: true]) {
            let sx = extent.width / max(1, depthCI.extent.width)
            let sy = extent.height / max(1, depthCI.extent.height)
            let scaledMask = depthCI.transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: extent)
            let blend = CIFilter.blendWithMask()
            blend.inputImage = image
            blend.backgroundImage = blurred
            blend.maskImage = scaledMask
            if let out = blend.outputImage { return out }
        }

        if let cgImg = ciContext.createCGImage(image, from: extent) {
            let req = VNGeneratePersonSegmentationRequest()
            req.qualityLevel = .balanced
            req.outputPixelFormat = kCVPixelFormatType_OneComponent8
            try? VNImageRequestHandler(cgImage: cgImg, options: [:]).perform([req])
            if let maskBuffer = req.results?.first?.pixelBuffer {
                let maskCI = CIImage(cvPixelBuffer: maskBuffer)
                let sx = extent.width / max(1, maskCI.extent.width)
                let sy = extent.height / max(1, maskCI.extent.height)
                let scaledMask = maskCI.transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: extent)
                let blend = CIFilter.blendWithMask()
                blend.inputImage = image
                blend.backgroundImage = blurred
                blend.maskImage = scaledMask
                if let out = blend.outputImage { return out }
            }
        }

        return image
    }

    // MARK: - Film Grain

    private func applyFilmGrain(to image: CIImage, extent: CGRect, amount: Double) -> CIImage {
        guard let noise = CIFilter.randomGenerator().outputImage?.cropped(to: extent) else { return image }
        let monoNoise = CIFilter.colorMatrix()
        monoNoise.inputImage = noise
        monoNoise.rVector = CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0)
        monoNoise.gVector = CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0)
        monoNoise.bVector = CIVector(x: 0.33, y: 0.33, z: 0.33, w: 0)
        monoNoise.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(amount * 0.20))

        guard let grainLayer = monoNoise.outputImage else { return image }
        let comp = CIFilter.softLightBlendMode()
        comp.inputImage = grainLayer
        comp.backgroundImage = image
        return comp.outputImage?.cropped(to: extent) ?? image
    }

    private func blend(overlay: CIImage, over background: CIImage, alpha: Double) -> CIImage {
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = overlay
        matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: CGFloat(max(0.0, min(1.0, alpha))))
        guard let faded = matrix.outputImage else { return background }
        let comp = CIFilter.sourceOverCompositing()
        comp.inputImage = faded
        comp.backgroundImage = background
        return comp.outputImage ?? background
    }

    // MARK: - Color Math Helpers

    private func circularHueDistance(_ a: Double, _ b: Double) -> Double {
        let diff = abs(a - b).truncatingRemainder(dividingBy: 360.0)
        return min(diff, 360.0 - diff)
    }

    private func smoothstep(_ x: Double) -> Double {
        let t = min(max(x, 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    private func rgbToHSL(r: Double, g: Double, b: Double) -> (Double, Double, Double) {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let l = (maxC + minC) * 0.5
        let d = maxC - minC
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
            var t = tIn
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6.0 { return p + (q - p) * 6.0 * t }
            if t < 1.0 / 2.0 { return q }
            if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6.0 }
            return p
        }
        let q = l < 0.5 ? l * (1.0 + s) : l + s - l * s
        let p = 2.0 * l - q
        return (hue2rgb(p, q, h + 1.0 / 3.0), hue2rgb(p, q, h), hue2rgb(p, q, h - 1.0 / 3.0))
    }

    private func hsvToRGB(h: Double, s: Double, v: Double) -> (Double, Double, Double) {
        let i = floor(h * 6.0)
        let f = h * 6.0 - i
        let p = v * (1.0 - s)
        let q = v * (1.0 - f * s)
        let t = v * (1.0 - (1.0 - f) * s)
        switch Int(i) % 6 {
        case 0: return (v, t, p)
        case 1: return (q, v, p)
        case 2: return (p, v, t)
        case 3: return (p, q, v)
        case 4: return (t, p, v)
        default: return (v, p, q)
        }
    }
}
