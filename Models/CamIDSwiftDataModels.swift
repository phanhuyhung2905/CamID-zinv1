import Foundation
import SwiftData

@Model
final class SavedEditProject {
    @Attribute(.unique) var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var presetName: String
    var recipeData: Data
    var originalImageFileName: String
    var thumbnailJPEG: Data?

    init(
        id: UUID = UUID(),
        title: String,
        presetName: String,
        recipeData: Data,
        originalImageFileName: String,
        thumbnailJPEG: Data?
    ) {
        self.id = id
        self.title = title
        self.createdAt = Date()
        self.updatedAt = Date()
        self.presetName = presetName
        self.recipeData = recipeData
        self.originalImageFileName = originalImageFileName
        self.thumbnailJPEG = thumbnailJPEG
    }
}

@Model
final class CustomColorPreset {
    @Attribute(.unique) var id: String
    var name: String
    var categoryRaw: String
    var descriptionVN: String
    var badgeHex: String
    var formulaData: Data
    var createdAt: Date

    init(
        id: String = "custom_\(UUID().uuidString.prefix(8))",
        name: String,
        categoryRaw: String = PresetCategory.creative.rawValue,
        descriptionVN: String,
        badgeHex: String = "D6B779",
        formulaData: Data
    ) {
        self.id = id
        self.name = name
        self.categoryRaw = categoryRaw
        self.descriptionVN = descriptionVN
        self.badgeHex = badgeHex
        self.formulaData = formulaData
        self.createdAt = Date()
    }

    func toColorPreset() -> ColorPreset? {
        guard let formula = try? JSONDecoder().decode(ColorFormula.self, from: formulaData) else {
            return nil
        }
        let cat = PresetCategory(rawValue: categoryRaw) ?? .creative
        return ColorPreset(
            id: id,
            name: name,
            category: cat,
            descriptionVN: descriptionVN,
            badgeHex: badgeHex,
            formula: formula,
            isCustom: true
        )
    }
}

@Model
final class FavoritePresetEntry {
    @Attribute(.unique) var presetID: String
    var addedAt: Date

    init(presetID: String) {
        self.presetID = presetID
        self.addedAt = Date()
    }
}

@Model
final class LessonProgressEntry {
    @Attribute(.unique) var lessonID: Int
    var isCompleted: Bool
    var lastOpenedAt: Date

    init(lessonID: Int, isCompleted: Bool) {
        self.lessonID = lessonID
        self.isCompleted = isCompleted
        self.lastOpenedAt = Date()
    }
}

@Model
final class EditHistoryRecord {
    @Attribute(.unique) var id: UUID
    var date: Date
    var presetUsed: String
    var summaryVN: String
    var thumbnailJPEG: Data?

    init(id: UUID = UUID(), presetUsed: String, summaryVN: String, thumbnailJPEG: Data?) {
        self.id = id
        self.date = Date()
        self.presetUsed = presetUsed
        self.summaryVN = summaryVN
        self.thumbnailJPEG = thumbnailJPEG
    }
}
