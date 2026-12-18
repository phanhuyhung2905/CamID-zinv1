import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import UIKit
import Vision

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

    // MARK: - Main Render Entry Point (Thread-Safe, Runs Off Main Thread)

    func render(
        sourceImage: UIImage,
        rawDataForDepth: Data? = nil,
        formula: ColorFormula,
        transform: CropTransform,
        applyTransform: Bool = true
    ) -> UIImage {
        let normalized = ImageUtilities.normalizedOrientation(sourceImage)
        guard let cgSource = normalized.cgImage else { return normalized }

        var image = CIImage(cgImage: cgSource)
        let originalExtent = image.extent

        // 1. Optional Geometry (Crop / Rotate / Flip / Straighten)
        if applyTransform && !transform.isIdentity {
            image = applyCropAndTransform(image, transform: transform)
        }

        // Fast-path when formula is exact identity (0% intensity + no manual edits)
        if formula.isIdentity {
            if applyTransform && !transform.isIdentity,
               let outCG = ciContext.createCGImage(image, from: image.extent) {
                return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
            }
            return normalized
        }

        let workingExtent = image.extent

        // 2. Exposure
        if abs(formula.exposure) > 0.001 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = image
            f.ev = Float(formula.exposure)
            if let out = f.outputImage { image = out }
        }

        // 3. White Balance (Temperature & Tint)
        if abs(formula.temperature) > 0.001 || abs(formula.tint) > 0.001 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = image
            // Higher targetNeutral shifts warmer; lower shifts cooler
            let targetTemp = CGFloat(6500.0 - formula.temperature * 2400.0)
            let targetTint = CGFloat(formula.tint * 80.0)
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: targetTemp, y: targetTint)
            if let out = f.outputImage { image = out }
        }

        // 4. Highlights & Shadows
        if abs(formula.highlights) > 0.001 || abs(formula.shadows) > 0.001 {
            let f = CIFilter.highlightShadowAdjust()
            f.inputImage = image
            // CIHighlightShadowAdjust defaults: highlightAmount = 1.0 (0...1 pulls highlights down), shadowAmount = 0.0 (-1...1 lifts shadows)
            f.highlightAmount = Float(max(0.0, min(1.0, 1.0 - max(0.0, -formula.highlights) * 0.75)))
            f.shadowAmount = Float(max(-1.0, min(1.0, formula.shadows * 0.85)))
            if let out = f.outputImage { image = out }

            // Positive highlight boost via subtle top tone curve lift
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

        // 5. Brightness, Contrast, Saturation
        if abs(formula.brightness) > 0.001 || abs(formula.contrast) > 0.001 || abs(formula.saturation) > 0.001 {
            let f = CIFilter.colorControls()
            f.inputImage = image
            f.brightness = Float(formula.brightness * 0.35)
            f.contrast = Float(max(0.25, 1.0 + formula.contrast * 0.45))
            f.saturation = Float(max(0.0, 1.0 + formula.saturation))
            if let out = f.outputImage { image = out }
        }

        // 6. Vibrance
        if abs(formula.vibrance) > 0.001 {
            let f = CIFilter.vibrance()
            f.inputImage = image
            f.amount = Float(formula.vibrance * 0.9)
            if let out = f.outputImage { image = out }
        }

        // 7. Whites, Blacks & Master RGB Tone Curve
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

        // 8. Per-Channel Red / Green / Blue Curves
        if !formula.curves.red.isIdentity || !formula.curves.green.isIdentity || !formula.curves.blue.isIdentity {
            image = applyPerChannelCurves(image, curves: formula.curves)
        }

        // 9. GPU 3D Color Cube for 8-Band HSL + Split Toning + Selective Color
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

        // 10. Stylistic Monochrome / Sepia (Interpolated smoothly)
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

        // 11. Clarity (Local Midtone Micro-Contrast) & Sharpness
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

        // 12. Soft Dreamy Glow / Blur
        if formula.softBlur > 0.005 {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = image.clampedToExtent()
            blur.radius = Float(4.0 + formula.softBlur * 10.0)
            if let glow = blur.outputImage?.cropped(to: workingExtent) {
                image = blend(overlay: glow, over: image, alpha: formula.softBlur * 0.42)
            }
        }

        // 13. Real Depth / Portrait Background Blur (Auxiliary Depth Map OR Vision Person Segmentation)
        if formula.backgroundBlur > 0.01 {
            image = applyBackgroundBlur(
                to: image,
                extent: workingExtent,
                strength: formula.backgroundBlur,
                rawDataForDepth: rawDataForDepth,
                originalExtent: originalExtent
            )
        }

        // 14. Organic Film Grain
        if formula.grain > 0.005 {
            image = applyFilmGrain(to: image, extent: workingExtent, amount: formula.grain)
        }

        // 15. Vignette
        if formula.vignette > 0.005 {
            let vig = CIFilter.vignette()
            vig.inputImage = image
            vig.intensity = Float(formula.vignette * 1.9)
            vig.radius = Float(1.5 - formula.vignette * 0.35)
            if let out = vig.outputImage { image = out }
        }

        let finalImage = image.cropped(to: workingExtent)
        guard let cgOut = ciContext.createCGImage(finalImage, from: finalImage.extent) else {
            return normalized
        }
        return UIImage(cgImage: cgOut, scale: 1.0, orientation: .up)
    }

    // MARK: - Geometry (Crop, Rotate, Flip, Straighten)

    private func applyCropAndTransform(_ input: CIImage, transform: CropTransform) -> CIImage {
        var img = input

        // Flip H/V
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

        // Quarter turns (90° clockwise increments)
        let turns = ((transform.quarterTurns % 4) + 4) % 4
        if turns > 0 {
            let radians = -CGFloat(turns) * (.pi / 2.0)
            img = img.transformed(by: CGAffineTransform(rotationAngle: radians))
            img = img.transformed(by: CGAffineTransform(translationX: -img.extent.origin.x, y: -img.extent.origin.y))
        }

        // Fine Straighten with clean auto-zoom crop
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

        // Normalized Crop Rect (origin top-left in UI -> bottom-left in Core Image)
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

    // MARK: - Tone Curves (Master + Individual R / G / B Channels)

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

    // MARK: - 24x24x24 GPU Color Cube for HSL + Split Toning + Selective Color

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

                    // 8-band HSL weighted circular bell blend
                    if !activeHSL.isEmpty && s > 0.02 {
                        var dh = 0.0
                        var ds = 0.0
                        var dl = 0.0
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

                    // Selective Color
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

                    // Split Toning (Highlights & Shadows)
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

        // 1. Try real Apple Auxiliary Portrait/Depth Disparity map if image contains depth data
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

        // 2. Fallback: Real Vision Person Segmentation (works on any portrait photo!)
        if let cgImg = ciContext.createCGImage(image, from: extent) {
            let req = VNGeneratePersonSegmentationRequest()
            req.qualityLevel = .balanced
            req.outputPixelFormat = kCVPixelFormatType_OneComponent8
            let handler = VNImageRequestHandler(cgImage: cgImg, options: [:])
            try? handler.perform([req])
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
        if maxC == r {
            h = (g - b) / d + (g < b ? 6.0 : 0.0)
        } else if maxC == g {
            h = (b - r) / d + 2.0
        } else {
            h = (r - g) / d + 4.0
        }
        h /= 6.0
        return (h, s, l)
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
        return (
            hue2rgb(p, q, h + 1.0 / 3.0),
            hue2rgb(p, q, h),
            hue2rgb(p, q, h - 1.0 / 3.0)
        )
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
