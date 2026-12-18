import Foundation

enum PresetLibrary {
    /// 63 genuinely unique, handcrafted photography color formulas across 10 categories (A..J).
    static let builtInPresets: [ColorPreset] = cinemaPresets
        + vintagePresets
        + clearPresets
        + koreanPresets
        + japanesePresets
        + streetPresets
        + portraitPresets
        + landscapePresets
        + monochromePresets
        + creativePresets

    static func presets(in category: PresetCategory, including custom: [ColorPreset] = []) -> [ColorPreset] {
        (builtInPresets + custom).filter { $0.category == category }
    }

    static func preset(withID id: String?, custom: [ColorPreset] = []) -> ColorPreset? {
        guard let id else { return nil }
        return (builtInPresets + custom).first { $0.id == id }
    }

    // MARK: - Helper Builders

    private static func makeFormula(
        exp: Double = 0, bright: Double = 0, cont: Double = 0,
        hi: Double = 0, sh: Double = 0, wh: Double = 0, bl: Double = 0,
        temp: Double = 0, tint: Double = 0, sat: Double = 0, vib: Double = 0,
        sharp: Double = 0, clar: Double = 0, blur: Double = 0,
        grain: Double = 0, vig: Double = 0,
        mono: Double = 0, sepia: Double = 0,
        masterCurve: ToneCurvePoints = .identity,
        redCurve: ToneCurvePoints = .identity,
        greenCurve: ToneCurvePoints = .identity,
        blueCurve: ToneCurvePoints = .identity,
        hsl: [HSLColorChannel: HSLAdjustment] = [:],
        split: SplitToning = .identity
    ) -> ColorFormula {
        ColorFormula(
            exposure: exp,
            brightness: bright,
            contrast: cont,
            highlights: hi,
            shadows: sh,
            whites: wh,
            blacks: bl,
            temperature: temp,
            tint: tint,
            saturation: sat,
            vibrance: vib,
            sharpness: sharp,
            clarity: clar,
            softBlur: blur,
            grain: grain,
            vignette: vig,
            backgroundBlur: 0,
            curves: RGBToneCurves(master: masterCurve, red: redCurve, green: greenCurve, blue: blueCurve),
            hsl: HSLSettings(adjustments: hsl),
            splitToning: split,
            selectiveColor: .identity,
            monochromeStrength: mono,
            sepiaStrength: sepia
        )
    }

    // MARK: - A. ĐIỆN ẢNH (8)

    private static let cinemaPresets: [ColorPreset] = [
        ColorPreset(
            id: "cinema_pro",
            name: "Cinema Pro",
            category: .cinema,
            descriptionVN: "Tương phản điện ảnh sâu, vùng tối xanh lục lam nhẹ và vùng sáng ấm cân bằng.",
            badgeHex: "D6B779",
            formula: makeFormula(
                exp: -0.08, cont: 0.24, hi: -0.22, sh: 0.14, bl: 0.08,
                temp: 0.08, sat: -0.10, vib: 0.14, clar: 0.18, grain: 0.14, vig: 0.24,
                masterCurve: ToneCurvePoints(p0: 0.04, p1: 0.22, p2: 0.50, p3: 0.77, p4: 0.96),
                split: SplitToning(highlightHue: 42, highlightSaturation: 0.26, shadowHue: 198, shadowSaturation: 0.34, balance: -0.1)
            )
        ),
        ColorPreset(
            id: "hollywood",
            name: "Hollywood",
            category: .cinema,
            descriptionVN: "Phong cách bom tấn rạp chiếu với ánh vàng hổ phách và bóng đổ xanh thẫm.",
            badgeHex: "E59A4B",
            formula: makeFormula(
                exp: 0.05, cont: 0.32, hi: -0.30, sh: 0.18, wh: 0.10, bl: -0.12,
                temp: 0.16, tint: -0.05, sat: -0.06, vib: 0.20, sharp: 0.22, clar: 0.22, vig: 0.28,
                hsl: [
                    .orange: HSLAdjustment(hue: -0.12, saturation: 0.22, luminance: 0.08),
                    .blue: HSLAdjustment(hue: -0.18, saturation: 0.15, luminance: -0.15)
                ],
                split: SplitToning(highlightHue: 36, highlightSaturation: 0.35, shadowHue: 205, shadowSaturation: 0.40, balance: 0.0)
            )
        ),
        ColorPreset(
            id: "teal_orange",
            name: "Teal Orange",
            category: .cinema,
            descriptionVN: "Tương phản màu xanh cổ vịt – cam kinh điển, nổi bật chủ thể và ánh đèn.",
            badgeHex: "2A9D8F",
            formula: makeFormula(
                cont: 0.26, hi: -0.18, sh: 0.20, temp: 0.04, sat: -0.04, vib: 0.26, clar: 0.16, vig: 0.20,
                hsl: [
                    .orange: HSLAdjustment(hue: -0.08, saturation: 0.36, luminance: 0.06),
                    .yellow: HSLAdjustment(hue: -0.35, saturation: 0.18, luminance: 0.0),
                    .green: HSLAdjustment(hue: 0.55, saturation: -0.25, luminance: -0.10),
                    .aqua: HSLAdjustment(hue: 0.12, saturation: 0.38, luminance: -0.06),
                    .blue: HSLAdjustment(hue: -0.28, saturation: 0.25, luminance: -0.12)
                ],
                split: SplitToning(highlightHue: 34, highlightSaturation: 0.42, shadowHue: 186, shadowSaturation: 0.48, balance: 0.05)
            )
        ),
        ColorPreset(
            id: "film_drama",
            name: "Film Drama",
            category: .cinema,
            descriptionVN: "Kịch tính giàu chiều sâu với sắc tối trầm, hạt phim mịn và độ rõ nét cao.",
            badgeHex: "9C6644",
            formula: makeFormula(
                exp: -0.18, cont: 0.38, hi: -0.28, sh: -0.10, bl: 0.06,
                temp: 0.12, sat: -0.24, vib: 0.10, clar: 0.32, grain: 0.26, vig: 0.36,
                masterCurve: ToneCurvePoints(p0: 0.05, p1: 0.19, p2: 0.48, p3: 0.76, p4: 0.94),
                split: SplitToning(highlightHue: 44, highlightSaturation: 0.22, shadowHue: 215, shadowSaturation: 0.28, balance: -0.2)
            )
        ),
        ColorPreset(
            id: "dark_cinema",
            name: "Dark Cinema",
            category: .cinema,
            descriptionVN: "Tông điện ảnh tối huyền bí, nhấn mạnh ánh sáng điểm và giảm bão hòa nền.",
            badgeHex: "495057",
            formula: makeFormula(
                exp: -0.34, cont: 0.30, hi: -0.35, sh: -0.18, bl: 0.04,
                temp: -0.14, sat: -0.32, clar: 0.24, grain: 0.20, vig: 0.42,
                masterCurve: ToneCurvePoints(p0: 0.03, p1: 0.16, p2: 0.44, p3: 0.74, p4: 0.92),
                split: SplitToning(highlightHue: 205, highlightSaturation: 0.18, shadowHue: 218, shadowSaturation: 0.34, balance: -0.25)
            )
        ),
        ColorPreset(
            id: "movie_night",
            name: "Movie Night",
            category: .cinema,
            descriptionVN: "Tối ưu cảnh đêm với ánh sáng vàng ấm và bầu trời xanh thẫm sâu lắng.",
            badgeHex: "3D5A80",
            formula: makeFormula(
                exp: -0.12, cont: 0.22, hi: -0.24, sh: 0.26, bl: -0.06,
                temp: -0.22, tint: 0.08, sat: 0.04, vib: 0.22, grain: 0.18, vig: 0.32,
                hsl: [
                    .yellow: HSLAdjustment(hue: -0.15, saturation: 0.28, luminance: 0.10),
                    .blue: HSLAdjustment(hue: -0.12, saturation: 0.30, luminance: -0.18)
                ],
                split: SplitToning(highlightHue: 48, highlightSaturation: 0.30, shadowHue: 224, shadowSaturation: 0.42, balance: -0.15)
            )
        ),
        ColorPreset(
            id: "urban_film",
            name: "Urban Film",
            category: .cinema,
            descriptionVN: "Phim nhựa đô thị sắc lạnh ánh xanh lá trầm, gợi cảm giác phim Hồng Kông.",
            badgeHex: "3A7D6C",
            formula: makeFormula(
                exp: -0.06, cont: 0.20, hi: -0.15, sh: 0.16, bl: 0.10,
                temp: -0.08, tint: -0.18, sat: -0.14, clar: 0.20, grain: 0.28, vig: 0.26,
                greenCurve: ToneCurvePoints(p0: 0.03, p1: 0.27, p2: 0.52, p3: 0.76, p4: 0.97),
                split: SplitToning(highlightHue: 52, highlightSaturation: 0.24, shadowHue: 162, shadowSaturation: 0.36, balance: -0.1)
            )
        ),
        ColorPreset(
            id: "classic_cinema",
            name: "Classic Cinema",
            category: .cinema,
            descriptionVN: "Chất phim 35mm cổ điển cân bằng, dải sáng mềm và sắc đỏ trầm tinh tế.",
            badgeHex: "B5835A",
            formula: makeFormula(
                cont: 0.18, hi: -0.20, sh: 0.12, wh: -0.06, bl: 0.12,
                temp: 0.14, sat: -0.16, vib: 0.08, grain: 0.32, vig: 0.22,
                masterCurve: ToneCurvePoints(p0: 0.06, p1: 0.24, p2: 0.50, p3: 0.76, p4: 0.95),
                hsl: [.red: HSLAdjustment(hue: 0.08, saturation: -0.12, luminance: -0.08)]
            )
        )
    ]

