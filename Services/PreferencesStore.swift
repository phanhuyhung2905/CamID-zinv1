import Foundation
import UIKit

@MainActor
final class PreferencesStore: ObservableObject {
    @Published var hasCompletedOnboarding: Bool {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: "camid_onboarding_done") }
    }
    @Published var exportFormat: ExportImageFormat {
        didSet { UserDefaults.standard.set(exportFormat.rawValue, forKey: "camid_export_format") }
    }
    @Published var exportQuality: Double {
        didSet { UserDefaults.standard.set(exportQuality, forKey: "camid_export_quality") }
    }
    @Published var preserveOriginalAlways: Bool {
        didSet { UserDefaults.standard.set(preserveOriginalAlways, forKey: "camid_preserve_original") }
    }
    @Published var defaultShowRuleOfThirds: Bool {
        didSet { UserDefaults.standard.set(defaultShowRuleOfThirds, forKey: "camid_grid_thirds") }
    }
    @Published var defaultShowHorizon: Bool {
        didSet { UserDefaults.standard.set(defaultShowHorizon, forKey: "camid_grid_horizon") }
    }
    @Published var hapticFeedbackEnabled: Bool {
        didSet { UserDefaults.standard.set(hapticFeedbackEnabled, forKey: "camid_haptics") }
    }
    @Published var stripPrivacyMetadataOnExport: Bool {
        didSet { UserDefaults.standard.set(stripPrivacyMetadataOnExport, forKey: "camid_strip_privacy_exif") }
    }
    @Published var selectedSkin: CamIDSkin {
        didSet { UserDefaults.standard.set(selectedSkin.rawValue, forKey: "camid_selected_skin") }
    }
    @Published var completedQuestDays: Set<Int> {
        didSet { UserDefaults.standard.set(Array(completedQuestDays), forKey: "camid_quest_completed_days") }
    }

    // In-app clipboard for Copy / Paste adjustment parameters between photos
    @Published var copiedRecipe: EditRecipeState? = nil

    init() {
        let ud = UserDefaults.standard
        self.hasCompletedOnboarding = ud.bool(forKey: "camid_onboarding_done")
        self.exportFormat = ExportImageFormat(rawValue: ud.string(forKey: "camid_export_format") ?? "") ?? .jpeg
        let q = ud.double(forKey: "camid_export_quality")
        self.exportQuality = q > 0.1 ? q : 0.94
        self.preserveOriginalAlways = ud.object(forKey: "camid_preserve_original") as? Bool ?? true
        self.defaultShowRuleOfThirds = ud.object(forKey: "camid_grid_thirds") as? Bool ?? true
        self.defaultShowHorizon = ud.object(forKey: "camid_grid_horizon") as? Bool ?? true
        self.hapticFeedbackEnabled = ud.object(forKey: "camid_haptics") as? Bool ?? true
        self.stripPrivacyMetadataOnExport = ud.object(forKey: "camid_strip_privacy_exif") as? Bool ?? false
        self.selectedSkin = CamIDSkin(rawValue: ud.string(forKey: "camid_selected_skin") ?? "") ?? .champagne
        let savedQuest = ud.array(forKey: "camid_quest_completed_days") as? [Int] ?? []
        self.completedQuestDays = Set(savedQuest)
    }

    func toggleQuestDay(_ day: Int) {
        if completedQuestDays.contains(day) {
            completedQuestDays.remove(day)
        } else {
            completedQuestDays.insert(day)
        }
    }

    // MARK: - Local Project Image Directory (Non-Destructive Originals)

    var projectsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("CamIDProjects", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func saveProjectOriginalImageData(_ data: Data) -> String? {
        let fileName = "orig_\(UUID().uuidString).jpg"
        let url = projectsDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    func loadProjectOriginalImageData(fileName: String) -> Data? {
        let url = projectsDirectory.appendingPathComponent(fileName)
        return try? Data(contentsOf: url)
    }

    func deleteProjectOriginalImage(fileName: String) {
        let url = projectsDirectory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)
    }

    func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard hapticFeedbackEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
