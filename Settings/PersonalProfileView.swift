import SwiftUI
import SwiftData
import AVFoundation
import Photos
import PhotosUI

struct PersonalProfileView: View {
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var photoLibrary: PhotoLibraryService
    let onApplyPresetInEditor: (ColorPreset) -> Void
    let onOpenSavedProject: (SavedEditProject) -> Void

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \CustomColorPreset.createdAt, order: .reverse) private var savedCustomPresets: [CustomColorPreset]
    @Query private var favoriteEntries: [FavoritePresetEntry]
    @Query(sort: \SavedEditProject.updatedAt, order: .reverse) private var savedProjects: [SavedEditProject]
    @Query private var lessonProgress: [LessonProgressEntry]
    @Query(sort: \EditHistoryRecord.date, order: .reverse) private var editHistory: [EditHistoryRecord]

    @StateObject private var vaultService = PrivateVaultService()
    @State private var showFavoritesSheet = false
    @State private var showCustomPresetsSheet = false
    @State private var showVaultSheet = false
    @State private var showSettingsSheet = false
    @State private var showAboutSheet = false

    private var customPresets: [ColorPreset] {
        savedCustomPresets.compactMap { $0.toColorPreset() }
    }

    private var favoritePresets: [ColorPreset] {
        let favSet = Set(favoriteEntries.map { $0.presetID })
        return (PresetLibrary.builtInPresets + customPresets).filter { favSet.contains($0.id) }
    }

    private var completedLessonsCount: Int {
        lessonProgress.filter { $0.isCompleted }.count
    }

    private var topUsedPresetName: String {
        let counts = Dictionary(grouping: editHistory, by: { $0.presetUsed }).mapValues { $0.count }
        return counts.max(by: { $0.value < $1.value })?.key ?? "Chưa có dữ liệu"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        // Brand / Personal Header
                        HStack(spacing: 16) {
                            BrandAvatarView(size: 68)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("CamID Studio")
                                    .font(.title2.bold())
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                Text("Nhiếp ảnh trong tầm tay · Ngoại tuyến 100%")
                                    .font(.caption)
                                    .foregroundStyle(CamIDTheme.champagneGold)
                                Text("Tác giả: Phan Huy Hùng · Bảo toàn ảnh gốc")
                                    .font(.caption2)
                                    .foregroundStyle(CamIDTheme.textSecondary)
                            }
                            Spacer()
                        }
                        .padding(16)
                        .camIDCard(cornerRadius: 20)

                        // Quick Stats Grid
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            statTile(value: "\(favoritePresets.count)", title: "Bộ màu yêu thích", icon: "heart.fill") {
                                showFavoritesSheet = true
                            }
                            statTile(value: "\(customPresets.count)", title: "Bộ màu cá nhân", icon: "sparkles.rectangle.stack") {
                                showCustomPresetsSheet = true
                            }
                            statTile(value: "\(savedProjects.count)", title: "Dự án đã lưu", icon: "folder.fill") {
                                if let first = savedProjects.first {
                                    onOpenSavedProject(first)
                                }
                            }
                            statTile(value: "\(completedLessonsCount)/\(LearningContentData.allLessons.count)", title: "Bài học hoàn thành", icon: "book.fill") {}
                        }

                        // #26A 4 Luxury Camera Skins Selector
                        VStack(alignment: .leading, spacing: 10) {
                            Label("GIAO DIỆN SẮC NHẤN MÁY ẢNH (CAMID SKINS)", systemImage: "paintpalette.fill")
                                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                            HStack(spacing: 8) {
                                ForEach(CamIDSkin.allCases) { skin in
                                    let active = preferences.selectedSkin == skin
                                    Button {
                                        preferences.selectedSkin = skin
                                        preferences.triggerHaptic(.medium)
                                    } label: {
                                        VStack(spacing: 5) {
                                            Circle()
                                                .fill(skin.accentColor)
                                                .frame(width: 24, height: 24)
                                                .overlay(Circle().strokeBorder(.white, lineWidth: active ? 2.2 : 0))
                                            Text(skin.rawValue)
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundStyle(active ? CamIDTheme.champagneGold : CamIDTheme.textSecondary)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.8)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(active ? skin.accentColor : Color.clear, lineWidth: 1.2))
                                    }
                                }
                            }
                        }
                        .padding(14)
                        .camIDCard(cornerRadius: 16)

                        // Personal Photography Insights Card
                        VStack(alignment: .leading, spacing: 10) {
                            Label("THỐNG KÊ GU NHIẾP ẢNH CÁ NHÂN", systemImage: "chart.bar.fill")
                                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Bộ màu dùng nhiều nhất").font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                                    Text(topUsedPresetName).font(.subheadline.bold()).foregroundStyle(CamIDTheme.pureWhite)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("Tổng ảnh đã xuất").font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                                    Text("\(editHistory.count) ảnh").font(.subheadline.bold()).foregroundStyle(CamIDTheme.champagneGold)
                                }
                            }
                        }
                        .padding(14)
                        .camIDCard(cornerRadius: 16)

                        // Menu Rows
                        VStack(spacing: 0) {
                            menuRow(icon: "lock.shield.fill", title: "Kho Ảnh Riêng Tư (Face ID)", subtitle: "Bảo vệ ảnh nhạy cảm an toàn bằng Face ID / mật mã") {
                                showVaultSheet = true
                            }
                            Divider().overlay(Color.white.opacity(0.08))
                            menuRow(icon: "heart.fill", title: "Bộ màu yêu thích", subtitle: "\(favoritePresets.count) bộ màu đã đánh dấu") {
                                showFavoritesSheet = true
                            }
                            Divider().overlay(Color.white.opacity(0.08))
                            menuRow(icon: "paintpalette.fill", title: "Bộ màu cá nhân", subtitle: "Quản lý công thức màu bạn tự tạo") {
                                showCustomPresetsSheet = true
                            }
                            Divider().overlay(Color.white.opacity(0.08))
                            menuRow(icon: "gearshape.fill", title: "Cài đặt ứng dụng", subtitle: "Chất lượng xuất ảnh, định dạng, lưới máy ảnh & quyền") {
                                showSettingsSheet = true
                            }
                            Divider().overlay(Color.white.opacity(0.08))
                            menuRow(icon: "info.circle.fill", title: "Giới thiệu CamID", subtitle: "Tác giả: Phan Huy Hùng · Phiên bản 1.0 (zinv1)") {
                                showAboutSheet = true
                            }
                        }
                        .camIDCard(cornerRadius: 18)

                        Spacer(minLength: 20)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showFavoritesSheet) {
                FavoritePresetsSheet(
                    presets: favoritePresets,
                    onApply: { preset in
                        showFavoritesSheet = false
                        onApplyPresetInEditor(preset)
                    },
                    onRemoveFavorite: { id in
                        if let entry = favoriteEntries.first(where: { $0.presetID == id }) {
                            modelContext.delete(entry)
                            try? modelContext.save()
                        }
                    }
                )
            }
            .sheet(isPresented: $showCustomPresetsSheet) {
                CustomPresetsSheet(
                    customEntries: savedCustomPresets,
                    onApply: { preset in
                        showCustomPresetsSheet = false
                        onApplyPresetInEditor(preset)
                    },
                    onDelete: { entry in
                        modelContext.delete(entry)
                        try? modelContext.save()
                    }
                )
            }
            .sheet(isPresented: $showVaultSheet) {
                PrivateVaultSheet(vault: vaultService, photoLibrary: photoLibrary)
            }
            .sheet(isPresented: $showSettingsSheet) {
                CamIDSettingsSheet(preferences: preferences, photoLibrary: photoLibrary)
            }
            .sheet(isPresented: $showAboutSheet) {
                AboutCamIDSheet()
            }
        }
    }

    private func statTile(value: String, title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(CamIDTheme.champagneGold)
                Text(value)
                    .font(.title2.bold())
                    .foregroundStyle(CamIDTheme.pureWhite)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(CamIDTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .camIDCard(cornerRadius: 16)
        }
    }

    private func menuRow(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundStyle(CamIDTheme.champagneGold)
                    .frame(width: 34, height: 34)
                    .background(CamIDTheme.surfaceGray, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.bold())
                        .foregroundStyle(CamIDTheme.pureWhite)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(CamIDTheme.textMuted)
            }
            .padding(14)
        }
    }
}