    // MARK: - B. HOÀI CỔ (8)

    private static let vintagePresets: [ColorPreset] = [
        ColorPreset(
            id: "vintage_soul",
            name: "Vintage Soul",
            category: .vintage,
            descriptionVN: "Tông ấm hoài niệm sâu lắng, đen mờ nhẹ và hạt phim ấm áp.",
            badgeHex: "C98A5B",
            formula: makeFormula(
                exp: 0.04, cont: 0.08, hi: -0.22, sh: 0.22, bl: 0.18,
                temp: 0.28, tint: 0.06, sat: -0.22, grain: 0.34, vig: 0.30, sepia: 0.18,
                masterCurve: ToneCurvePoints(p0: 0.09, p1: 0.26, p2: 0.50, p3: 0.74, p4: 0.93)
            )
        ),
        ColorPreset(
            id: "retro_90s",
            name: "Retro 90s",
            category: .vintage,
            descriptionVN: "Sắc màu máy ảnh du lịch thập niên 90 với ánh lục nhẹ và màu đỏ rực nhẹ.",
            badgeHex: "D4A373",
            formula: makeFormula(
                exp: 0.08, cont: 0.14, hi: -0.12, sh: 0.18, bl: 0.14,
                temp: 0.18, tint: -0.14, sat: -0.08, vib: 0.14, grain: 0.38, vig: 0.22,
                hsl: [
                    .green: HSLAdjustment(hue: 0.22, saturation: -0.18, luminance: -0.06),
                    .yellow: HSLAdjustment(hue: -0.12, saturation: 0.20, luminance: 0.04)
                ],
                split: SplitToning(highlightHue: 58, highlightSaturation: 0.25, shadowHue: 148, shadowSaturation: 0.22, balance: 0.0)
            )
        ),
        ColorPreset(
            id: "analog_film",
            name: "Analog Film",
            category: .vintage,
            descriptionVN: "Giả lập cuộn phim Kodak ấm mịn với đường cong S mềm và hạt phim thật.",
            badgeHex: "E09F3E",
            formula: makeFormula(
                cont: 0.16, hi: -0.25, sh: 0.20, wh: -0.08, bl: 0.12,
                temp: 0.22, tint: 0.04, sat: -0.10, vib: 0.12, grain: 0.36, vig: 0.18,
                redCurve: ToneCurvePoints(p0: 0.02, p1: 0.26, p2: 0.52, p3: 0.77, p4: 0.98),
                blueCurve: ToneCurvePoints(p0: 0.04, p1: 0.24, p2: 0.48, p3: 0.72, p4: 0.92)
            )
        ),
        ColorPreset(
            id: "old_memories",
            name: "Old Memories",
            category: .vintage,
            descriptionVN: "Ký ức phai màu nhẹ nhàng, độ tương phản thấp và phủ sương ấm.",
            badgeHex: "B08968",
            formula: makeFormula(
                exp: 0.10, cont: -0.14, hi: -0.28, sh: 0.30, bl: 0.26,
                temp: 0.32, sat: -0.34, blur: 0.14, grain: 0.30, vig: 0.34, sepia: 0.26,
                masterCurve: ToneCurvePoints(p0: 0.13, p1: 0.30, p2: 0.52, p3: 0.74, p4: 0.91)
            )
        ),
        ColorPreset(
            id: "faded_film",
            name: "Faded Film",
            category: .vintage,
            descriptionVN: "Vùng đen nâng cao mờ lì đặc trưng ảnh tráng phim cũ, dịu mắt.",
            badgeHex: "A89F91",
            formula: makeFormula(
                cont: -0.08, hi: -0.18, sh: 0.24, wh: -0.12, bl: 0.30,
                temp: 0.10, sat: -0.28, grain: 0.28, vig: 0.20,
                masterCurve: ToneCurvePoints(p0: 0.16, p1: 0.31, p2: 0.52, p3: 0.73, p4: 0.90),
                split: SplitToning(highlightHue: 45, highlightSaturation: 0.18, shadowHue: 210, shadowSaturation: 0.20, balance: 0.0)
            )
        ),
        ColorPreset(
            id: "classic_brown",
            name: "Classic Brown",
            category: .vintage,
            descriptionVN: "Sắc nâu sô-cô-la sang trọng, phù hợp quán cà phê, gỗ và thời trang cổ điển.",
            badgeHex: "7F5539",
            formula: makeFormula(
                exp: -0.10, cont: 0.22, hi: -0.20, sh: 0.10, bl: 0.10,
                temp: 0.34, tint: 0.08, sat: -0.30, clar: 0.14, grain: 0.22, vig: 0.32, sepia: 0.22,
                hsl: [
                    .orange: HSLAdjustment(hue: -0.10, saturation: -0.10, luminance: -0.12),
                    .green: HSLAdjustment(hue: -0.25, saturation: -0.45, luminance: -0.15)
                ]
            )
        ),
        ColorPreset(
            id: "nostalgia",
            name: "Nostalgia",
            category: .vintage,
            descriptionVN: "Ánh nắng chiều hoài niệm pha chút tím hồng dịu nơi vùng tối.",
            badgeHex: "BC6C25",
            formula: makeFormula(
                exp: 0.06, cont: 0.10, hi: -0.24, sh: 0.22, bl: 0.14,
                temp: 0.26, tint: 0.12, sat: -0.18, blur: 0.10, grain: 0.26, vig: 0.24,
                split: SplitToning(highlightHue: 40, highlightSaturation: 0.34, shadowHue: 285, shadowSaturation: 0.22, balance: 0.1)
            )
        ),
        ColorPreset(
            id: "sepia_story",
            name: "Sepia Story",
            category: .vintage,
            descriptionVN: "Tông nâu Sepia nghệ thuật kể chuyện, giữ trọn chi tiết sáng tối.",
            badgeHex: "9C7A54",
            formula: makeFormula(
                cont: 0.20, hi: -0.18, sh: 0.14, bl: 0.10,
                clar: 0.18, grain: 0.32, vig: 0.38, sepia: 0.68,
                masterCurve: ToneCurvePoints(p0: 0.06, p1: 0.24, p2: 0.50, p3: 0.75, p4: 0.94)
            )
        )
    ]

