import Foundation

enum LessonDiagramStyle: String, Codable {
    case overview
    case aperture
    case iso
    case shutter
    case exposureTriangle
    case ruleOfThirds
    case portrait
    case landscape
    case street
    case night
    case naturalLight
    case whiteBalance
    case colorGrading
    case cinemaStyle
}

struct LearningLesson: Identifiable, Hashable {
    let id: Int
    let numberLabel: String
    let title: String
    let subtitle: String
    let durationMinutes: Int
    let level: String
    let diagramStyle: LessonDiagramStyle
    let explanation: String
    let realExample: String
    let tips: [String]
    let practiceExercise: String
}
