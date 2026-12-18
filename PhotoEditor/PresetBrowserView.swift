import SwiftUI
import SwiftData

struct PresetBrowserView: View {
    let customPresets: [ColorPreset]
    let favoriteIDs: Set<String>
    let onToggleFavorite: (String) -> Void
    let onApplyPreset: (ColorPreset) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText: String = ""
    @State private var selectedFilter: BrowserFilter = .all
    @State private var detailPreset: ColorPreset? = nil

    enum BrowserFilter: Hashable {
        case all
        case favorites
        case custom
        case category(PresetCategory)
    }

    private var allPresets: [ColorPreset] {
        PresetLibrary.builtInPresets + customPresets
    }

    private var filteredPresets: [ColorPreset] {
        let base: [ColorPreset]
        switch selectedFilter {
        case .all: base = allPresets
        case .favorites: base = allPresets.filter { favoriteIDs.contains($0.id) }
        case .custom: base = customPresets
        case .category(let cat): base = allPresets.filter { $0.category == cat }
        }
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return base
        }
        let q = searchText.lowercased()
        return base.filter {
            $0.name.lowercased().contains(q) ||
            $0.category.rawValue.lowercased().contains(q) ||
            $0.descriptionVN.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                VStack(spacing: 12) {
                    // Search field
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(CamIDTheme.textSecondary)
                        TextField("Tìm trong \(allPresets.count) bộ màu độc quyền...", text: $searchText)
                            .foregroundStyle(CamIDTheme.pureWhite)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .camIDCard(cornerRadius: 14)
                    .padding(.horizontal, 16)

                    // Category filter pills
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            filterPill(title: "Tất cả (\(allPresets.count))", isSelected: selectedFilter == .all) {
                                selectedFilter = .all
                            }
                            filterPill(title: "Yêu thích (\(favoriteIDs.count))", isSelected: selectedFilter == .favorites) {
                                selectedFilter = .favorites
                            }
                            filterPill(title: "Cá nhân (\(customPresets.count))", isSelected: selectedFilter == .custom) {
                                selectedFilter = .custom
                            }
                            ForEach(PresetCategory.allCases) { cat in
                                filterPill(title: cat.rawValue, isSelected: selectedFilter == .category(cat)) {
                                    selectedFilter = .category(cat)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    // Presets Grid
                    ScrollView(showsIndicators: false) {
                        if filteredPresets.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "paintpalette")
                                    .font(.largeTitle)
                                    .foregroundStyle(CamIDTheme.textMuted)
                                Text("Chưa có bộ màu phù hợp")
                                    .font(.subheadline)
                                    .foregroundStyle(CamIDTheme.textSecondary)
                            }
                            .padding(.top, 60)
                        } else {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                                ForEach(filteredPresets) { preset in
                                    presetGridCard(preset)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 24)
                        }
                    }
                }
            }
            .navigationTitle("Thư viện bộ màu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
            .sheet(item: $detailPreset) { preset in
                PresetDetailSheet(
                    preset: preset,
                    isFavorite: favoriteIDs.contains(preset.id),
                    onToggleFavorite: { onToggleFavorite(preset.id) },
                    onApply: {
                        onApplyPreset(preset)
                        detailPreset = nil
                        dismiss()
                    }
                )
            }
        }
        .preferredColorScheme(.dark)
    }

    private func filterPill(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isSelected ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isSelected ? CamIDTheme.champagneGold : CamIDTheme.surfaceElevated, in: Capsule())
        }
    }

    private func presetGridCard(_ preset: ColorPreset) -> some View {
        let isFav = favoriteIDs.contains(preset.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle()
                    .fill(preset.accentColor)
                    .frame(width: 12, height: 12)
                Text(preset.category.rawValue)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(CamIDTheme.textSecondary)
                Spacer()
                Button {
                    onToggleFavorite(preset.id)
                } label: {
                    Image(systemName: isFav ? "heart.fill" : "heart")
                        .font(.system(size: 13))
                        .foregroundStyle(isFav ? CamIDTheme.champagneGold : CamIDTheme.textMuted)
                }
            }

            Text(preset.name)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(CamIDTheme.pureWhite)
                .lineLimit(1)

            Text(preset.descriptionVN)
                .font(.caption2)
                .foregroundStyle(CamIDTheme.textSecondary)
                .lineLimit(2)
                .frame(height: 30, alignment: .topLeading)

            HStack(spacing: 8) {
                Button("Chi tiết") {
                    detailPreset = preset
                }
                .font(.caption2.bold())
                .foregroundStyle(CamIDTheme.pureWhite)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(CamIDTheme.surfaceGray, in: Capsule())

                Button("Áp dụng") {
                    onApplyPreset(preset)
                    dismiss()
                }
                .font(.caption2.bold())
                .foregroundStyle(CamIDTheme.deepBlack)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(CamIDTheme.champagneGold, in: Capsule())
            }
        }
        .padding(12)
        .camIDCard(cornerRadius: 16)
    }
}