    // MARK: - C. TRONG TRẺO (7)

    private static let clearPresets: [ColorPreset] = [
        ColorPreset(
            id: "pure_light",
            name: "Pure Light",
            category: .clear,
            descriptionVN: "Sáng trong tinh khiết, màu sắc trung thực và vùng sáng thanh thoát.",
            badgeHex: "89D2DC",
            formula: makeFormula(
                exp: 0.24, bright: 0.06, cont: 0.06, hi: -0.12, sh: 0.28, wh: 0.14,
                temp: -0.06, sat: -0.04, vib: 0.16, sharp: 0.20, clar: 0.08
            )
        ),
        ColorPreset(
            id: "fresh_day",
            name: "Fresh Day",
            category: .clear,
            descriptionVN: "Tươi mát tràn đầy năng lượng, xanh lá và xanh trời trong vắt.",
            badgeHex: "48CAE4",
            formula: makeFormula(
                exp: 0.18, cont: 0.12, hi: -0.10, sh: 0.24, wh: 0.10,
                temp: -0.10, tint: -0.04, sat: 0.06, vib: 0.24, sharp: 0.22,
                hsl: [
                    .blue: HSLAdjustment(hue: -0.06, saturation: 0.20, luminance: 0.08),
                    .green: HSLAdjustment(hue: 0.08, saturation: 0.18, luminance: 0.10)
                ]
            )
        ),
        ColorPreset(
            id: "soft_white",
            name: "Soft White",
            category: .clear,
            descriptionVN: "Trắng sữa mềm mại tối giản, giảm tương phản gắt cho ảnh nội thất & đời sống.",
            badgeHex: "E2E8F0",
            formula: makeFormula(
                exp: 0.28, cont: -0.10, hi: -0.22, sh: 0.34, wh: 0.16, bl: 0.08,
                temp: -0.04, sat: -0.16, vib: 0.08, clar: -0.08
            )
        ),
        ColorPreset(
            id: "clean_look",
            name: "Clean Look",
            category: .clear,
            descriptionVN: "Gọn gàng sắc nét chuẩn thương mại, cân bằng trắng sạch và độ trong cao.",
            badgeHex: "90E0EF",
            formula: makeFormula(
                exp: 0.14, cont: 0.14, hi: -0.14, sh: 0.20, wh: 0.12, bl: -0.06,
                temp: -0.08, sat: 0.02, vib: 0.18, sharp: 0.32, clar: 0.18
            )
        ),
        ColorPreset(
            id: "bright_morning",
            name: "Bright Morning",
            category: .clear,
            descriptionVN: "Ánh nắng sớm tinh khôi pha vàng nhẹ ở vùng sáng, tươi tắn rạng rỡ.",
            badgeHex: "FDE68A",
            formula: makeFormula(
                exp: 0.26, cont: 0.08, hi: -0.14, sh: 0.30, wh: 0.12,
                temp: 0.10, sat: 0.04, vib: 0.20, sharp: 0.16,
                split: SplitToning(highlightHue: 48, highlightSaturation: 0.18, shadowHue: 200, shadowSaturation: 0.08, balance: 0.2)
            )
        ),
        ColorPreset(
            id: "natural_skin",
            name: "Natural Skin",
            category: .clear,
            descriptionVN: "Giữ màu da tự nhiên hồng hào, cân bằng ánh sáng dịu nhẹ không bị ám vàng.",
            badgeHex: "F4C2A6",
            formula: makeFormula(
                exp: 0.16, cont: 0.06, hi: -0.18, sh: 0.24,
                temp: 0.04, tint: 0.06, sat: -0.06, vib: 0.14, sharp: 0.12,
                hsl: [
                    .orange: HSLAdjustment(hue: 0.04, saturation: -0.08, luminance: 0.12),
                    .yellow: HSLAdjustment(hue: -0.06, saturation: -0.14, luminance: 0.08)
                ]
            )
        ),
        ColorPreset(
            id: "airy_tone",
            name: "Airy Tone",
            category: .clear,
            descriptionVN: "Nhẹ bẫng bay bổng kiểu ảnh cưới ngoài trời với bóng sáng cao và màu pastel.",
            badgeHex: "BDE0FE",
            formula: makeFormula(
                exp: 0.32, cont: -0.08, hi: -0.26, sh: 0.38, wh: 0.14, bl: 0.10,
                temp: -0.06, sat: -0.18, vib: 0.12, blur: 0.08,
                hsl: [.green: HSLAdjustment(hue: 0.12, saturation: -0.28, luminance: 0.16)]
            )
        )
    ]

