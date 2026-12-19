import Foundation
import CoreGraphics

// MARK: - 5-Point Tone Curve (0.0 -> 1.0)

struct ToneCurvePoints: Codable, Equatable, Hashable {
    var p0: Double = 0.0    // Đen (x = 0.0)
    var p1: Double = 0.25   // Vùng tối (x = 0.25)
    var p2: Double = 0.50   // Trung tính (x = 0.50)
    var p3: Double = 0.75   // Vùng sáng (x = 0.75)
    var p4: Double = 1.0    // Trắng (x = 1.0)

    static let identity = ToneCurvePoints()

    var isIdentity: Bool {
        abs(p0 - 0.0) < 0.002 &&
        abs(p1 - 0.25) < 0.002 &&
        abs(p2 - 0.50) < 0.002 &&
        abs(p3 - 0.75) < 0.002 &&
        abs(p4 - 1.0) < 0.002
    }

    var values: [Double] {
        get { [p0, p1, p2, p3, p4] }
        set {
            guard newValue.count == 5 else { return }
            p0 = min(max(newValue[0], 0.0), 1.0)
            p1 = min(max(newValue[1], 0.0), 1.0)
            p2 = min(max(newValue[2], 0.0), 1.0)
            p3 = min(max(newValue[3], 0.0), 1.0)
            p4 = min(max(newValue[4], 0.0), 1.0)
        }
    }

    /// True mathematical interpolation between identity curve and target curve.
    func scaled(by intensity: Double) -> ToneCurvePoints {
        let t = max(0.0, min(1.0, intensity))
        return ToneCurvePoints(
            p0: 0.0 + (p0 - 0.0) * t,
            p1: 0.25 + (p1 - 0.25) * t,
            p2: 0.50 + (p2 - 0.50) * t,
            p3: 0.75 + (p3 - 0.75) * t,
            p4: 1.0 + (p4 - 1.0) * t
        )
    }

    func combined(with other: ToneCurvePoints) -> ToneCurvePoints {
        ToneCurvePoints(
            p0: min(max(p0 + (other.p0 - 0.0), 0.0), 1.0),
            p1: min(max(p1 + (other.p1 - 0.25), 0.0), 1.0),
            p2: min(max(p2 + (other.p2 - 0.50), 0.0), 1.0),
            p3: min(max(p3 + (other.p3 - 0.75), 0.0), 1.0),
            p4: min(max(p4 + (other.p4 - 1.0), 0.0), 1.0)
        )
    }
}

struct RGBToneCurves: Codable, Equatable, Hashable {
    var master: ToneCurvePoints = .identity
    var red: ToneCurvePoints = .identity
    var green: ToneCurvePoints = .identity
    var blue: ToneCurvePoints = .identity

    static let identity = RGBToneCurves()

    var isIdentity: Bool {
        master.isIdentity && red.isIdentity && green.isIdentity && blue.isIdentity
    }

    func scaled(by t: Double) -> RGBToneCurves {
        RGBToneCurves(
            master: master.scaled(by: t),
            red: red.scaled(by: t),
            green: green.scaled(by: t),
            blue: blue.scaled(by: t)
        )
    }

    func combined(with other: RGBToneCurves) -> RGBToneCurves {
        RGBToneCurves(
            master: master.combined(with: other.master),
            red: red.combined(with: other.red),
            green: green.combined(with: other.green),
            blue: blue.combined(with: other.blue)
        )
    }
}

// MARK: - 8-Band HSL (Hue / Saturation / Luminance)

enum HSLColorChannel: String, CaseIterable, Identifiable, Codable {
    case red
    case orange
    case yellow
    case green
    case aqua
    case blue
    case purple
    case magenta

    var id: String { rawValue }

    var vietnameseName: String {
        switch self {
        case .red: return "Đỏ"
        case .orange: return "Cam"
        case .yellow: return "Vàng"
        case .green: return "Xanh lá"
        case .aqua: return "Xanh ngọc"
        case .blue: return "Xanh dương"
        case .purple: return "Tím"
        case .magenta: return "Hồng tím"
        }
    }

    var swatchHex: String {
        switch self {
        case .red: return "E5484D"
        case .orange: return "F78B2C"
        case .yellow: return "E9C440"
        case .green: return "45B86E"
        case .aqua: return "2FC3C3"
        case .blue: return "3B82F6"
        case .purple: return "8B5CF6"
        case .magenta: return "EC4899"
        }
    }

    /// Center hue angle in degrees [0, 360)
    var centerHueDegrees: Double {
        switch self {
        case .red: return 0
        case .orange: return 32
        case .yellow: return 62
        case .green: return 125
        case .aqua: return 180
        case .blue: return 225
        case .purple: return 275
        case .magenta: return 320
        }
    }
}

struct HSLAdjustment: Codable, Equatable, Hashable {
    var hue: Double = 0.0        // -1.0 ... 1.0 (-30° ... +30°)
    var saturation: Double = 0.0 // -1.0 ... 1.0
    var luminance: Double = 0.0  // -1.0 ... 1.0

    var isZero: Bool {
        abs(hue) < 0.001 && abs(saturation) < 0.001 && abs(luminance) < 0.001
    }

    func scaled(by t: Double) -> HSLAdjustment {
        HSLAdjustment(hue: hue * t, saturation: saturation * t, luminance: luminance * t)
    }

