import SwiftUI

struct CapturedAutoShot: Identifiable {
    let id = UUID()
    let index: Int
    let imageData: Data
    let thumbnail: UIImage
}

/// Review sheet shown immediately after Auto-Shoot completes:
/// Keep ONLY the user's selected photos into iPhone Photos; all unselected shots are permanently discarded!
struct AutoShootReviewSheet: View {
    let shots: [CapturedAutoShot]
    let onConfirmKeep: ([CapturedAutoShot]) -> Void
    let onDiscardAll: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedIDs: Set<UUID> = []
    @State private var inspectingShot: CapturedAutoShot? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    private var keepCount: Int { selectedIDs.count }
    private var deleteCount: Int { max(0, shots.count - selectedIDs.count) }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                VStack(spacing: 12) {
                    // Summary Banner
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Đã chụp xong \(shots.count) ảnh liên tục")
                                .font(.headline)
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("Chạm ảnh để chọn giữ lại · Ảnh không chọn sẽ bị xóa hoàn toàn")
                                .font(.caption)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    // Select All / Clear Row
                    HStack(spacing: 10) {
                        Button("Chọn tất cả (\(shots.count))") {
                            selectedIDs = Set(shots.map { $0.id })
                        }
                        .font(.caption.bold())
                        .foregroundStyle(CamIDTheme.champagneGold)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(CamIDTheme.surfaceElevated, in: Capsule())

                        Button("Bỏ chọn hết") {
                            selectedIDs.removeAll()
                        }
                        .font(.caption.bold())
                        .foregroundStyle(CamIDTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(CamIDTheme.surfaceElevated, in: Capsule())

                        Spacer()

                        Text("Giữ: \(keepCount) · Xóa: \(deleteCount)")
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.pureWhite)
                    }
                    .padding(.horizontal, 16)

                    // Grid of Captured Shots
                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(shots) { shot in
                                let isSelected = selectedIDs.contains(shot.id)
                                ZStack(alignment: .topTrailing) {
                                    Image(uiImage: shot.thumbnail)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 138, maxHeight: 138)
                                        .clipped()
                                        .opacity(isSelected ? 1.0 : 0.48)
                                        .onTapGesture {
                                            toggleSelection(shot.id)
                                        }
                                        .onLongPressGesture {
                                            inspectingShot = shot
                                        }

                                    // Checkmark badge
                                    Button {
                                        toggleSelection(shot.id)
                                    } label: {
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 22))
                                            .foregroundStyle(isSelected ? CamIDTheme.champagneGold : Color.white.opacity(0.85))
                                            .shadow(color: .black.opacity(0.6), radius: 4)
                                            .padding(7)
                                    }

                                    // Bottom Left Shot Number & Zoom Button
                                    VStack {
                                        Spacer()
                                        HStack {
                                            Text("#\(shot.index)")
                                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(Color.black.opacity(0.68), in: Capsule())
                                            Spacer()
                                            Button {
                                                inspectingShot = shot
                                            } label: {
                                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .padding(5)
                                                    .background(Color.black.opacity(0.65), in: Circle())
                                            }
                                        }
                                        .padding(6)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(isSelected ? CamIDTheme.champagneGold : Color.white.opacity(0.14), lineWidth: isSelected ? 2.2 : 0.8)
                                )
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                    }

                    // Bottom Action Bar
                    VStack(spacing: 8) {
                        ChampagnePrimaryButton(
                            title: keepCount > 0
                                ? "Lưu \(keepCount) ảnh đã chọn & Xóa \(deleteCount) ảnh còn lại"
                                : "Xóa tất cả \(shots.count) ảnh này",
                            icon: keepCount > 0 ? "checkmark.shield.fill" : "trash.fill"
                        ) {
                            let kept = shots.filter { selectedIDs.contains($0.id) }
                            onConfirmKeep(kept)
                            dismiss()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
            .navigationTitle("Chọn ảnh Auto Chụp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Xóa hết") {
                        onDiscardAll()
                        dismiss()
                    }
                    .foregroundStyle(CamIDTheme.dangerRed)
                }
            }
            .sheet(item: $inspectingShot) { shot in
                NavigationStack {
                    ZStack {
                        CamIDTheme.deepBlack.ignoresSafeArea()
                        if let fullUI = UIImage(data: shot.imageData) {
                            ZoomableImageView(image: fullUI)
                        }
                    }
                    .navigationTitle("Xem ảnh #\(shot.index)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(selectedIDs.contains(shot.id) ? "Bỏ chọn" : "Chọn giữ ảnh này") {
                                toggleSelection(shot.id)
                            }
                            .foregroundStyle(CamIDTheme.champagneGold)
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Đóng") { inspectingShot = nil }
                                .foregroundStyle(CamIDTheme.pureWhite)
                        }
                    }
                }
                .preferredColorScheme(.dark)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            // Default: pre-select first shot so user can easily add/toggle
            if let first = shots.first {
                selectedIDs = [first.id]
            }
        }
    }

    private func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }
}