    // MARK: - D. HÀN QUỐC (7)

    private static let koreanPresets: [ColorPreset] = [
        ColorPreset(
            id: "seoul_soft",
            name: "Seoul Soft",
            category: .korean,
            descriptionVN: "Phong cách Seoul dịu nhẹ, da sáng mịn và tông xanh lam pastel thanh lịch.",
            badgeHex: "F2B5C8",
            formula: makeFormula(
                exp: 0.22, cont: -0.08, hi: -0.20, sh: 0.32, bl: 0.10,
                temp: -0.08, tint: 0.10, sat: -0.14, vib: 0.12, blur: 0.10,
                hsl: [
                    .orange: HSLAdjustment(hue: 0.06, saturation: -0.12, luminance: 0.14),
                    .blue: HSLAdjustment(hue: -0.08, saturation: -0.16, luminance: 0.12)
                ],
                split: SplitToning(highlightHue: 340, highlightSaturation: 0.14, shadowHue: 215, shadowSaturation: 0.14, balance: 0.1)
            )
        ),
        ColorPreset(
            id: "seoul_spring",
            name: "Seoul Spring",
            category: .korean,
            descriptionVN: "Mùa xuân Hàn Quốc rực rỡ ánh hoa đào, nắng nhẹ và sắc lá non trong trẻo.",
            badgeHex: "FFAFCC",
            formula: makeFormula(
                exp: 0.24, cont: 0.04, hi: -0.16, sh: 0.28,
                temp: 0.06, tint: 0.14, sat: 0.04, vib: 0.22, blur: 0.08,
                hsl: [
                    .red: HSLAdjustment(hue: -0.12, saturation: 0.14, luminance: 0.10),
                    .magenta: HSLAdjustment(hue: -0.08, saturation: 0.20, luminance: 0.12),
                    .green: HSLAdjustment(hue: -0.10, saturation: -0.10, luminance: 0.14)
                ]
            )
        ),
        ColorPreset(
            id: "korean_film",
            name: "Korean Film",
            category: .korean,
            descriptionVN: "Chất phim indie Hàn Quốc trong trẻo pha chút lạnh xanh dương ở vùng tối.",
            badgeHex: "A2D2FF",
            formula: makeFormula(
                exp: 0.12, cont: 0.10, hi: -0.22, sh: 0.26, bl: 0.14,
                temp: -0.12, tint: 0.04, sat: -0.16, grain: 0.22,
                masterCurve: ToneCurvePoints(p0: 0.08, p1: 0.27, p2: 0.52, p3: 0.76, p4: 0.95),
                split: SplitToning(highlightHue: 42, highlightSaturation: 0.14, shadowHue: 212, shadowSaturation: 0.26, balance: -0.1)
            )
        ),
        ColorPreset(
            id: "pastel_mood",
            name: "Pastel Mood",
            category: .korean,
            descriptionVN: "Bảng màu kẹo pastel ngọt ngào, giảm độ gắt và nâng sáng đều toàn khung hình.",
            badgeHex: "CDB4DB",
            formula: makeFormula(
                exp: 0.26, cont: -0.16, hi: -0.26, sh: 0.36, bl: 0.16,
                temp: -0.04, tint: 0.12, sat: -0.20, vib: 0.24, blur: 0.12,
                split: SplitToning(highlightHue: 325, highlightSaturation: 0.20, shadowHue: 235, shadowSaturation: 0.18, balance: 0.0)
            )
        ),
        ColorPreset(
            id: "milky_white",
            name: "Milky White",
            category: .korean,
            descriptionVN: "Sắc trắng sữa kem mịn, rất hợp ảnh chân dung trong nhà và quán cà phê sáng.",
            badgeHex: "F8EDEB",
            formula: makeFormula(
                exp: 0.30, bright: 0.06, cont: -0.14, hi: -0.28, sh: 0.36, wh: 0.12, bl: 0.14,
                temp: 0.04, tint: 0.04, sat: -0.24, clar: -0.10, blur: 0.10
            )
        ),
        ColorPreset(
            id: "soft_pink",
            name: "Soft Pink",
            category: .korean,
            descriptionVN: "Phủ ánh hồng phấn lãng mạn, làm nổi bật làn da trắng hồng tự nhiên.",
            badgeHex: "F9BEC7",
            formula: makeFormula(
                exp: 0.20, cont: -0.06, hi: -0.18, sh: 0.28,
                temp: 0.04, tint: 0.22, sat: -0.08, vib: 0.14, blur: 0.12,
                split: SplitToning(highlightHue: 345, highlightSaturation: 0.26, shadowHue: 320, shadowSaturation: 0.14, balance: 0.15)
            )
        ),
        ColorPreset(
            id: "gentle_day",
            name: "Gentle Day",
            category: .korean,
            descriptionVN: "Nhật ký ngày nắng dịu êm, tông kem ấm nhẹ nhàng dễ chịu.",
            badgeHex: "FAEDCD",
            formula: makeFormula(
                exp: 0.18, cont: 0.02, hi: -0.20, sh: 0.26, bl: 0.08,
                temp: 0.12, tint: 0.04, sat: -0.12, vib: 0.10, grain: 0.12,
                split: SplitToning(highlightHue: 46, highlightSaturation: 0.18, shadowHue: 195, shadowSaturation: 0.10, balance: 0.1)
            )
        )
    ]