    func combined(with other: HSLAdjustment) -> HSLAdjustment {
        HSLAdjustment(
            hue: max(-1.0, min(1.0, hue + other.hue)),
            saturation: max(-1.0, min(1.0, saturation + other.saturation)),
            luminance: max(-1.0, min(1.0, luminance + other.luminance))
        )
    }
}

struct HSLSettings: Codable, Equatable, Hashable {
    var adjustments: [HSLColorChannel: HSLAdjustment] = [:]

    static let empty = HSLSettings()

    var isIdentity: Bool {
        adjustments.values.allSatisfy { $0.isZero }
    }

    subscript(channel: HSLColorChannel) -> HSLAdjustment {
        get { adjustments[channel] ?? HSLAdjustment() }
        set { adjustments[channel] = newValue }
    }

    func scaled(by t: Double) -> HSLSettings {
        var out: [HSLColorChannel: HSLAdjustment] = [:]
        for (k, v) in adjustments where !v.isZero {
            out[k] = v.scaled(by: t)
        }
        return HSLSettings(adjustments: out)
    }

    func combined(with other: HSLSettings) -> HSLSettings {
        var out = adjustments
        for (k, v) in other.adjustments {
            let base = out[k] ?? HSLAdjustment()
            out[k] = base.combined(with: v)
        }
        return HSLSettings(adjustments: out)
    }
}

// MARK: - Split Toning (Chia tông vùng sáng & vùng tối)

struct SplitToning: Codable, Equatable, Hashable {
    var highlightHue: Double = 40.0        // 0...360°
    var highlightSaturation: Double = 0.0  // 0...1.0
    var shadowHue: Double = 210.0          // 0...360°
    var shadowSaturation: Double = 0.0     // 0...1.0
    var balance: Double = 0.0              // -1.0 (nghiêng tối) ... +1.0 (nghiêng sáng)

    static let identity = SplitToning()

    var isIdentity: Bool {
        highlightSaturation < 0.002 && shadowSaturation < 0.002
    }

    func scaled(by t: Double) -> SplitToning {
        SplitToning(
            highlightHue: highlightHue,
            highlightSaturation: highlightSaturation * t,
            shadowHue: shadowHue,
            shadowSaturation: shadowSaturation * t,
            balance: balance
        )
    }

    func combined(with other: SplitToning) -> SplitToning {
        if other.isIdentity { return self }
        if self.isIdentity { return other }
        return SplitToning(
            highlightHue: other.highlightSaturation > 0.01 ? other.highlightHue : highlightHue,
            highlightSaturation: min(1.0, highlightSaturation + other.highlightSaturation),
            shadowHue: other.shadowSaturation > 0.01 ? other.shadowHue : shadowHue,
            shadowSaturation: min(1.0, shadowSaturation + other.shadowSaturation),
            balance: max(-1.0, min(1.0, (balance + other.balance) * 0.5))
        )
    }
}

// MARK: - Selective Color (Điều chỉnh sắc độ chọn lọc)

struct SelectiveColorSettings: Codable, Equatable, Hashable {
    var targetHueDegrees: Double = 30.0 // 0...360°
    var hueRange: Double = 36.0         // 10...90°
    var hueShift: Double = 0.0          // -1...1
    var saturationShift: Double = 0.0   // -1...1
    var luminanceShift: Double = 0.0    // -1...1

    static let identity = SelectiveColorSettings()

    var isIdentity: Bool {
        abs(hueShift) < 0.002 && abs(saturationShift) < 0.002 && abs(luminanceShift) < 0.002
    }

    func scaled(by t: Double) -> SelectiveColorSettings {
        SelectiveColorSettings(
            targetHueDegrees: targetHueDegrees,
            hueRange: hueRange,
            hueShift: hueShift * t,
            saturationShift: saturationShift * t,
            luminanceShift: luminanceShift * t
        )
    }
}

// MARK: - Crop & Transform

enum CropAspectRatio: String, CaseIterable, Identifiable, Codable {
    case free = "Tự do"
    case square = "1:1"
    case portrait45 = "4:5"
    case portrait34 = "3:4"
    case landscape169 = "16:9"

    var id: String { rawValue }

    var ratio: CGFloat? {
        switch self {
        case .free: return nil
        case .square: return 1.0
        case .portrait45: return 4.0 / 5.0
        case .portrait34: return 3.0 / 4.0
        case .landscape169: return 16.0 / 9.0
        }
    }
}

struct CropTransform: Codable, Equatable, Hashable {
    var aspectRatio: CropAspectRatio = .free
    var normalizedRectX: Double = 0.0
    var normalizedRectY: Double = 0.0
    var normalizedRectW: Double = 1.0
    var normalizedRectH: Double = 1.0
    var quarterTurns: Int = 0        // 0, 1, 2, 3 (90° increments)
    var straightenDegrees: Double = 0.0 // -25° ... +25°
    var flipHorizontal: Bool = false
    var flipVertical: Bool = false

    static let identity = CropTransform()

    var normalizedRect: CGRect {
        get { CGRect(x: normalizedRectX, y: normalizedRectY, width: normalizedRectW, height: normalizedRectH) }
        set {
            normalizedRectX = max(0, min(0.95, newValue.origin.x))
            normalizedRectY = max(0, min(0.95, newValue.origin.y))
            normalizedRectW = max(0.05, min(1.0 - normalizedRectX, newValue.width))
            normalizedRectH = max(0.05, min(1.0 - normalizedRectY, newValue.height))
        }
    }

