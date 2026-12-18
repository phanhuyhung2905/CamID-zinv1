import SwiftUI
import SwiftData

@main
struct CamIDApp: App {
    @StateObject private var cameraService = CameraService()
    @StateObject private var photoLibrary = PhotoLibraryService()
    @StateObject private var editorVM = PhotoEditorViewModel()
    @StateObject private var preferences = PreferencesStore()

    @State private var showSplash = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                if showSplash {
                    SplashScreenView()
                        .transition(.opacity)
                } else if !preferences.hasCompletedOnboarding {
                    OnboardingView {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            preferences.hasCompletedOnboarding = true
                        }
                    }
                    .transition(.opacity)
                } else {
                    RootTabView(
                        cameraService: cameraService,
                        photoLibrary: photoLibrary,
                        editorVM: editorVM,
                        preferences: preferences
                    )
                    .transition(.opacity)
                }
            }
            .preferredColorScheme(.dark)
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) {
                    withAnimation(.easeOut(duration: 0.35)) {
                        showSplash = false
                    }
                }
            }
        }
        .modelContainer(for: [
            SavedEditProject.self,
            CustomColorPreset.self,
            FavoritePresetEntry.self,
            LessonProgressEntry.self,
            EditHistoryRecord.self
        ])
    }
}