    // MARK: - E. NHẬT BẢN (6)

    private static let japanesePresets: [ColorPreset] = [
        ColorPreset(
            id: "tokyo_film",
            name: "Tokyo Film",
            category: .japanese,
            descriptionVN: "Phim Nhật hiện đại với sắc xanh cyan đặc trưng, tương phản gọn và hạt mịn.",
            badgeHex: "56CFE1",
            formula: makeFormula(
                exp: 0.12, cont: 0.12, hi: -0.22, sh: 0.24, bl: 0.10,
                temp: -0.18, tint: -0.06, sat: -0.12, vib: 0.14, grain: 0.24,
                hsl: [
                    .blue: HSLAdjustment(hue: -0.16, saturation: 0.18, luminance: 0.06),
                    .green: HSLAdjustment(hue: 0.24, saturation: -0.18, luminance: -0.04)
                ],
                split: SplitToning(highlightHue: 190, highlightSaturation: 0.16, shadowHue: 204, shadowSaturation: 0.24, balance: -0.1)
            )
        ),
        ColorPreset(
            id: "kyoto_morning",
            name: "Kyoto Morning",
            category: .japanese,
            descriptionVN: "Sớm mai Kyoto tĩnh lặng với sắc xanh rêu cổ kính và ánh sương dịu nhẹ.",
            badgeHex: "7FB069",
            formula: makeFormula(
                exp: 0.14, cont: 0.06, hi: -0.24, sh: 0.28, bl: 0.12,
                temp: -0.06, tint: -0.10, sat: -0.18, vib: 0.12, grain: 0.18,
                hsl: [
                    .green: HSLAdjustment(hue: 0.16, saturation: -0.12, luminance: -0.08),
                    .yellow: HSLAdjustment(hue: 0.10, saturation: -0.16, luminance: 0.06)
                ]
            )
        ),
        ColorPreset(
            id: "japanese_vintage",
            name: "Japanese Vintage",
            category: .japanese,
            descriptionVN: "Máy phim cổ Nhật Bản với tông vàng ngà ấm áp và bóng xanh trầm tĩnh.",
            badgeHex: "C2A878",
            formula: makeFormula(
                exp: 0.04, cont: 0.10, hi: -0.26, sh: 0.22, bl: 0.18,
                temp: 0.16, tint: -0.08, sat: -0.24, grain: 0.34, vig: 0.22,
                masterCurve: ToneCurvePoints(p0: 0.10, p1: 0.27, p2: 0.51, p3: 0.75, p4: 0.93),
                split: SplitToning(highlightHue: 48, highlightSaturation: 0.24, shadowHue: 192, shadowSaturation: 0.26, balance: -0.05)
            )
        ),
        ColorPreset(
            id: "soft_nature",
            name: "Soft Nature",
            category: .japanese,
            descriptionVN: "Thiên nhiên thanh thoát kiểu tạp chí Nhật, màu xanh dịu mắt không gắt.",
            badgeHex: "84A98C",
            formula: makeFormula(
                exp: 0.18, cont: -0.04, hi: -0.20, sh: 0.30,
                temp: -0.08, tint: -0.06, sat: -0.16, vib: 0.18,
                hsl: [
                    .green: HSLAdjustment(hue: 0.18, saturation: -0.14, luminance: 0.10),
                    .aqua: HSLAdjustment(hue: 0.08, saturation: 0.14, luminance: 0.08)
                ]
            )
        ),
        ColorPreset(
            id: "fuji_mood",
            name: "Fuji Mood",
            category: .japanese,
            descriptionVN: "Cảm hứng giả lập Classic Chrome / Pro Neg với sắc xanh lục sâu và đỏ trầm.",
            badgeHex: "52796F",
            formula: makeFormula(
                exp: 0.02, cont: 0.20, hi: -0.24, sh: 0.16, bl: 0.08,
                temp: -0.06, tint: -0.10, sat: -0.14, vib: 0.12, clar: 0.12, grain: 0.26,
                hsl: [
                    .red: HSLAdjustment(hue: 0.10, saturation: -0.16, luminance: -0.08),
                    .green: HSLAdjustment(hue: 0.28, saturation: -0.20, luminance: -0.10),
                    .blue: HSLAdjustment(hue: -0.18, saturation: -0.12, luminance: -0.06)
                ],
                split: SplitToning(highlightHue: 45, highlightSaturation: 0.12, shadowHue: 175, shadowSaturation: 0.22, balance: -0.15)
            )
        ),
        ColorPreset(
            id: "sakura_pink",
            name: "Sakura Pink",
            category: .japanese,
            descriptionVN: "Mùa hoa anh đào Nhật Bản trong trẻo, hồng phấn dịu và bầu trời xanh ngọc.",
            badgeHex: "FFB3C6",
            formula: makeFormula(
                exp: 0.22, cont: -0.04, hi: -0.18, sh: 0.28,
                temp: -0.06, tint: 0.18, sat: -0.06, vib: 0.20, blur: 0.10,
                hsl: [
                    .magenta: HSLAdjustment(hue: -0.10, saturation: 0.28, luminance: 0.12),
                    .blue: HSLAdjustment(hue: -0.12, saturation: 0.14, luminance: 0.10)
                ]
            )
        )
    ]

    // MARK: - F. ĐƯỜNG PHỐ (6)