// MARK: - Screen #17: Bộ màu yêu thích

struct FavoritePresetsSheet: View {
    let presets: [ColorPreset]
    let onApply: (ColorPreset) -> Void
    let onRemoveFavorite: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                if presets.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "heart")
                            .font(.largeTitle)
                            .foregroundStyle(CamIDTheme.textMuted)
                        Text("Bạn chưa đánh dấu bộ màu yêu thích nào")
                            .font(.subheadline)
                            .foregroundStyle(CamIDTheme.textSecondary)
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(presets) { preset in
                                HStack(spacing: 12) {
                                    Circle().fill(preset.accentColor).frame(width: 14, height: 14)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(preset.name).font(.subheadline.bold()).foregroundStyle(CamIDTheme.pureWhite)
                                        Text(preset.category.rawValue).font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                                    }
                                    Spacer()
                                    Button("Áp dụng") { onApply(preset) }
                                        .font(.caption.bold())
                                        .foregroundStyle(CamIDTheme.deepBlack)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(CamIDTheme.champagneGold, in: Capsule())
                                    Button {
                                        onRemoveFavorite(preset.id)
                                    } label: {
                                        Image(systemName: "heart.slash")
                                            .foregroundStyle(CamIDTheme.dangerRed)
                                    }
                                }
                                .padding(12)
                                .camIDCard(cornerRadius: 14)
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Bộ màu yêu thích")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Screen #18: Bộ màu cá nhân