    var isIdentity: Bool {
        quarterTurns % 4 == 0 &&
        abs(straightenDegrees) < 0.1 &&
        !flipHorizontal &&
        !flipVertical &&
        abs(normalizedRectX) < 0.002 &&
        abs(normalizedRectY) < 0.002 &&
        abs(normalizedRectW - 1.0) < 0.002 &&
        abs(normalizedRectH - 1.0) < 0.002
    }
}

// MARK: - Film Effects, Masking, Frames & Watermark

enum LightLeakStyle: String, CaseIterable, Identifiable, Codable {
    case none = "Không"
    case warmAmber = "Nắng cam"
    case classicRed = "Đỏ cổ điển"
    case twilightViolet = "Ánh tím"
    case goldenEdge = "Vàng chiều"

    var id: String { rawValue }
}

enum PhotoFrameStyle: String, CaseIterable, Identifiable, Codable {
    case none = "Không khung"
    case leicaWhite = "Viền Leica Trắng (EXIF)"
    case leicaDark = "Viền Leica Đen (EXIF)"
    case polaroid = "Polaroid Cổ Điển"
    case film35mm = "Khung Phim 35mm"

    var id: String { rawValue }
}

enum WatermarkPosition: String, CaseIterable, Identifiable, Codable {
    case bottomRight = "Góc dưới phải"
    case bottomLeft = "Góc dưới trái"
    case bottomCenter = "Giữa phía dưới"
    case topLeft = "Góc trên trái"
    case topRight = "Góc trên phải"

    var id: String { rawValue }
}

struct MaskLayerAdjustment: Codable, Equatable, Hashable {
    var exposure: Double = 0.0    // -1.5 ... +1.5
    var contrast: Double = 0.0    // -0.6 ... +0.6
    var saturation: Double = 0.0  // -0.8 ... +0.8
    var temperature: Double = 0.0 // -0.8 ... +0.8

    static let identity = MaskLayerAdjustment()

    var isIdentity: Bool {
        abs(exposure) < 0.005 && abs(contrast) < 0.005 && abs(saturation) < 0.005 && abs(temperature) < 0.005
    }
}

struct LocalMaskingSettings: Codable, Equatable, Hashable {
    var subject: MaskLayerAdjustment = .identity
    var skyGradient: MaskLayerAdjustment = .identity
    var skyFeather: Double = 0.45 // 0.15 ... 0.85 height of sky gradient

    static let identity = LocalMaskingSettings()

    var isIdentity: Bool {
        subject.isIdentity && skyGradient.isIdentity
    }
}

struct WatermarkSettings: Codable, Equatable, Hashable {
    var isEnabled: Bool = false
    var text: String = "CamID · ZIN"
    var showLogo: Bool = true
    var useHandwrittenSignature: Bool = false
    var opacity: Double = 0.78
    var sizeScale: Double = 1.0
    var position: WatermarkPosition = .bottomRight

    static let disabled = WatermarkSettings()

    init(
        isEnabled: Bool = false,
        text: String = "CamID · ZIN",
        showLogo: Bool = true,
        useHandwrittenSignature: Bool = false,
        opacity: Double = 0.78,
        sizeScale: Double = 1.0,
        position: WatermarkPosition = .bottomRight
    ) {
        self.isEnabled = isEnabled
        self.text = text
        self.showLogo = showLogo
        self.useHandwrittenSignature = useHandwrittenSignature
        self.opacity = opacity
        self.sizeScale = sizeScale
        self.position = position
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? "CamID · ZIN"
        showLogo = try c.decodeIfPresent(Bool.self, forKey: .showLogo) ?? true
        useHandwrittenSignature = try c.decodeIfPresent(Bool.self, forKey: .useHandwrittenSignature) ?? false
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 0.78
        sizeScale = try c.decodeIfPresent(Double.self, forKey: .sizeScale) ?? 1.0
        position = try c.decodeIfPresent(WatermarkPosition.self, forKey: .position) ?? .bottomRight
    }
}

struct FramingAndStampSettings: Codable, Equatable, Hashable {
    var frameStyle: PhotoFrameStyle = .none
    var customCaption: String = ""
    var showEXIFInFrame: Bool = true
    var dateStampEnabled: Bool = false
    var dateStampCustomText: String = ""
    var watermark: WatermarkSettings = .disabled

    static let none = FramingAndStampSettings()

    var isIdentity: Bool {
        frameStyle == .none && !dateStampEnabled && !watermark.isEnabled
    }
}

enum TextureOverlayStyle: String, CaseIterable, Identifiable, Codable {
    case none = "Không"
    case nightBokeh = "Bokeh đêm"
    case dappledSunlight = "Nắng xuyên lá"
    case rainGlass = "Mưa kính"

    var id: String { rawValue }
}

enum VintageLensStyle: String, CaseIterable, Identifiable, Codable {
    case none = "Không"
    case anamorphicBlue = "Anamorphic Xanh"
    case heliosSwirl = "Helios Xoáy"
    case leicaGlow = "Leica Glow"
    case lomoVignette = "Lomo Cổ Điển"

    var id: String { rawValue }
}