    private static let streetPresets: [ColorPreset] = [
        ColorPreset(
            id: "street_pro",
            name: "Street Pro",
            category: .street,
            descriptionVN: "Tương phản cao sắc sảo, nổi bật kết cấu mặt đường, kiến trúc và chuyển động.",
            badgeHex: "9AA5B1",
            formula: makeFormula(
                exp: -0.06, cont: 0.34, hi: -0.24, sh: 0.12, wh: 0.08, bl: -0.10,
                temp: -0.04, sat: -0.22, vib: 0.14, sharp: 0.34, clar: 0.36, grain: 0.18, vig: 0.26
            )
        ),
        ColorPreset(
            id: "urban_night",
            name: "Urban Night",
            category: .street,
            descriptionVN: "Phố đêm hiện đại, giữ ánh đèn rực rỡ trong nền trời xanh đen sâu thẳm.",
            badgeHex: "4361EE",
            formula: makeFormula(
                exp: -0.14, cont: 0.28, hi: -0.32, sh: 0.22, bl: -0.08,
                temp: -0.24, tint: 0.08, sat: 0.08, vib: 0.24, clar: 0.24, vig: 0.32,
                split: SplitToning(highlightHue: 40, highlightSaturation: 0.28, shadowHue: 228, shadowSaturation: 0.42, balance: -0.2)
            )
        ),
        ColorPreset(
            id: "concrete",
            name: "Concrete",
            category: .street,
            descriptionVN: "Tông bê tông xám lạnh tối giản, giữ điểm nhấn màu cam và đỏ đô thị.",
            badgeHex: "6C757D",
            formula: makeFormula(
                cont: 0.26, hi: -0.20, sh: 0.14, bl: 0.06,
                temp: -0.14, sat: -0.52, sharp: 0.26, clar: 0.34, vig: 0.22,
                hsl: [
                    .orange: HSLAdjustment(hue: 0.0, saturation: 0.42, luminance: 0.0),
                    .red: HSLAdjustment(hue: 0.0, saturation: 0.38, luminance: 0.0)
                ]
            )
        ),
        ColorPreset(
            id: "city_lights",
            name: "City Lights",
            category: .street,
            descriptionVN: "Ánh đèn thành phố lung linh với độ sống động cao và ánh vàng cam ấm.",
            badgeHex: "F77F00",
            formula: makeFormula(
                exp: -0.06, cont: 0.24, hi: -0.26, sh: 0.24,
                temp: 0.10, sat: 0.10, vib: 0.32, sharp: 0.24, clar: 0.20, vig: 0.24,
                hsl: [
                    .yellow: HSLAdjustment(hue: -0.16, saturation: 0.32, luminance: 0.12),
                    .orange: HSLAdjustment(hue: -0.06, saturation: 0.28, luminance: 0.08)
                ]
            )
        ),
        ColorPreset(
            id: "street_documentary",
            name: "Street Documentary",
            category: .street,
            descriptionVN: "Phong cách phóng sự đời thường chân thực, trung tính và giàu hạt phim.",
            badgeHex: "8D99AE",
            formula: makeFormula(
                cont: 0.22, hi: -0.18, sh: 0.18, bl: 0.08,
                temp: 0.06, sat: -0.28, clar: 0.26, grain: 0.34, vig: 0.24,
                masterCurve: ToneCurvePoints(p0: 0.05, p1: 0.23, p2: 0.49, p3: 0.76, p4: 0.95)
            )
        ),
        ColorPreset(
            id: "neon_night",
            name: "Neon Night",
            category: .street,
            descriptionVN: "Đèn neon tím hồng – xanh điện nổi bật cho đường phố đêm sôi động.",
            badgeHex: "F72585",
            formula: makeFormula(
                exp: -0.12, cont: 0.30, hi: -0.28, sh: 0.20,
                temp: -0.26, tint: 0.26, sat: 0.18, vib: 0.36, clar: 0.22, vig: 0.30,
                hsl: [
                    .magenta: HSLAdjustment(hue: -0.08, saturation: 0.42, luminance: 0.10),
                    .aqua: HSLAdjustment(hue: 0.06, saturation: 0.42, luminance: 0.08),
                    .blue: HSLAdjustment(hue: -0.10, saturation: 0.30, luminance: -0.10)
                ]
            )
        )
    ]

    // MARK: - G. CHÂN DUNG (6)

    private static let portraitPresets: [ColorPreset] = [
        ColorPreset(
            id: "portrait_pro",
            name: "Portrait Pro",
            category: .portrait,
            descriptionVN: "Chân dung chuyên nghiệp cân bằng khối sáng khuôn mặt, da mịn tự nhiên.",
            badgeHex: "E4A988",
            formula: makeFormula(
                exp: 0.12, cont: 0.10, hi: -0.20, sh: 0.24, wh: 0.06,
                temp: 0.08, tint: 0.04, sat: -0.04, vib: 0.14, sharp: 0.18, clar: -0.06, vig: 0.16,
                hsl: [
                    .orange: HSLAdjustment(hue: 0.04, saturation: -0.06, luminance: 0.12),
                    .red: HSLAdjustment(hue: 0.06, saturation: -0.08, luminance: 0.06)
                ]
            )
        ),
        ColorPreset(
            id: "soft_skin",
            name: "Soft Skin",
            category: .portrait,
            descriptionVN: "Làm dịu độ gắt làn da, sáng mịn hồng hào nhờ giảm nhẹ clarity và ánh glow.",
            badgeHex: "F4B8A8",
            formula: makeFormula(
                exp: 0.18, cont: -0.06, hi: -0.24, sh: 0.30,
                temp: 0.06, tint: 0.08, sat: -0.08, vib: 0.10, clar: -0.18, blur: 0.14,
                hsl: [
                    .orange: HSLAdjustment(hue: 0.06, saturation: -0.12, luminance: 0.16),
                    .yellow: HSLAdjustment(hue: -0.08, saturation: -0.18, luminance: 0.10)
                ]
            )
        ),
        ColorPreset(
            id: "warm_portrait",
            name: "Warm Portrait",
            category: .portrait,
            descriptionVN: "Ánh sáng ấm áp gần gũi như chụp gần cửa sổ hoàng hôn, giàu cảm xúc.",
            badgeHex: "DD8E58",
            formula: makeFormula(
                exp: 0.10, cont: 0.12, hi: -0.22, sh: 0.22, bl: 0.06,
                temp: 0.22, tint: 0.06, sat: -0.06, vib: 0.16, vig: 0.18,
                split: SplitToning(highlightHue: 38, highlightSaturation: 0.24, shadowHue: 28, shadowSaturation: 0.12, balance: 0.15)
            )
        ),
        ColorPreset(
            id: "natural_face",
            name: "Natural Face",
            category: .portrait,
            descriptionVN: "Giữ trọn nét tự nhiên không chỉnh quá tay, cân sáng vùng mắt và tông da chuẩn.",
            badgeHex: "DDB892",
            formula: makeFormula(
                exp: 0.10, cont: 0.08, hi: -0.16, sh: 0.22,
                temp: 0.03, sat: 0.0, vib: 0.12, sharp: 0.16,
                hsl: [.orange: HSLAdjustment(hue: 0.02, saturation: -0.04, luminance: 0.08)]
            )
        ),
        ColorPreset(
            id: "golden_portrait",
            name: "Golden Portrait",
            category: .portrait,
            descriptionVN: "Nắng vàng mật ong bao phủ mái tóc và khuôn mặt, rực rỡ sang trọng.",
            badgeHex: "E9C46A",
            formula: makeFormula(
                exp: 0.14, cont: 0.14, hi: -0.24, sh: 0.24,
                temp: 0.28, tint: 0.04, sat: 0.02, vib: 0.22, blur: 0.08, vig: 0.18,
                split: SplitToning(highlightHue: 44, highlightSaturation: 0.34, shadowHue: 32, shadowSaturation: 0.16, balance: 0.2)
            )
        ),
        ColorPreset(
            id: "studio_light",
            name: "Studio Light",
            category: .portrait,
            descriptionVN: "Chất ảnh studio chuyên nghiệp, tương phản khối rõ, nền tối nhẹ và da sạch.",
            badgeHex: "C9ADA7",
            formula: makeFormula(
                exp: 0.06, cont: 0.22, hi: -0.18, sh: 0.12, wh: 0.10, bl: -0.08,
                temp: -0.02, sat: -0.10, vib: 0.10, sharp: 0.28, clar: 0.14, vig: 0.28,
                hsl: [.orange: HSLAdjustment(hue: 0.04, saturation: -0.08, luminance: 0.10)]
            )
        )
    ]

