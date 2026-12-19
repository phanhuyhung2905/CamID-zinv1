import SwiftUI

enum CamIDSkin: String, CaseIterable, Identifiable {
    case champagne = "Vàng Champagne"
    case leicaRed = "Đỏ Leica M"
    case titanSilver = "Bạc Titan"
    case fujiEmerald = "Xanh Lục Fuji"

    var id: String { rawValue }

    var accentHex: String {
        switch self {
        case .champagne: return "D6B779"
        case .leicaRed: return "E04F45"
        case .titanSilver: return "CBD5E1"
        case .fujiEmerald: return "34C78A"
        }
    }

    var darkAccentHex: String {
        switch self {
        case .champagne: return "A88B52"
        case .leicaRed: return "B1362E"
        case .titanSilver: return "94A3B8"
        case .fujiEmerald: return "229968"
        }
    }

    var accentColor: Color { Color(hex: accentHex) }
    var darkAccentColor: Color { Color(hex: darkAccentHex) }

    static var active: CamIDSkin {
        let raw = UserDefaults.standard.string(forKey: "camid_selected_skin") ?? ""
        return CamIDSkin(rawValue: raw) ?? .champagne
    }
}

enum CamIDTheme {
    // Exact CamID Master Palette (Accent adapts live to selected CamID Skin!)
    static let charcoalBlack = Color(hex: "101114")   // Đen than
    static let deepBlack = Color(hex: "08090B")       // Đen sâu
    static let pureWhite = Color(hex: "F5F5F5")       // Trắng
    static var champagneGold: Color { CamIDSkin.active.accentColor }
    static var champagneDark: Color { CamIDSkin.active.darkAccentColor }
    static let surfaceGray = Color(hex: "24262B")     // Xám giao diện
    static let surfaceElevated = Color(hex: "1A1C21") // Bề mặt nổi
    static let subtleBorder = Color.white.opacity(0.10)
    static let textSecondary = Color(hex: "A2A6B0")
    static let textMuted = Color(hex: "6E737F")
    static let dangerRed = Color(hex: "E05252")
    static let successGreen = Color(hex: "4BB57B")
}

enum CamIDTab: Int, CaseIterable, Identifiable {
    case camera = 0
    case editor = 1
    case discover = 2
    case gallery = 3
    case profile = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .camera: return "Máy ảnh"
        case .editor: return "Chỉnh ảnh"
        case .discover: return "Khám phá"
        case .gallery: return "Thư viện"
        case .profile: return "Cá nhân"
        }
    }

    var icon: String {
        switch self {
        case .camera: return "camera.aperture"
        case .editor: return "slider.horizontal.3"
        case .discover: return "sparkles"
        case .gallery: return "photo.on.rectangle.angled"
        case .profile: return "person.crop.circle"
        }
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (214, 183, 121)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

struct CamIDCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 18
    var fill: Color = CamIDTheme.surfaceElevated
    var borderOpacity: Double = 0.11

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(borderOpacity), lineWidth: 0.9)
            )
    }
}

extension View {
    func camIDCard(cornerRadius: CGFloat = 18, fill: Color = CamIDTheme.surfaceElevated, borderOpacity: Double = 0.11) -> some View {
        modifier(CamIDCardModifier(cornerRadius: cornerRadius, fill: fill, borderOpacity: borderOpacity))
    }
}