enum FlagshipCameraProfile: String, CaseIterable, Identifiable, Codable {
    case none = "Tắt"
    case fujiClassicChrome = "Fuji Classic Chrome"
    case fujiClassicNeg = "Fuji Classic Neg"
    case leicaM11 = "Leica M11 Look"
    case ricohGRPositive = "Ricoh GR Positive"
    case hasselbladNatural = "Hasselblad Natural"
    case kodakPortra400 = "Kodak Portra 400"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .none: return "Tắt"
        case .fujiClassicChrome: return "Fuji Chrome"
        case .fujiClassicNeg: return "Fuji Neg"
        case .leicaM11: return "Leica M11"
        case .ricohGRPositive: return "Ricoh GR"
        case .hasselbladNatural: return "Hasselblad"
        case .kodakPortra400: return "Portra 400"
        }
    }
}

struct SpotHealPoint: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var normalizedX: Double // 0...1 top-left UI coordinates
    var normalizedY: Double
    var radiusFraction: Double = 0.032
}

struct PortraitRetouchSettings: Codable, Equatable, Hashable {
    var skinSmooth: Double = 0.0   // 0...1
    var eyeBrighten: Double = 0.0  // 0...1
    var rosySkin: Double = 0.0     // 0...1

    static let identity = PortraitRetouchSettings()

    var isIdentity: Bool {
        skinSmooth < 0.005 && eyeBrighten < 0.005 && rosySkin < 0.005
    }
}

struct ColorSplashSettings: Codable, Equatable, Hashable {
    var isEnabled: Bool = false
    var targetHueDegrees: Double = 0.0  // 0...360° (0 = Đỏ)
    var toleranceDegrees: Double = 32.0 // 10...70°

    static let disabled = ColorSplashSettings()
}

struct TiltShiftSettings: Codable, Equatable, Hashable {
    var strength: Double = 0.0  // 0...1
    var focusY: Double = 0.5    // 0.15...0.85

    static let identity = TiltShiftSettings()

    var isIdentity: Bool { strength < 0.005 }
}

// MARK: - Complete Color Recipe / Adjustment Formula

struct ColorFormula: Codable, Equatable, Hashable {
    // 15 Core Sliders (all centered at 0.0 for clean mathematical interpolation)
    var exposure: Double = 0.0        // -2.0 ... +2.0 EV
    var brightness: Double = 0.0      // -0.5 ... +0.5
    var contrast: Double = 0.0        // -1.0 ... +1.0 (maps to CI contrast 1 + contrast * 0.5)
    var highlights: Double = 0.0      // -1.0 ... +1.0
    var shadows: Double = 0.0         // -1.0 ... +1.0
    var whites: Double = 0.0          // -1.0 ... +1.0
    var blacks: Double = 0.0          // -1.0 ... +1.0
    var temperature: Double = 0.0     // -1.0 ... +1.0 (cooler blue <-> warmer amber)
    var tint: Double = 0.0            // -1.0 ... +1.0 (green <-> magenta)
    var saturation: Double = 0.0      // -1.0 ... +1.0 (-1.0 = full B&W monochrome)
    var vibrance: Double = 0.0        // -1.0 ... +1.0
    var sharpness: Double = 0.0       //  0.0 ... +1.0
    var clarity: Double = 0.0         // -1.0 ... +1.0
    var softBlur: Double = 0.0        //  0.0 ... +1.0 (Dreamy / glow haze)
    var grain: Double = 0.0           //  0.0 ... +1.0 (Film grain)
    var vignette: Double = 0.0        //  0.0 ... +1.0 (Dark corners)
    var backgroundBlur: Double = 0.0  //  0.0 ... +1.0 (Depth/Portrait bokeh blur)

    // Cinema Film FX (Halation, Light Leak, Film Dust)
    var halation: Double = 0.0        // 0.0 ... 1.0 (CineStill red glow around highlights)
    var lightLeakStyle: LightLeakStyle = .none
    var lightLeakIntensity: Double = 0.0 // 0.0 ... 1.0
    var filmDust: Double = 0.0        // 0.0 ... 1.0

    // Pro Repair, Optical & AI Retouch (Packs 2, 5, 6)
    var autoEnhance: Bool = false
    var dehaze: Double = 0.0          // 0.0 ... 1.0
    var noiseReduction: Double = 0.0  // 0.0 ... 1.0
    var perspectiveVertical: Double = 0.0   // -1.0 ... +1.0
    var perspectiveHorizontal: Double = 0.0 // -1.0 ... +1.0
    var portraitRetouch: PortraitRetouchSettings = .identity
    var spotHealPoints: [SpotHealPoint] = []
    var colorSplash: ColorSplashSettings = .disabled
    var tiltShift: TiltShiftSettings = .identity
    var textureOverlayStyle: TextureOverlayStyle = .none
    var textureOverlayIntensity: Double = 0.0
    var vintageLensStyle: VintageLensStyle = .none
    var vintageLensIntensity: Double = 0.0
    var motionBlurAmount: Double = 0.0
    var motionBlurAngle: Double = 0.0
    var zoomBlurAmount: Double = 0.0
    var vhsRetroAmount: Double = 0.0
    var photoRestoreAmount: Double = 0.0
    var cameraProfile: FlagshipCameraProfile = .none
    var cameraProfileIntensity: Double = 1.0
    var godRaysIntensity: Double = 0.0
    var godRaysX: Double = 0.78
    var godRaysY: Double = 0.85
    var prismFlareIntensity: Double = 0.0

    // Local Masking (Subject & Sky Gradient)
    var masking: LocalMaskingSettings = .identity

    // Advanced Color Room
    var curves: RGBToneCurves = .identity
    var hsl: HSLSettings = .empty
    var splitToning: SplitToning = .identity
    var selectiveColor: SelectiveColorSettings = .identity

