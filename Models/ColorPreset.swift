import Foundation
import SwiftUI

enum PresetCategory: String, CaseIterable, Identifiable, Codable {
    case cinema = "Điện ảnh"
    case vintage = "Hoài cổ"
    case clear = "Trong trẻo"
    case korean = "Hàn Quốc"
    case japanese = "Nhật Bản"
    case street = "Đường phố"
    case portrait = "Chân dung"
    case landscape = "Phong cảnh"
    case monochrome = "Đen trắng"
    case creative = "Sáng tạo"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .cinema: return "film.fill"
        case .vintage: return "clock.arrow.circlepath"
        case .clear: return "sun.max.fill"
        case .korean: return "heart.circle.fill"
        case .japanese: return "leaf.fill"
        case .street: return "building.2.fill"
        case .portrait: return "person.crop.rectangle.fill"
        case .landscape: return "mountain.2.fill"
        case .monochrome: return "circle.lefthalf.filled"
        case .creative: return "wand.and.stars"
        }
    }

    var accentHex: String {
        switch self {
        case .cinema: return "D6B779"
        case .vintage: return "C98A5B"
        case .clear: return "89D2DC"
        case .korean: return "F2B5C8"
        case .japanese: return "7FB069"
        case .street: return "9AA5B1"
        case .portrait: return "E4A988"
        case .landscape: return "52B788"
        case .monochrome: return "D4D4D8"
        case .creative: return "A78BFA"
        }
    }
}

struct ColorPreset: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let category: PresetCategory
    let descriptionVN: String
    let badgeHex: String
    let formula: ColorFormula
    var isCustom: Bool = false

    var accentColor: Color {
        Color(hex: badgeHex)
    }
}