struct CustomPresetsSheet: View {
    let customEntries: [CustomColorPreset]
    let onApply: (ColorPreset) -> Void
    let onDelete: (CustomColorPreset) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                if customEntries.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.largeTitle)
                            .foregroundStyle(CamIDTheme.textMuted)
                        Text("Chưa có bộ màu cá nhân")
                            .font(.subheadline)
                            .foregroundStyle(CamIDTheme.textSecondary)
                        Text("Sau khi chỉnh ảnh ưng ý, bấm Lưu ảnh → Lưu thành bộ màu cá nhân.")
                            .font(.caption)
                            .foregroundStyle(CamIDTheme.textMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(customEntries) { entry in
                                if let preset = entry.toColorPreset() {
                                    HStack(spacing: 12) {
                                        Circle().fill(preset.accentColor).frame(width: 14, height: 14)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(preset.name).font(.subheadline.bold()).foregroundStyle(CamIDTheme.pureWhite)
                                            Text(preset.descriptionVN).font(.caption2).foregroundStyle(CamIDTheme.textSecondary).lineLimit(1)
                                        }
                                        Spacer()
                                        Button("Áp dụng") { onApply(preset) }
                                            .font(.caption.bold())
                                            .foregroundStyle(CamIDTheme.deepBlack)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(CamIDTheme.champagneGold, in: Capsule())
                                        Button {
                                            onDelete(entry)
                                        } label: {
                                            Image(systemName: "trash").foregroundStyle(CamIDTheme.dangerRed)
                                        }
                                    }
                                    .padding(12)
                                    .camIDCard(cornerRadius: 14)
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Bộ màu cá nhân")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Screen #19: Cài đặt

struct CamIDSettingsSheet: View {
    @ObservedObject var preferences: PreferencesStore
    @ObservedObject var photoLibrary: PhotoLibraryService
    @Environment(\.dismiss) private var dismiss

    private var cameraAuthText: String {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return "Đã cấp quyền"
        case .denied, .restricted: return "Chưa cấp quyền"
        default: return "Chưa hỏi"
        }
    }

    private var photosAuthText: String {
        switch photoLibrary.authorizationStatus {
        case .authorized: return "Toàn quyền"
        case .limited: return "Giới hạn"
        case .denied, .restricted: return "Từ chối"
        default: return "Chưa hỏi"
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                Form {
                    Section("Xuất ảnh chất lượng cao") {
                        Picker("Định dạng mặc định", selection: $preferences.exportFormat) {
                            ForEach(ExportImageFormat.allCases) { fmt in
                                Text(fmt.displayName).tag(fmt)
                            }
                        }
                        VStack(alignment: .leading) {
                            HStack {
                                Text("Chất lượng nén")
                                Spacer()
                                Text("\(Int((preferences.exportQuality * 100).rounded()))%")
                                    .foregroundStyle(CamIDTheme.champagneGold)
                            }
                            Slider(value: $preferences.exportQuality, in: 0.70...1.0, step: 0.02)
                                .tint(CamIDTheme.champagneGold)
                        }
                        Toggle("Luôn giữ nguyên ảnh gốc khi lưu", isOn: $preferences.preserveOriginalAlways)
                            .tint(CamIDTheme.champagneGold)
                        Toggle("Xóa GPS & EXIF riêng tư khi xuất ảnh", isOn: $preferences.stripPrivacyMetadataOnExport)
                            .tint(CamIDTheme.champagneGold)
                    }
                    .listRowBackground(CamIDTheme.surfaceElevated)

                    Section("Máy ảnh & Trải nghiệm") {
                        Toggle("Mặc định bật Quy tắc 1/3", isOn: $preferences.defaultShowRuleOfThirds)
                            .tint(CamIDTheme.champagneGold)
                        Toggle("Mặc định bật Đường chân trời", isOn: $preferences.defaultShowHorizon)
                            .tint(CamIDTheme.champagneGold)
                        Toggle("Phản hồi rung tinh tế (Haptic)", isOn: $preferences.hapticFeedbackEnabled)
                            .tint(CamIDTheme.champagneGold)
                    }
                    .listRowBackground(CamIDTheme.surfaceElevated)

                    Section("Quyền truy cập hệ thống") {
                        HStack {
                            Text("Quyền Máy ảnh")
                            Spacer()
                            Text(cameraAuthText).foregroundStyle(CamIDTheme.textSecondary)
                        }
                        HStack {
                            Text("Quyền Thư viện Ảnh")
                            Spacer()
                            Text(photosAuthText).foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Button("Mở Cài đặt quyền trên iPhone") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .foregroundStyle(CamIDTheme.champagneGold)
                    }
                    .listRowBackground(CamIDTheme.surfaceElevated)

                    Section("Giới thiệu lại") {
                        Button("Xem lại màn hình giới thiệu CamID") {
                            preferences.hasCompletedOnboarding = false
                            dismiss()
                        }
                        .foregroundStyle(CamIDTheme.champagneGold)
                    }
                    .listRowBackground(CamIDTheme.surfaceElevated)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Screen #20: Giới thiệu ứng dụng

struct AboutCamIDSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 18) {
                        BrandAvatarView(size: 92)
                            .padding(.top, 16)

                        VStack(spacing: 5) {
                            Text("CamID")
                                .font(.title.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("Nhiếp ảnh trong tầm tay")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(CamIDTheme.champagneGold)
                            Text("Phiên bản 1.0 (zinv1) · SwiftUI · Core Image · Metal")
                                .font(.caption2)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }

                        // Author Credit Card
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.badge.checkmark")
                                .font(.title2)
                                .foregroundStyle(CamIDTheme.champagneGold)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("TÁC GIẢ & PHÁT TRIỂN")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(CamIDTheme.champagneGold)
                                Text("Phan Huy Hùng")
                                    .font(.headline.bold())
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                Text("Thiết kế & phát triển độc quyền ứng dụng CamID (zinv1)")
                                    .font(.caption2)
                                    .foregroundStyle(CamIDTheme.textSecondary)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .camIDCard(cornerRadius: 16)

                        VStack(alignment: .leading, spacing: 10) {
                            Text("CamID là ứng dụng nhiếp ảnh & chỉnh màu cao cấp hoạt động hoàn toàn ngoại tuyến ngay trên iPhone:")
                                .font(.subheadline)
                                .foregroundStyle(CamIDTheme.pureWhite)
                            bullet("63 bộ màu độc quyền có công thức riêng biệt theo 10 phong cách, áp dụng trực tiếp trên cả Máy ảnh & Trình chỉnh sửa.")
                            bullet("Máy ảnh chuyên nghiệp AVFoundation sắc nét tối đa cảm biến, Zoom thước ống kính quang học, Chụp HDR 3 ảnh gộp, Time-Lapse điện ảnh & Đèn Selfie vòng sáng.")
                            bullet("Chế độ Auto Chụp siêu tốc kèm AI tự chấm điểm chọn ảnh đẹp nhất (★), xóa nhanh ảnh dư & dựng Video Boomerang 1 chạm.")
                            bullet("AI tự nhận diện cảnh & tối ưu ảnh đẹp trước khi chụp, định vị GPS Giờ Vàng / Giờ Xanh tự động nhận biết khu vực đang đứng.")
                            bullet("Phòng chỉnh màu nâng cao: Đường cong RGB từng kênh, HSL 8 dải, Chia tông, Khung EXIF Leica/Polaroid, 3D LUT (.cube), Mã QR công thức & Nén ảnh hàng loạt.")
                            bullet("Phân tích EXIF thực tế, biểu đồ Histogram, Kho riêng tư Face ID & 14 bài học nhiếp ảnh tiếng Việt.")
                        }
                        .padding(16)
                        .camIDCard()
                    }
                    .padding(18)
                }
            }
            .navigationTitle("Giới thiệu ứng dụng")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(CamIDTheme.champagneGold).frame(width: 6, height: 6).padding(.top, 6)
            Text(text).font(.caption).foregroundStyle(CamIDTheme.textSecondary)
        }
    }
}

// MARK: - Private Vault Sheet (Face ID / Touch ID Protected)

struct PrivateVaultSheet: View {
    @ObservedObject var vault: PrivateVaultService
    @ObservedObject var photoLibrary: PhotoLibraryService
    @Environment(\.dismiss) private var dismiss

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var selectedItem: VaultPhotoItem? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                if !vault.isUnlocked {
                    VStack(spacing: 18) {
                        Image(systemName: "faceid")
                            .font(.system(size: 56))
                            .foregroundStyle(CamIDTheme.champagneGold)
                        Text("Kho Ảnh Riêng Tư CamID")
                            .font(.title3.bold()).foregroundStyle(CamIDTheme.pureWhite)
                        Text("Ảnh trong kho được lưu riêng trong vùng bảo mật ứng dụng và chỉ mở khóa bằng Face ID / Touch ID.")
                            .font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                            .multilineTextAlignment(.center).padding(.horizontal, 28)
                        if let err = vault.authErrorMessage {
                            Text(err).font(.caption).foregroundStyle(CamIDTheme.dangerRed)
                        }
                        ChampagnePrimaryButton(title: "Mở khóa bằng Face ID", icon: "lock.open.fill") {
                            vault.authenticateAndUnlock()
                        }
                        .frame(maxWidth: 240)
                    }
                } else {
                    VStack(spacing: 12) {
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: 10, matching: .images) {
                            HStack(spacing: 8) {
                                Image(systemName: "plus.circle.fill")
                                Text("Thêm ảnh vào Kho Riêng Tư")
                                    .font(.caption.bold())
                            }
                            .foregroundStyle(CamIDTheme.deepBlack)
                            .frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .padding(.horizontal, 16)

                        if vault.items.isEmpty {
                            Spacer()
                            Text("Kho riêng tư đang trống")
                                .font(.subheadline).foregroundStyle(CamIDTheme.textSecondary)
                            Spacer()
                        } else {
                            ScrollView {
                                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                                    ForEach(vault.items) { item in
                                        if let data = vault.loadData(for: item),
                                           let img = ImageUtilities.downsample(data: data, maxPixelSize: 320) {
                                            Image(uiImage: img)
                                                .resizable().scaledToFill()
                                                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 118, maxHeight: 118)
                                                .clipped()
                                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                                .onTapGesture { selectedItem = item }
                                        }
                                    }
                                }
                                .padding(.horizontal, 12)
                            }
                        }
                    }
                    .padding(.top, 10)
                }
            }
            .navigationTitle("Kho Riêng Tư")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if vault.isUnlocked {
                        Button("Khóa lại") { vault.lock() }
                            .foregroundStyle(CamIDTheme.textSecondary)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") {
                        vault.lock()
                        dismiss()
                    }
                    .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    for it in items {
                        if let data = try? await it.loadTransferable(type: Data.self) {
                            vault.importPhotoData(data)
                        }
                    }
                    pickerItems = []
                }
            }
            .sheet(item: $selectedItem) { item in
                NavigationStack {
                    ZStack {
                        CamIDTheme.deepBlack.ignoresSafeArea()
                        if let d = vault.loadData(for: item), let ui = UIImage(data: d) {
                            ZoomableImageView(image: ui)
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Xóa khỏi kho", role: .destructive) {
                                vault.deleteItem(item)
                                selectedItem = nil
                            }
                            .foregroundStyle(CamIDTheme.dangerRed)
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Đóng") { selectedItem = nil }
                                .foregroundStyle(CamIDTheme.champagneGold)
                        }
                    }
                }
                .preferredColorScheme(.dark)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if !vault.isUnlocked {
                vault.authenticateAndUnlock()
            }
        }
    }
}