    // Monochrome / Sepia stylistic tint flags (interpolated cleanly)
    var monochromeStrength: Double = 0.0 // 0...1
    var sepiaStrength: Double = 0.0      // 0...1

    static let identity = ColorFormula()

    init(
        exposure: Double = 0.0,
        brightness: Double = 0.0,
        contrast: Double = 0.0,
        highlights: Double = 0.0,
        shadows: Double = 0.0,
        whites: Double = 0.0,
        blacks: Double = 0.0,
        temperature: Double = 0.0,
        tint: Double = 0.0,
        saturation: Double = 0.0,
        vibrance: Double = 0.0,
        sharpness: Double = 0.0,
        clarity: Double = 0.0,
        softBlur: Double = 0.0,
        grain: Double = 0.0,
        vignette: Double = 0.0,
        backgroundBlur: Double = 0.0,
        halation: Double = 0.0,
        lightLeakStyle: LightLeakStyle = .none,
        lightLeakIntensity: Double = 0.0,
        filmDust: Double = 0.0,
        autoEnhance: Bool = false,
        dehaze: Double = 0.0,
        noiseReduction: Double = 0.0,
        perspectiveVertical: Double = 0.0,
        perspectiveHorizontal: Double = 0.0,
        portraitRetouch: PortraitRetouchSettings = .identity,
        spotHealPoints: [SpotHealPoint] = [],
        colorSplash: ColorSplashSettings = .disabled,
        tiltShift: TiltShiftSettings = .identity,
        textureOverlayStyle: TextureOverlayStyle = .none,
        textureOverlayIntensity: Double = 0.0,
        vintageLensStyle: VintageLensStyle = .none,
        vintageLensIntensity: Double = 0.0,
        motionBlurAmount: Double = 0.0,
        motionBlurAngle: Double = 0.0,
        zoomBlurAmount: Double = 0.0,
        vhsRetroAmount: Double = 0.0,
        photoRestoreAmount: Double = 0.0,
        cameraProfile: FlagshipCameraProfile = .none,
        cameraProfileIntensity: Double = 1.0,
        godRaysIntensity: Double = 0.0,
        godRaysX: Double = 0.78,
        godRaysY: Double = 0.85,
        prismFlareIntensity: Double = 0.0,
        masking: LocalMaskingSettings = .identity,
        curves: RGBToneCurves = .identity,
        hsl: HSLSettings = .empty,
        splitToning: SplitToning = .identity,
        selectiveColor: SelectiveColorSettings = .identity,
        monochromeStrength: Double = 0.0,
        sepiaStrength: Double = 0.0
    ) {
        self.exposure = exposure
        self.brightness = brightness
        self.contrast = contrast
        self.highlights = highlights
        self.shadows = shadows
        self.whites = whites
        self.blacks = blacks
        self.temperature = temperature
        self.tint = tint
        self.saturation = saturation
        self.vibrance = vibrance
        self.sharpness = sharpness
        self.clarity = clarity
        self.softBlur = softBlur
        self.grain = grain
        self.vignette = vignette
        self.backgroundBlur = backgroundBlur
        self.halation = halation
        self.lightLeakStyle = lightLeakStyle
        self.lightLeakIntensity = lightLeakIntensity
        self.filmDust = filmDust
        self.autoEnhance = autoEnhance
        self.dehaze = dehaze
        self.noiseReduction = noiseReduction
        self.perspectiveVertical = perspectiveVertical
        self.perspectiveHorizontal = perspectiveHorizontal
        self.portraitRetouch = portraitRetouch
        self.spotHealPoints = spotHealPoints
        self.colorSplash = colorSplash
        self.tiltShift = tiltShift
        self.textureOverlayStyle = textureOverlayStyle
        self.textureOverlayIntensity = textureOverlayIntensity
        self.vintageLensStyle = vintageLensStyle
        self.vintageLensIntensity = vintageLensIntensity
        self.motionBlurAmount = motionBlurAmount
        self.motionBlurAngle = motionBlurAngle
        self.zoomBlurAmount = zoomBlurAmount
        self.vhsRetroAmount = vhsRetroAmount
        self.photoRestoreAmount = photoRestoreAmount
        self.cameraProfile = cameraProfile
        self.cameraProfileIntensity = cameraProfileIntensity
        self.godRaysIntensity = godRaysIntensity
        self.godRaysX = godRaysX
        self.godRaysY = godRaysY
        self.prismFlareIntensity = prismFlareIntensity
        self.masking = masking
        self.curves = curves
        self.hsl = hsl
        self.splitToning = splitToning
        self.selectiveColor = selectiveColor
        self.monochromeStrength = monochromeStrength
        self.sepiaStrength = sepiaStrength
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exposure = try c.decodeIfPresent(Double.self, forKey: .exposure) ?? 0
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 0
        contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 0
        highlights = try c.decodeIfPresent(Double.self, forKey: .highlights) ?? 0
        shadows = try c.decodeIfPresent(Double.self, forKey: .shadows) ?? 0
        whites = try c.decodeIfPresent(Double.self, forKey: .whites) ?? 0
        blacks = try c.decodeIfPresent(Double.self, forKey: .blacks) ?? 0
        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature) ?? 0
        tint = try c.decodeIfPresent(Double.self, forKey: .tint) ?? 0
        saturation = try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 0
        vibrance = try c.decodeIfPresent(Double.self, forKey: .vibrance) ?? 0
        sharpness = try c.decodeIfPresent(Double.self, forKey: .sharpness) ?? 0
        clarity = try c.decodeIfPresent(Double.self, forKey: .clarity) ?? 0
        softBlur = try c.decodeIfPresent(Double.self, forKey: .softBlur) ?? 0
        grain = try c.decodeIfPresent(Double.self, forKey: .grain) ?? 0
        vignette = try c.decodeIfPresent(Double.self, forKey: .vignette) ?? 0
        backgroundBlur = try c.decodeIfPresent(Double.self, forKey: .backgroundBlur) ?? 0
        halation = try c.decodeIfPresent(Double.self, forKey: .halation) ?? 0
        lightLeakStyle = try c.decodeIfPresent(LightLeakStyle.self, forKey: .lightLeakStyle) ?? .none
        lightLeakIntensity = try c.decodeIfPresent(Double.self, forKey: .lightLeakIntensity) ?? 0
        filmDust = try c.decodeIfPresent(Double.self, forKey: .filmDust) ?? 0
        autoEnhance = try c.decodeIfPresent(Bool.self, forKey: .autoEnhance) ?? false
        dehaze = try c.decodeIfPresent(Double.self, forKey: .dehaze) ?? 0
        noiseReduction = try c.decodeIfPresent(Double.self, forKey: .noiseReduction) ?? 0
        perspectiveVertical = try c.decodeIfPresent(Double.self, forKey: .perspectiveVertical) ?? 0
        perspectiveHorizontal = try c.decodeIfPresent(Double.self, forKey: .perspectiveHorizontal) ?? 0
        portraitRetouch = try c.decodeIfPresent(PortraitRetouchSettings.self, forKey: .portraitRetouch) ?? .identity
        spotHealPoints = try c.decodeIfPresent([SpotHealPoint].self, forKey: .spotHealPoints) ?? []
        colorSplash = try c.decodeIfPresent(ColorSplashSettings.self, forKey: .colorSplash) ?? .disabled
        tiltShift = try c.decodeIfPresent(TiltShiftSettings.self, forKey: .tiltShift) ?? .identity
        textureOverlayStyle = try c.decodeIfPresent(TextureOverlayStyle.self, forKey: .textureOverlayStyle) ?? .none
        textureOverlayIntensity = try c.decodeIfPresent(Double.self, forKey: .textureOverlayIntensity) ?? 0
        vintageLensStyle = try c.decodeIfPresent(VintageLensStyle.self, forKey: .vintageLensStyle) ?? .none
        vintageLensIntensity = try c.decodeIfPresent(Double.self, forKey: .vintageLensIntensity) ?? 0
        motionBlurAmount = try c.decodeIfPresent(Double.self, forKey: .motionBlurAmount) ?? 0
        motionBlurAngle = try c.decodeIfPresent(Double.self, forKey: .motionBlurAngle) ?? 0
        zoomBlurAmount = try c.decodeIfPresent(Double.self, forKey: .zoomBlurAmount) ?? 0
        vhsRetroAmount = try c.decodeIfPresent(Double.self, forKey: .vhsRetroAmount) ?? 0
        photoRestoreAmount = try c.decodeIfPresent(Double.self, forKey: .photoRestoreAmount) ?? 0
        cameraProfile = try c.decodeIfPresent(FlagshipCameraProfile.self, forKey: .cameraProfile) ?? .none
        cameraProfileIntensity = try c.decodeIfPresent(Double.self, forKey: .cameraProfileIntensity) ?? 1.0
        godRaysIntensity = try c.decodeIfPresent(Double.self, forKey: .godRaysIntensity) ?? 0
        godRaysX = try c.decodeIfPresent(Double.self, forKey: .godRaysX) ?? 0.78
        godRaysY = try c.decodeIfPresent(Double.self, forKey: .godRaysY) ?? 0.85
        prismFlareIntensity = try c.decodeIfPresent(Double.self, forKey: .prismFlareIntensity) ?? 0
        masking = try c.decodeIfPresent(LocalMaskingSettings.self, forKey: .masking) ?? .identity
        curves = try c.decodeIfPresent(RGBToneCurves.self, forKey: .curves) ?? .identity
        hsl = try c.decodeIfPresent(HSLSettings.self, forKey: .hsl) ?? .empty
        splitToning = try c.decodeIfPresent(SplitToning.self, forKey: .splitToning) ?? .identity
        selectiveColor = try c.decodeIfPresent(SelectiveColorSettings.self, forKey: .selectiveColor) ?? .identity
        monochromeStrength = try c.decodeIfPresent(Double.self, forKey: .monochromeStrength) ?? 0
        sepiaStrength = try c.decodeIfPresent(Double.self, forKey: .sepiaStrength) ?? 0
    }

    var isIdentity: Bool {
        abs(exposure) < 0.001 &&
        abs(brightness) < 0.001 &&
        abs(contrast) < 0.001 &&
        abs(highlights) < 0.001 &&
        abs(shadows) < 0.001 &&
        abs(whites) < 0.001 &&
        abs(blacks) < 0.001 &&
        abs(temperature) < 0.001 &&
        abs(tint) < 0.001 &&
        abs(saturation) < 0.001 &&
        abs(vibrance) < 0.001 &&
        abs(sharpness) < 0.001 &&
        abs(clarity) < 0.001 &&
        abs(softBlur) < 0.001 &&
        abs(grain) < 0.001 &&
        abs(vignette) < 0.001 &&
        abs(backgroundBlur) < 0.001 &&
        abs(halation) < 0.001 &&
        (lightLeakStyle == .none || abs(lightLeakIntensity) < 0.001) &&
        abs(filmDust) < 0.001 &&
        !autoEnhance &&
        abs(dehaze) < 0.001 &&
        abs(noiseReduction) < 0.001 &&
        abs(perspectiveVertical) < 0.001 &&
        abs(perspectiveHorizontal) < 0.001 &&
        portraitRetouch.isIdentity &&
        spotHealPoints.isEmpty &&
        !colorSplash.isEnabled &&
        tiltShift.isIdentity &&
        (textureOverlayStyle == .none || abs(textureOverlayIntensity) < 0.001) &&
        (vintageLensStyle == .none || abs(vintageLensIntensity) < 0.001) &&
        abs(motionBlurAmount) < 0.001 &&
        abs(zoomBlurAmount) < 0.001 &&
        abs(vhsRetroAmount) < 0.001 &&
        abs(photoRestoreAmount) < 0.001 &&
        (cameraProfile == .none || abs(cameraProfileIntensity) < 0.001) &&
        abs(godRaysIntensity) < 0.001 &&
        abs(prismFlareIntensity) < 0.001 &&
        masking.isIdentity &&
        abs(monochromeStrength) < 0.001 &&
        abs(sepiaStrength) < 0.001 &&
        curves.isIdentity &&
        hsl.isIdentity &&
        splitToning.isIdentity &&
        selectiveColor.isIdentity
    }

    /// True parameter-level interpolation between 0% (original) and 100% (full recipe).
    func scaled(by intensity: Double) -> ColorFormula {
        let t = max(0.0, min(1.0, intensity))
        if t <= 0.0001 { return .identity }
        if t >= 0.9999 { return self }

        return ColorFormula(
            exposure: exposure * t,
            brightness: brightness * t,
            contrast: contrast * t,
            highlights: highlights * t,
            shadows: shadows * t,
            whites: whites * t,
            blacks: blacks * t,
            temperature: temperature * t,
            tint: tint * t,
            saturation: saturation * t,
            vibrance: vibrance * t,
            sharpness: sharpness * t,
            clarity: clarity * t,
            softBlur: softBlur * t,
            grain: grain * t,
            vignette: vignette * t,
            backgroundBlur: backgroundBlur * t,
            halation: halation * t,
            lightLeakStyle: lightLeakStyle,
            lightLeakIntensity: lightLeakIntensity * t,
            filmDust: filmDust * t,
            autoEnhance: autoEnhance,
            dehaze: dehaze * t,
            noiseReduction: noiseReduction * t,
            perspectiveVertical: perspectiveVertical * t,
            perspectiveHorizontal: perspectiveHorizontal * t,
            portraitRetouch: portraitRetouch,
            spotHealPoints: spotHealPoints,
            colorSplash: colorSplash,
            tiltShift: tiltShift,
            textureOverlayStyle: textureOverlayStyle,
            textureOverlayIntensity: textureOverlayIntensity * t,
            vintageLensStyle: vintageLensStyle,
            vintageLensIntensity: vintageLensIntensity * t,
            motionBlurAmount: motionBlurAmount * t,
            motionBlurAngle: motionBlurAngle,
            zoomBlurAmount: zoomBlurAmount * t,
            vhsRetroAmount: vhsRetroAmount * t,
            photoRestoreAmount: photoRestoreAmount * t,
            cameraProfile: cameraProfile,
            cameraProfileIntensity: cameraProfileIntensity * t,
            godRaysIntensity: godRaysIntensity * t,
            godRaysX: godRaysX,
            godRaysY: godRaysY,
            prismFlareIntensity: prismFlareIntensity * t,
            masking: masking,
            curves: curves.scaled(by: t),
            hsl: hsl.scaled(by: t),
            splitToning: splitToning.scaled(by: t),
            selectiveColor: selectiveColor.scaled(by: t),
            monochromeStrength: monochromeStrength * t,
            sepiaStrength: sepiaStrength * t
        )
    }

    /// Combines a scaled preset formula with user's manual overrides non-destructively.
    func combined(with manual: ColorFormula) -> ColorFormula {
        ColorFormula(
            exposure: max(-2.5, min(2.5, exposure + manual.exposure)),
            brightness: max(-0.6, min(0.6, brightness + manual.brightness)),
            contrast: max(-1.0, min(1.2, contrast + manual.contrast)),
            highlights: max(-1.0, min(1.0, highlights + manual.highlights)),
            shadows: max(-1.0, min(1.0, shadows + manual.shadows)),
            whites: max(-1.0, min(1.0, whites + manual.whites)),
            blacks: max(-1.0, min(1.0, blacks + manual.blacks)),
            temperature: max(-1.0, min(1.0, temperature + manual.temperature)),
            tint: max(-1.0, min(1.0, tint + manual.tint)),
            saturation: max(-1.0, min(1.2, saturation + manual.saturation)),
            vibrance: max(-1.0, min(1.2, vibrance + manual.vibrance)),
            sharpness: max(0.0, min(1.2, sharpness + manual.sharpness)),
            clarity: max(-1.0, min(1.2, clarity + manual.clarity)),
            softBlur: max(0.0, min(1.0, softBlur + manual.softBlur)),
            grain: max(0.0, min(1.0, grain + manual.grain)),
            vignette: max(0.0, min(1.0, vignette + manual.vignette)),
            backgroundBlur: max(0.0, min(1.0, backgroundBlur + manual.backgroundBlur)),
            halation: max(0.0, min(1.0, halation + manual.halation)),
            lightLeakStyle: manual.lightLeakStyle != .none ? manual.lightLeakStyle : lightLeakStyle,
            lightLeakIntensity: max(0.0, min(1.0, lightLeakIntensity + manual.lightLeakIntensity)),
            filmDust: max(0.0, min(1.0, filmDust + manual.filmDust)),
            autoEnhance: autoEnhance || manual.autoEnhance,
            dehaze: max(0.0, min(1.0, dehaze + manual.dehaze)),
            noiseReduction: max(0.0, min(1.0, noiseReduction + manual.noiseReduction)),
            perspectiveVertical: max(-1.0, min(1.0, perspectiveVertical + manual.perspectiveVertical)),
            perspectiveHorizontal: max(-1.0, min(1.0, perspectiveHorizontal + manual.perspectiveHorizontal)),
            portraitRetouch: manual.portraitRetouch.isIdentity ? portraitRetouch : manual.portraitRetouch,
            spotHealPoints: manual.spotHealPoints.isEmpty ? spotHealPoints : manual.spotHealPoints,
            colorSplash: manual.colorSplash.isEnabled ? manual.colorSplash : colorSplash,
            tiltShift: manual.tiltShift.isIdentity ? tiltShift : manual.tiltShift,
            textureOverlayStyle: manual.textureOverlayStyle != .none ? manual.textureOverlayStyle : textureOverlayStyle,
            textureOverlayIntensity: max(0.0, min(1.0, textureOverlayIntensity + manual.textureOverlayIntensity)),
            vintageLensStyle: manual.vintageLensStyle != .none ? manual.vintageLensStyle : vintageLensStyle,
            vintageLensIntensity: max(0.0, min(1.0, vintageLensIntensity + manual.vintageLensIntensity)),
            motionBlurAmount: max(0.0, min(1.0, motionBlurAmount + manual.motionBlurAmount)),
            motionBlurAngle: abs(manual.motionBlurAmount) > 0.005 ? manual.motionBlurAngle : motionBlurAngle,
            zoomBlurAmount: max(0.0, min(1.0, zoomBlurAmount + manual.zoomBlurAmount)),
            vhsRetroAmount: max(0.0, min(1.0, vhsRetroAmount + manual.vhsRetroAmount)),
            photoRestoreAmount: max(0.0, min(1.0, photoRestoreAmount + manual.photoRestoreAmount)),
            cameraProfile: manual.cameraProfile != .none ? manual.cameraProfile : cameraProfile,
            cameraProfileIntensity: manual.cameraProfile != .none ? manual.cameraProfileIntensity : cameraProfileIntensity,
            godRaysIntensity: max(0.0, min(1.0, godRaysIntensity + manual.godRaysIntensity)),
            godRaysX: manual.godRaysIntensity > 0.005 ? manual.godRaysX : godRaysX,
            godRaysY: manual.godRaysIntensity > 0.005 ? manual.godRaysY : godRaysY,
            prismFlareIntensity: max(0.0, min(1.0, prismFlareIntensity + manual.prismFlareIntensity)),
            masking: manual.masking.isIdentity ? masking : manual.masking,
            curves: curves.combined(with: manual.curves),
            hsl: hsl.combined(with: manual.hsl),
            splitToning: splitToning.combined(with: manual.splitToning),
            selectiveColor: manual.selectiveColor.isIdentity ? selectiveColor : manual.selectiveColor,
            monochromeStrength: max(0.0, min(1.0, monochromeStrength + manual.monochromeStrength)),
            sepiaStrength: max(0.0, min(1.0, sepiaStrength + manual.sepiaStrength))
        )
    }
}