// MARK: - Preset Detail Sheet (Screen #9: Chi tiết bộ màu)

struct PresetDetailSheet: View {
    let preset: ColorPreset
    let isFavorite: Bool
    let onToggleFavorite: () -> Void
    let onApply: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        // Header card
                        HStack(spacing: 14) {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [preset.accentColor, preset.accentColor.opacity(0.35)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 64, height: 64)
                                .overlay(
                                    Image(systemName: preset.category.icon)
                                        .font(.title2)
                                        .foregroundStyle(CamIDTheme.deepBlack)
                                )

                            VStack(alignment: .leading, spacing: 4) {
                                Text(preset.name)
                                    .font(.title2.bold())
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                Text("Danh mục: \(preset.category.rawValue)")
                                    .font(.caption.bold())
                                    .foregroundStyle(CamIDTheme.champagneGold)
                            }
                            Spacer()

                            Button(action: onToggleFavorite) {
                                Image(systemName: isFavorite ? "heart.fill" : "heart")
                                    .font(.title3)
                                    .foregroundStyle(isFavorite ? CamIDTheme.champagneGold : CamIDTheme.textSecondary)
                                    .padding(10)
                                    .background(CamIDTheme.surfaceGray, in: Circle())
                            }
                        }
                        .padding(16)
                        .camIDCard()

                        Text(preset.descriptionVN)
                            .font(.subheadline)
                            .foregroundStyle(CamIDTheme.pureWhite.opacity(0.9))

                        // Formula Recipe Breakdown
                        VStack(alignment: .leading, spacing: 10) {
                            Text("CÔNG THỨC MÀU ĐỘC QUYỀN")
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.champagneGold)

                            formulaRow("Phơi sáng", preset.formula.exposure, unit: " EV")
                            formulaRow("Tương phản", preset.formula.contrast * 100)
                            formulaRow("Vùng sáng / Vùng tối", (preset.formula.highlights + preset.formula.shadows) * 50)
                            formulaRow("Nhiệt độ màu", preset.formula.temperature * 100)
                            formulaRow("Độ bão hòa", preset.formula.saturation * 100)
                            formulaRow("Độ sống động", preset.formula.vibrance * 100)
                            formulaRow("Độ rõ nét", preset.formula.clarity * 100)
                            formulaRow("Hạt phim", preset.formula.grain * 100)
                            formulaRow("Tối góc", preset.formula.vignette * 100)

                            if !preset.formula.splitToning.isIdentity {
                                HStack {
                                    Text("Chia tông màu")
                                        .font(.caption)
                                        .foregroundStyle(CamIDTheme.textSecondary)
                                    Spacer()
                                    Text("Sáng \(Int(preset.formula.splitToning.highlightHue))° · Tối \(Int(preset.formula.splitToning.shadowHue))°")
                                        .font(.caption.bold())
                                        .foregroundStyle(CamIDTheme.champagneGold)
                                }
                            }
                            if !preset.formula.hsl.isIdentity {
                                HStack {
                                    Text("Tinh chỉnh HSL")
                                        .font(.caption)
                                        .foregroundStyle(CamIDTheme.textSecondary)
                                    Spacer()
                                    Text("\(preset.formula.hsl.adjustments.count) kênh màu riêng biệt")
                                        .font(.caption.bold())
                                        .foregroundStyle(CamIDTheme.champagneGold)
                                }
                            }
                        }
                        .padding(16)
                        .camIDCard()

                        ChampagnePrimaryButton(title: "Áp dụng bộ màu này ngay", icon: "wand.and.stars") {
                            onApply()
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Chi tiết bộ màu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func formulaRow(_ label: String, _ value: Double, unit: String = "") -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(CamIDTheme.textSecondary)
            Spacer()
            Text(unit.isEmpty ? String(format: "%+.0f", value) : String(format: "%+.2f%@", value, unit))
                .font(.caption.monospaced().bold())
                .foregroundStyle(abs(value) > 0.01 ? CamIDTheme.pureWhite : CamIDTheme.textMuted)
        }
    }
}
