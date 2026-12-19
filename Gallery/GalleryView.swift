import SwiftUI
import Photos
import SwiftData

struct GalleryView: View {
    @ObservedObject var photoLibrary: PhotoLibraryService
    @ObservedObject var preferences: PreferencesStore
    let onOpenPhotoInEditor: (Data) -> Void
    let onOpenSavedProject: (SavedEditProject) -> Void

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SavedEditProject.updatedAt, order: .reverse) private var savedProjects: [SavedEditProject]
    @Query(sort: \EditHistoryRecord.date, order: .reverse) private var editHistory: [EditHistoryRecord]

    @State private var activeSection: GallerySection = .recents
    @State private var searchText: String = ""
    @State private var selectedAlbum: PhotoAlbumSummary? = nil
    @State private var selectedAsset: IdentifiablePHAsset? = nil
    @State private var showPhotoMap = false
    @State private var showAICleaner = false
    @State private var showFeedPlanner = false
    @State private var showMuseumExhibition = false

    enum GallerySection: String, CaseIterable {
        case recents = "Ảnh chụp"
        case albums = "Album"
        case favorites = "Yêu thích"
        case projects = "Dự án"
        case history = "Lịch sử"
    }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4),
        GridItem(.flexible(), spacing: 4)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                VStack(spacing: 12) {
                    // Header
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Thư viện ảnh")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("Quản lý ảnh chụp, album và dự án không phá hủy")
                                .font(.caption)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                        Button {
                            photoLibrary.reloadLibrary()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(CamIDTheme.champagneGold)
                                .padding(9)
                                .background(CamIDTheme.surfaceElevated, in: Circle())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                    // Pro Gallery Utility Bar (#21 Photo Map, #25 AI Cleaner, #35 Feed Grid Planner)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button { showPhotoMap = true } label: {
                                Label("Bản đồ kỷ niệm", systemImage: "map.fill")
                                    .font(.caption.bold())
                                    .foregroundStyle(CamIDTheme.champagneGold)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(CamIDTheme.surfaceElevated, in: Capsule())
                                    .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.4), lineWidth: 0.8))
                            }
                            Button { showAICleaner = true } label: {
                                Label("AI Dọn ảnh mờ/trùng", systemImage: "sparkles.rectangle.stack")
                                    .font(.caption.bold())
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(CamIDTheme.surfaceElevated, in: Capsule())
                            }
                            Button { showFeedPlanner = true } label: {
                                Label("Lưới Feed 3 cột", systemImage: "square.grid.3x3.fill")
                                    .font(.caption.bold())
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(CamIDTheme.surfaceElevated, in: Capsule())
                            }
                            Button { showMuseumExhibition = true } label: {
                                Label("Triển lãm toàn màn", systemImage: "play.rectangle.on.rectangle.fill")
                                    .font(.caption.bold())
                                    .foregroundStyle(CamIDTheme.champagneGold)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(CamIDTheme.surfaceElevated, in: Capsule())
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    // Section Tabs
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(GallerySection.allCases, id: \.self) { sec in
                                Button {
                                    activeSection = sec
                                } label: {
                                    Text(sec.rawValue)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(activeSection == sec ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(activeSection == sec ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    // Search bar for albums / projects / history
                    if activeSection == .albums || activeSection == .projects || activeSection == .history {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(CamIDTheme.textSecondary)
                            TextField("Tìm kiếm trong \(activeSection.rawValue.lowercased())...", text: $searchText)
                                .foregroundStyle(CamIDTheme.pureWhite)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .camIDCard(cornerRadius: 12)
                        .padding(.horizontal, 16)
                    }

                    // Section Content
                    Group {
                        switch activeSection {
                        case .recents:
                            assetGridSection(assets: photoLibrary.recentAssets, emptyTitle: "Chưa có ảnh trong Thư viện")
                        case .favorites:
                            assetGridSection(assets: photoLibrary.favoriteAssets, emptyTitle: "Chưa có ảnh yêu thích")
                        case .albums:
                            albumsSection
                        case .projects:
                            projectsSection
                        case .history:
                            historySection
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .navigationBarHidden(true)
            .onAppear {
                photoLibrary.requestAccessAndLoad()
            }
            .sheet(isPresented: $showPhotoMap) {
                PhotoMapSheet(photoLibrary: photoLibrary, onOpenPhotoInEditor: onOpenPhotoInEditor)
            }
            .sheet(isPresented: $showAICleaner) {
                AIGalleryCleanerSheet(photoLibrary: photoLibrary)
            }
            .sheet(isPresented: $showFeedPlanner) {
                FeedGridPlannerSheet()
            }
            .fullScreenCover(isPresented: $showMuseumExhibition) {
                MuseumExhibitionView(assets: photoLibrary.recentAssets, photoLibrary: photoLibrary)
            }
            .sheet(item: $selectedAlbum) { album in
                AlbumDetailSheet(
                    album: album,
                    photoLibrary: photoLibrary,
                    onSelectAsset: { asset in
                        selectedAlbum = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            selectedAsset = IdentifiablePHAsset(asset: asset)
                        }
                    }
                )
            }
            .sheet(item: $selectedAsset) { wrapped in
                PhotoAssetDetailSheet(
                    asset: wrapped.asset,
                    photoLibrary: photoLibrary,
                    onEdit: { data in
                        selectedAsset = nil
                        onOpenPhotoInEditor(data)
                    }
                )
            }
        }
    }

    // MARK: - Asset Grid

    @ViewBuilder
    private func assetGridSection(assets: [PHAsset], emptyTitle: String) -> some View {
        if !photoLibrary.hasAccess {
            VStack(spacing: 14) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 42))
                    .foregroundStyle(CamIDTheme.champagneGold)
                Text("Cần quyền truy cập Thư viện Ảnh")
                    .font(.headline)
                    .foregroundStyle(CamIDTheme.pureWhite)
                Text("CamID chỉ đọc ảnh để bạn chỉnh sửa và không bao giờ tự ý sửa hay xóa ảnh gốc.")
                    .font(.caption)
                    .foregroundStyle(CamIDTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                ChampagnePrimaryButton(title: "Cấp quyền Thư viện", icon: "checkmark.shield") {
                    if photoLibrary.authorizationStatus == .denied,
                       let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    } else {
                        photoLibrary.requestAccessAndLoad()
                    }
                }
                .frame(maxWidth: 230)
            }
            .padding(.top, 50)
        } else if assets.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "photo.stack")
                    .font(.largeTitle)
                    .foregroundStyle(CamIDTheme.textMuted)
                Text(emptyTitle)
                    .font(.subheadline)
                    .foregroundStyle(CamIDTheme.textSecondary)
            }
            .padding(.top, 60)
        } else {
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: gridColumns, spacing: 4) {
                    ForEach(assets, id: \.localIdentifier) { asset in
                        AssetThumbnailCell(asset: asset, photoLibrary: photoLibrary)
                            .onTapGesture {
                                selectedAsset = IdentifiablePHAsset(asset: asset)
                            }
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - Albums List (Screen #16)

    private var albumsSection: some View {
        let filtered = searchText.isEmpty
            ? photoLibrary.albums
            : photoLibrary.albums.filter { $0.title.localizedCaseInsensitiveContains(searchText) }

        return ScrollView(showsIndicators: false) {
            VStack(spacing: 10) {
                ForEach(filtered) { album in
                    Button {
                        selectedAlbum = album
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "rectangle.stack.fill")
                                .font(.title3)
                                .foregroundStyle(CamIDTheme.champagneGold)
                                .frame(width: 44, height: 44)
                                .background(CamIDTheme.surfaceGray, in: RoundedRectangle(cornerRadius: 12))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.title)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                Text("\(album.count) ảnh")
                                    .font(.caption2)
                                    .foregroundStyle(CamIDTheme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(CamIDTheme.textMuted)
                        }
                        .padding(12)
                        .camIDCard(cornerRadius: 14)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Saved Projects

    private var projectsSection: some View {
        let filtered = searchText.isEmpty
            ? savedProjects
            : savedProjects.filter { $0.title.localizedCaseInsensitiveContains(searchText) || $0.presetName.localizedCaseInsensitiveContains(searchText) }

        return ScrollView(showsIndicators: false) {
            if filtered.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(.largeTitle)
                        .foregroundStyle(CamIDTheme.textMuted)
                    Text("Chưa có dự án chỉnh sửa nào được lưu")
                        .font(.subheadline)
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
                .padding(.top, 60)
            } else {
                VStack(spacing: 10) {
                    ForEach(filtered) { project in
                        HStack(spacing: 12) {
                            if let data = project.thumbnailJPEG, let img = UIImage(data: data) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            } else {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(CamIDTheme.surfaceGray)
                                    .frame(width: 56, height: 56)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text(project.title)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                Text("Bộ màu: \(project.presetName)")
                                    .font(.caption2)
                                    .foregroundStyle(CamIDTheme.champagneGold)
                                Text(project.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(CamIDTheme.textSecondary)
                            }

                            Spacer()

                            Button("Mở") {
                                onOpenSavedProject(project)
                            }
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.deepBlack)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(CamIDTheme.champagneGold, in: Capsule())

                            Button {
                                preferences.deleteProjectOriginalImage(fileName: project.originalImageFileName)
                                modelContext.delete(project)
                                try? modelContext.save()
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(CamIDTheme.dangerRed)
                                    .padding(6)
                            }
                        }
                        .padding(12)
                        .camIDCard(cornerRadius: 14)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Edit History

    private var historySection: some View {
        let filtered = searchText.isEmpty
            ? editHistory
            : editHistory.filter { $0.presetUsed.localizedCaseInsensitiveContains(searchText) || $0.summaryVN.localizedCaseInsensitiveContains(searchText) }

        return ScrollView(showsIndicators: false) {
            if filtered.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.largeTitle)
                        .foregroundStyle(CamIDTheme.textMuted)
                    Text("Chưa có lịch sử xuất ảnh")
                        .font(.subheadline)
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
                .padding(.top, 60)
            } else {
                VStack(spacing: 10) {
                    ForEach(filtered) { item in
                        HStack(spacing: 12) {
                            if let d = item.thumbnailJPEG, let img = UIImage(data: d) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 50, height: 50)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.presetUsed)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                Text(item.summaryVN)
                                    .font(.caption2)
                                    .foregroundStyle(CamIDTheme.textSecondary)
                                Text(item.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(CamIDTheme.textMuted)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .camIDCard(cornerRadius: 14)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

// MARK: - Thumbnail Cell

struct AssetThumbnailCell: View {
    let asset: PHAsset
    let photoLibrary: PhotoLibraryService
    @State private var image: UIImage? = nil

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 118, maxHeight: 118)
                    .clipped()
            } else {
                Rectangle()
                    .fill(CamIDTheme.surfaceElevated)
                    .frame(height: 118)
            }

            if asset.isFavorite {
                Image(systemName: "heart.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(CamIDTheme.champagneGold)
                    .padding(5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onAppear {
            photoLibrary.loadThumbnail(for: asset, targetSize: CGSize(width: 260, height: 260)) { img in
                self.image = img
            }
        }
    }
}

struct IdentifiablePHAsset: Identifiable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
}

// MARK: - Album Detail Sheet

struct AlbumDetailSheet: View {
    let album: PhotoAlbumSummary
    let photoLibrary: PhotoLibraryService
    let onSelectAsset: (PHAsset) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var assets: [PHAsset] = []

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                        ForEach(assets, id: \.localIdentifier) { asset in
                            AssetThumbnailCell(asset: asset, photoLibrary: photoLibrary)
                                .onTapGesture { onSelectAsset(asset) }
                        }
                    }
                    .padding(6)
                }
            }
            .navigationTitle(album.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            assets = photoLibrary.fetchAssets(in: album.collection)
        }
    }
}

// MARK: - Photo Detail Sheet (View, Analyze, Edit, Favorite, Delete)

struct PhotoAssetDetailSheet: View {
    let asset: PHAsset
    @ObservedObject var photoLibrary: PhotoLibraryService
    let onEdit: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var imageData: Data? = nil
    @State private var previewImage: UIImage? = nil
    @State private var showAnalysis = false
    @State private var showDeleteConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.deepBlack.ignoresSafeArea()

                VStack(spacing: 14) {
                    if let previewImage {
                        ZoomableImageView(image: previewImage)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Spacer()
                        ProgressView().tint(CamIDTheme.champagneGold)
                        Spacer()
                    }

                    HStack(spacing: 12) {
                        Button {
                            showAnalysis = true
                        } label: {
                            Label("Phân tích", systemImage: "info.circle")
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity)
                                .background(CamIDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(imageData == nil)

                        ChampagnePrimaryButton(title: "Chỉnh ảnh ngay", icon: "slider.horizontal.3", isDisabled: imageData == nil) {
                            if let data = imageData {
                                onEdit(data)
                            }
                        }

                        Button {
                            showDeleteConfirm = true
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(CamIDTheme.dangerRed)
                                .padding(12)
                                .background(CamIDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
            .navigationTitle("Chi tiết ảnh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await photoLibrary.toggleFavorite(for: asset) }
                    } label: {
                        Image(systemName: asset.isFavorite ? "heart.fill" : "heart")
                            .foregroundStyle(CamIDTheme.champagneGold)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
            .sheet(isPresented: $showAnalysis) {
                if let data = imageData {
                    ImageAnalysisView(imageData: data, previewImage: previewImage)
                }
            }
            .alert("Xóa ảnh khỏi Thư viện iPhone?", isPresented: $showDeleteConfirm) {
                Button("Hủy", role: .cancel) {}
                Button("Xóa ảnh", role: .destructive) {
                    Task {
                        if await photoLibrary.deleteAsset(asset) {
                            dismiss()
                        }
                    }
                }
            } message: {
                Text("Thao tác này sẽ chuyển ảnh vào mục Đã xóa gần đây trên iPhone của bạn.")
            }
        }
        .preferredColorScheme(.dark)
        .task {
            if let data = await photoLibrary.loadFullImageData(for: asset) {
                imageData = data
                previewImage = ImageUtilities.downsample(data: data, maxPixelSize: 1600)
            }
        }
    }
}