// MARK: - Complete Non-Destructive Edit State

struct EditRecipeState: Codable, Equatable, Hashable {
    var selectedPresetID: String? = nil
    var presetIntensity: Double = 1.0 // 0.0 ... 1.0
    var manualFormula: ColorFormula = .identity
    var transform: CropTransform = .identity
    var framing: FramingAndStampSettings = .none
    var importedLUTName: String? = nil
    var importedLUTIntensity: Double = 1.0

    static let original = EditRecipeState()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selectedPresetID = try c.decodeIfPresent(String.self, forKey: .selectedPresetID)
        presetIntensity = try c.decodeIfPresent(Double.self, forKey: .presetIntensity) ?? 1.0
        manualFormula = try c.decodeIfPresent(ColorFormula.self, forKey: .manualFormula) ?? .identity
        transform = try c.decodeIfPresent(CropTransform.self, forKey: .transform) ?? .identity
        framing = try c.decodeIfPresent(FramingAndStampSettings.self, forKey: .framing) ?? .none
        importedLUTName = try c.decodeIfPresent(String.self, forKey: .importedLUTName)
        importedLUTIntensity = try c.decodeIfPresent(Double.self, forKey: .importedLUTIntensity) ?? 1.0
    }

    func effectiveFormula(presetFormula: ColorFormula?) -> ColorFormula {
        let base = presetFormula?.scaled(by: presetIntensity) ?? .identity
        return base.combined(with: manualFormula)
    }
}
