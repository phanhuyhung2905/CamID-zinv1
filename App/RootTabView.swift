import SwiftUI

struct RootTabView: View {
    @ObservedObject var cameraService: CameraService
    @ObservedObject var photoLibrary: PhotoLibraryService
    @ObservedObject var editorVM: PhotoEditorViewModel
    @ObservedObject var preferences: PreferencesStore

    // Default startup screen: Máy ảnh (Camera)
    @State private var selectedTab: CamIDTab = .camera
    @Namespace private var tabNamespace

    var body: some View {
        VStack(spacing: 0) {
            // Strictly bounded content area so bottom bar NEVER overlaps or hides controls
            ZStack {
                switch selectedTab {
                case .camera:
                    CameraView(
                        camera: cameraService,
                        photoLibrary: photoLibrary,
                        preferences: preferences,
                        onOpenGallery: {
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = .gallery }
                        },
                        onEditCapturedData: { data in
                            editorVM.loadImage(fromData: data, clearBatch: true)
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = .editor }
                        }
                    )
                case .editor:
                    PhotoEditorView(
                        vm: editorVM,
                        photoLibrary: photoLibrary,
                        preferences: preferences
                    )
                case .discover:
                    LearningHubView(
                        preferences: preferences,
                        onSelectPresetForEditing: { preset in
                            editorVM.selectPreset(preset)
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = .editor }
                        },
                        onOpenEditor: {
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = .editor }
                        },
                        onOpenCamera: {
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = .camera }
                        }
                    )
                case .gallery:
                    GalleryView(
                        photoLibrary: photoLibrary,
                        preferences: preferences,
                        onOpenPhotoInEditor: { data in
                            editorVM.loadImage(fromData: data, clearBatch: true)
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = .editor }
                        },
                        onOpenSavedProject: { project in
                            editorVM.openSavedProject(project, preferences: preferences)
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = .editor }
                        }
                    )
                case .profile:
                    PersonalProfileView(
                        preferences: preferences,
                        photoLibrary: photoLibrary,
                        onApplyPresetInEditor: { preset in
                            editorVM.selectPreset(preset)
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = .editor }
                        },
                        onOpenSavedProject: { project in
                            editorVM.openSavedProject(project, preferences: preferences)
                            withAnimation(.easeInOut(duration: 0.2)) { selectedTab = .editor }
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            // Fixed-height docked luxury 5-tab bar (never overlaps content!)
            bottomNavigationBar
        }
        .background(CamIDTheme.deepBlack.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .id(preferences.selectedSkin.rawValue)
    }

    private var bottomNavigationBar: some View {
        HStack(spacing: 2) {
            ForEach(CamIDTab.allCases) { tab in
                let isSelected = (selectedTab == tab)
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                        selectedTab = tab
                    }
                    preferences.triggerHaptic(.light)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 17, weight: isSelected ? .bold : .regular))
                        Text(tab.title)
                            .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? CamIDTheme.champagneGold : CamIDTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(CamIDTheme.champagneGold.opacity(0.14))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(CamIDTheme.champagneGold.opacity(0.35), lineWidth: 0.8)
                                )
                                .matchedGeometryEffect(id: "camid_active_tab", in: tabNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(
            CamIDTheme.deepBlack
                .overlay(Rectangle().frame(height: 0.7).foregroundStyle(Color.white.opacity(0.09)), alignment: .top)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}