    // MARK: - H. PHONG CẢNH (6)

    private static let landscapePresets: [ColorPreset] = [
        ColorPreset(
            id: "green_forest",
            name: "Green Forest",
            category: .landscape,
            descriptionVN: "Rừng xanh sâu thẳm giàu sức sống, tăng chiều sâu tán lá và ánh nắng xuyên cây.",
            badgeHex: "40916C",
            formula: makeFormula(
                exp: -0.04, cont: 0.20, hi: -0.20, sh: 0.22,
                temp: 0.06, tint: -0.08, sat: 0.06, vib: 0.24, clar: 0.24, vig: 0.20,
                hsl: [
                    .green: HSLAdjustment(hue: 0.14, saturation: 0.24, luminance: -0.12),
                    .yellow: HSLAdjustment(hue: 0.18, saturation: 0.12, luminance: -0.06)
                ]
            )
        ),
        ColorPreset(
            id: "ocean_blue",
            name: "Ocean Blue",
            category: .landscape,
            descriptionVN: "Biển xanh ngọc bích trong vắt, cát trắng sáng và bầu trời nổi khối mây.",
            badgeHex: "0096C7",
            formula: makeFormula(
                exp: 0.12, cont: 0.18, hi: -0.24, sh: 0.20, wh: 0.10,
                temp: -0.14, sat: 0.08, vib: 0.28, sharp: 0.24, clar: 0.18,
                hsl: [
                    .aqua: HSLAdjustment(hue: -0.06, saturation: 0.34, luminance: 0.06),
                    .blue: HSLAdjustment(hue: -0.10, saturation: 0.28, luminance: -0.08)
                ]
            )
        ),
        ColorPreset(
            id: "mountain_air",
            name: "Mountain Air",
            category: .landscape,
            descriptionVN: "Không khí núi cao trong lành, tăng độ chi tiết dãy núi và mây mờ phía xa.",
            badgeHex: "457B9D",
            formula: makeFormula(
                exp: 0.06, cont: 0.22, hi: -0.26, sh: 0.26,
                temp: -0.12, sat: -0.08, vib: 0.20, sharp: 0.30, clar: 0.32,
                split: SplitToning(highlightHue: 200, highlightSaturation: 0.12, shadowHue: 215, shadowSaturation: 0.22, balance: -0.1)
            )
        ),
        ColorPreset(
            id: "golden_hour",
            name: "Golden Hour",
            category: .landscape,
            descriptionVN: "Giờ vàng rực rỡ với ánh nắng mật ong lan tỏa trên mặt đất và chân trời.",
            badgeHex: "F4A261",
            formula: makeFormula(
                exp: 0.08, cont: 0.16, hi: -0.28, sh: 0.24,
                temp: 0.34, tint: 0.06, sat: 0.10, vib: 0.28, clar: 0.16, vig: 0.18,
                hsl: [
                    .yellow: HSLAdjustment(hue: -0.18, saturation: 0.28, luminance: 0.06),
                    .orange: HSLAdjustment(hue: -0.08, saturation: 0.26, luminance: 0.06)
                ],
                split: SplitToning(highlightHue: 40, highlightSaturation: 0.36, shadowHue: 28, shadowSaturation: 0.14, balance: 0.2)
            )
        ),
        ColorPreset(
            id: "sunset_glow",
            name: "Sunset Glow",
            category: .landscape,
            descriptionVN: "Hoàng hôn cam đỏ pha tím lãng mạn, giữ rõ chi tiết mây rực sáng.",
            badgeHex: "E76F51",
            formula: makeFormula(
                exp: -0.04, cont: 0.24, hi: -0.34, sh: 0.22,
                temp: 0.30, tint: 0.18, sat: 0.14, vib: 0.30, blur: 0.06, vig: 0.24,
                split: SplitToning(highlightHue: 24, highlightSaturation: 0.38, shadowHue: 275, shadowSaturation: 0.26, balance: 0.05)
            )
        ),
        ColorPreset(
            id: "nature_film",
            name: "Nature Film",
            category: .landscape,
            descriptionVN: "Phong cảnh màu phim nhựa dịu mắt, xanh lục trầm ấm và vùng sáng mịn màng.",
            badgeHex: "606C38",
            formula: makeFormula(
                exp: 0.04, cont: 0.14, hi: -0.22, sh: 0.22, bl: 0.10,
                temp: 0.14, sat: -0.12, vib: 0.14, grain: 0.24, vig: 0.18,
                hsl: [
                    .green: HSLAdjustment(hue: -0.14, saturation: -0.12, luminance: -0.08),
                    .blue: HSLAdjustment(hue: -0.12, saturation: -0.18, luminance: 0.04)
                ]
            )
        )
    ]

    // MARK: - I. ĐEN TRẮNG (4)

    private static let monochromePresets: [ColorPreset] = [
        ColorPreset(
            id: "pure_mono",
            name: "Pure Mono",
            category: .monochrome,
            descriptionVN: "Đen trắng thuần khiết dải xám mượt mà, bảo toàn toàn bộ chi tiết sáng tối.",
            badgeHex: "E5E5E5",
            formula: makeFormula(
                exp: 0.06, cont: 0.18, hi: -0.16, sh: 0.18, wh: 0.08,
                sharp: 0.24, clar: 0.16, mono: 1.0
            )
        ),
        ColorPreset(
            id: "classic_noir",
            name: "Classic Noir",
            category: .monochrome,
            descriptionVN: "Phong cách phim Noir huyền bí, vùng tối sâu kịch tính và tối góc cổ điển.",
            badgeHex: "71717A",
            formula: makeFormula(
                exp: -0.18, cont: 0.44, hi: -0.20, sh: -0.22, wh: 0.12, bl: -0.14,
                clar: 0.32, grain: 0.26, vig: 0.44, mono: 1.0,
                masterCurve: ToneCurvePoints(p0: 0.0, p1: 0.16, p2: 0.46, p3: 0.78, p4: 1.0)
            )
        ),
        ColorPreset(
            id: "deep_contrast",
            name: "Deep Contrast",
            category: .monochrome,
            descriptionVN: "Đen trắng tương phản mạnh, sắc nét cao cho kiến trúc và chân dung ấn tượng.",
            badgeHex: "A1A1AA",
            formula: makeFormula(
                cont: 0.52, hi: 0.06, sh: -0.14, wh: 0.16, bl: -0.16,
                sharp: 0.36, clar: 0.40, vig: 0.22, mono: 1.0
            )
        ),
        ColorPreset(
            id: "silver_film",
            name: "Silver Film",
            category: .monochrome,
            descriptionVN: "Giả lập phim đen trắng tráng bạc Ilford với hạt phim đặc trưng và vùng đen lì.",
            badgeHex: "D4D4D8",
            formula: makeFormula(
                cont: 0.24, hi: -0.22, sh: 0.16, bl: 0.14,
                clar: 0.20, grain: 0.44, vig: 0.26, mono: 1.0,
                masterCurve: ToneCurvePoints(p0: 0.08, p1: 0.24, p2: 0.50, p3: 0.76, p4: 0.94)
            )
        )
    ]

    // MARK: - J. SÁNG TẠO (5)

    private static let creativePresets: [ColorPreset] = [
        ColorPreset(
            id: "dreamy",
            name: "Dreamy",
            category: .creative,
            descriptionVN: "Mơ màng phủ ánh sáng lan tỏa mềm mại, sắc hồng oải hương lãng mạn.",
            badgeHex: "C77DFF",
            formula: makeFormula(
                exp: 0.22, cont: -0.14, hi: -0.24, sh: 0.32, bl: 0.12,
                temp: 0.04, tint: 0.16, sat: -0.10, vib: 0.20, clar: -0.16, blur: 0.36,
                split: SplitToning(highlightHue: 335, highlightSaturation: 0.28, shadowHue: 258, shadowSaturation: 0.24, balance: 0.1)
            )
        ),
        ColorPreset(
            id: "cyberpunk",
            name: "Cyberpunk",
            category: .creative,
            descriptionVN: "Tương lai rực rỡ với tông xanh điện tử và tím hồng neon tương phản mạnh.",
            badgeHex: "00F5D4",
            formula: makeFormula(
                exp: -0.10, cont: 0.36, hi: -0.26, sh: 0.16,
                temp: -0.32, tint: 0.30, sat: 0.24, vib: 0.38, clar: 0.28, vig: 0.34,
                hsl: [
                    .aqua: HSLAdjustment(hue: 0.08, saturation: 0.50, luminance: 0.10),
                    .magenta: HSLAdjustment(hue: -0.06, saturation: 0.52, luminance: 0.10),
                    .purple: HSLAdjustment(hue: 0.08, saturation: 0.42, luminance: 0.05)
                ],
                split: SplitToning(highlightHue: 318, highlightSaturation: 0.38, shadowHue: 188, shadowSaturation: 0.46, balance: -0.05)
            )
        ),
        ColorPreset(
            id: "blue_hour",
            name: "Blue Hour",
            category: .creative,
            descriptionVN: "Giờ xanh chạng vạng trầm lắng, bầu trời xanh cobalt sâu và ánh đèn nổi bật.",
            badgeHex: "3A86FF",
            formula: makeFormula(
                exp: -0.12, cont: 0.22, hi: -0.22, sh: 0.18,
                temp: -0.34, tint: 0.04, sat: -0.06, vib: 0.22, clar: 0.18, vig: 0.28,
                split: SplitToning(highlightHue: 208, highlightSaturation: 0.28, shadowHue: 226, shadowSaturation: 0.42, balance: -0.15)
            )
        ),
        ColorPreset(
            id: "moody_blue",
            name: "Moody Blue",
            category: .creative,
            descriptionVN: "Xanh lam trầm cảm xúc, giảm bão hòa toàn cảnh và nâng nhẹ vùng tối mờ lì.",
            badgeHex: "5C7AEA",
            formula: makeFormula(
                exp: -0.16, cont: 0.18, hi: -0.26, sh: 0.10, bl: 0.12,
                temp: -0.22, sat: -0.34, clar: 0.20, grain: 0.22, vig: 0.34,
                masterCurve: ToneCurvePoints(p0: 0.07, p1: 0.22, p2: 0.48, p3: 0.74, p4: 0.93),
                split: SplitToning(highlightHue: 205, highlightSaturation: 0.20, shadowHue: 218, shadowSaturation: 0.36, balance: -0.2)
            )
        ),
        ColorPreset(
            id: "golden_luxury",
            name: "Golden Luxury",
            category: .creative,
            descriptionVN: "Vàng champagne sang trọng độc quyền CamID, bóng đổ đen than tinh tế.",
            badgeHex: "D6B779",
            formula: makeFormula(
                exp: -0.04, cont: 0.28, hi: -0.20, sh: 0.12, wh: 0.08, bl: -0.06,
                temp: 0.22, sat: -0.18, vib: 0.14, sharp: 0.26, clar: 0.22, vig: 0.30,
                hsl: [
                    .yellow: HSLAdjustment(hue: -0.10, saturation: 0.26, luminance: 0.08),
                    .orange: HSLAdjustment(hue: 0.06, saturation: 0.14, luminance: 0.06),
                    .blue: HSLAdjustment(hue: 0.0, saturation: -0.34, luminance: -0.12)
                ],
                split: SplitToning(highlightHue: 42, highlightSaturation: 0.36, shadowHue: 220, shadowSaturation: 0.18, balance: 0.15)
            )
        )
    ]
}
