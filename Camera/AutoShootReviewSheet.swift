import SwiftUI

struct CapturedAutoShot: Identifiable {
    let id = UUID()
    let index: Int
    let imageData: Data
    let thumbnail: UIImage
    let qualityScore: Int
    let isBestRecommended: Bool
}

/// Review sheet shown immediately after Auto-Shoot completes:
/// - AI Smart Culling scores every shot & flags the sharpest, best-lit frames ("★ Đẹp nhất").
/// - 1-tap Boomerang video export directly from the burst sequence.
/// - Keep ONLY the user's selected photos into iPhone Photos; all unselected shots are permanently discarded!
struct AutoShootReviewSheet: View {
    let shots: [CapturedAutoShot]
    let onConfirmKeep: ([CapturedAutoShot]) -> Void
    let onDiscardAll: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedIDs: Set<UUID> = []
    @State private var inspectingShot: CapturedAutoShot? = nil
    @State private var isExportingBoomerang = false
    @State private var boomerangStatus: String? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    private var keepCount: Int { selectedIDs.count }
    private var deleteCount: Int { max(0, shots.count - selectedIDs.count) }
    private var bestShotsCount: Int { shots.filter { $0.isBestRecommended }.count }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                VStack(spacing: 10) {
                    // Summary Banner
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Đã chụp xong \(shots.count) ảnh liên tục")
                                .font(.headline)
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text("AI đã chấm điểm nét & gợi ý \(bestShotsCount) ảnh đẹp nhất · Ảnh không chọn sẽ bị xóa")
                                .font(.caption)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                    if let status = boomerangStatus {
                        Text(status)
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(CamIDTheme.surfaceElevated, in: Capsule())
                    }

                    // Quick Selection Row
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button {
                                selectBestShots()
                            } label: {
                                Label("Đẹp nhất (\(bestShotsCount))", systemImage: "star.fill")
                                    .font(.caption.bold())
                                    .foregroundStyle(CamIDTheme.deepBlack)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(CamIDTheme.champagneGold, in: Capsule())
                            }

                            Button("Chọn tất cả (\(shots.count))") {
                                selectedIDs = Set(shots.map { $0.id })
                            }
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(CamIDTheme.surfaceElevated, in: Capsule())

                            Button("Bỏ chọn hết") {
                                selectedIDs.removeAll()
                            }
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.textSecondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(CamIDTheme.surfaceElevated, in: Capsule())

                            Text("Giữ: \(keepCount) · Xóa: \(deleteCount)")
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                                .padding(.leading, 4)
                        }
                        .padding(.horizontal, 16)
                    }

                    // Grid of Captured Shots
                    ScrollView(showsIndicators: false) {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(shots) { shot in
                                let isSelected = selectedIDs.contains(shot.id)
                                ZStack {
                                    Image(uiImage: shot.thumbnail)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 138, maxHeight: 138)
                                        .clipped()
                                        .opacity(isSelected ? 1.0 : 0.45)
                                        .onTapGesture {
                                            toggleSelection(shot.id)
                                        }
                                        .onLongPressGesture {
                                            inspectingShot = shot
                                        }

                                    VStack {
                                        HStack(alignment: .top) {
                                            if shot.isBestRecommended {
                                                HStack(spacing: 2) {
                                                    Image(systemName: "star.fill")
                                                        .font(.system(size: 8))
                                                    Text("Đẹp nhất")
                                                        .font(.system(size: 8.5, weight: .bold))
                                                }
                                                .foregroundStyle(CamIDTheme.deepBlack)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(CamIDTheme.champagneGold, in: Capsule())
                                                .padding(6)
                                            }
                                            Spacer()
                                            Button {
                                                toggleSelection(shot.id)
                                            } label: {
                                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                    .font(.system(size: 21))
                                                    .foregroundStyle(isSelected ? CamIDTheme.champagneGold : Color.white.opacity(0.85))
                                                    .shadow(color: .black.opacity(0.6), radius: 4)
                                                    .padding(6)
                                            }
                                        }

                                        Spacer()

                                        HStack(spacing: 4) {
                                            Text("#\(shot.index) · \(shot.qualityScore)đ")
                                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(Color.black.opacity(0.72), in: Capsule())
                                            Spacer()
                                            Button {
                                                inspectingShot = shot
                                            } label: {
                                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .padding(5)
                                                    .background(Color.black.opacity(0.68), in: Circle())
                                            }
                                        }
                                        .padding(6)
                                    }
                                }
                                .frame(height: 138)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(
                                            isSelected ? CamIDTheme.champagneGold : Color.white.opacity(0.14),
                                            lineWidth: isSelected ? 2.2 : 0.8
                                        )
                                )
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                    }

                    // Bottom Action Bar (Boomerang + GIF + Action Sequence + Save Selected)
                    VStack(spacing: 8) {
                        if shots.count >= 2 {
                            HStack(spacing: 6) {
                                Button { exportBoomerang() } label: {
                                    HStack(spacing: 4) {
                                        if isExportingBoomerang {
                                            ProgressView().tint(CamIDTheme.champagneGold).scaleEffect(0.75)
                                        } else {
                                            Image(systemName: "infinity")
                                        }
                                        Text("Boomerang")
                                    }
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(CamIDTheme.champagneGold)
                                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                                    .background(CamIDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(CamIDTheme.champagneGold.opacity(0.45), lineWidth: 0.9))
                                }
                                .disabled(isExportingBoomerang)

                                Button { exportGIF() } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "photo.stack")
                                        Text("Xuất GIF")
                                    }
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                                    .background(CamIDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.2), lineWidth: 0.8))
                                }
                                .disabled(isExportingBoomerang)

                                Button { exportActionSequence() } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "figure.run")
                                        Text("Chuỗi chuyển động")
                                    }
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                                    .background(CamIDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.2), lineWidth: 0.8))
                                }
                                .disabled(isExportingBoomerang)
                            }
                        }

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
                    .navigationTitle("Ảnh #\(shot.index) · \(shot.qualityScore)đ\(shot.isBestRecommended ? " ★" : "")")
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
            selectBestShots()
        }
    }

    private func selectBestShots() {
        let best = shots.filter { $0.isBestRecommended }.map { $0.id }
        if !best.isEmpty {
            selectedIDs = Set(best)
        } else if let first = shots.first {
            selectedIDs = [first.id]
        }
    }

    private func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func exportBoomerang() {
        guard !isExportingBoomerang else { return }
        let chosen = shots.filter { selectedIDs.contains($0.id) }
        let sourceShots = chosen.count >= 2 ? chosen : shots
        guard sourceShots.count >= 2 else { return }

        isExportingBoomerang = true
        boomerangStatus = "Đang dựng video Boomerang..."
        let rawDatas = sourceShots.map { $0.imageData }

        Task {
            let frames: [UIImage] = await Task.detached(priority: .userInitiated) {
                rawDatas.compactMap { ImageUtilities.downsample(data: $0, maxPixelSize: 1280) }
            }.value

            let res = await MovieSequenceWriter.exportSequenceToPhotos(frames: frames, fps: 10, boomerang: true)
            await MainActor.run {
                isExportingBoomerang = false
                switch res {
                case .success:
                    boomerangStatus = "Đã lưu video Boomerang vào Thư viện Ảnh!"
                case .failure(let err):
                    boomerangStatus = "Lỗi Boomerang: \(err.localizedDescription)"
                }
            }
        }
    }

    private func exportGIF() {
        guard !isExportingBoomerang else { return }
        let chosen = shots.filter { selectedIDs.contains($0.id) }
        let sourceShots = chosen.count >= 2 ? chosen : shots
        guard sourceShots.count >= 2 else { return }

        isExportingBoomerang = true
        boomerangStatus = "Đang xuất ảnh động GIF..."
        let rawDatas = sourceShots.map { $0.imageData }

        Task {
            let frames: [UIImage] = await Task.detached(priority: .userInitiated) {
                rawDatas.compactMap { ImageUtilities.downsample(data: $0, maxPixelSize: 720) }
            }.value
            let res = await GIFAndActionExporter.exportGIFToPhotos(frames: frames, fps: 8.0)
            await MainActor.run {
                isExportingBoomerang = false
                switch res {
                case .success:
                    boomerangStatus = "Đã lưu Ảnh động GIF vào Thư viện Ảnh!"
                case .failure(let err):
                    boomerangStatus = "Lỗi xuất GIF: \(err.localizedDescription)"
                }
            }
        }
    }

    private func exportActionSequence() {
        guard !isExportingBoomerang else { return }
        let chosen = shots.filter { selectedIDs.contains($0.id) }
        let sourceShots = chosen.count >= 2 ? chosen : shots
        guard sourceShots.count >= 2 else { return }

        isExportingBoomerang = true
        boomerangStatus = "Đang ghép chuỗi chuyển động vào 1 bức ảnh..."
        let rawDatas = sourceShots.map { $0.imageData }

        Task {
            let mergedData: Data? = await Task.detached(priority: .userInitiated) {
                let frames = rawDatas.compactMap { ImageUtilities.downsample(data: $0, maxPixelSize: 1600) }
                guard let merged = GIFAndActionExporter.synthesizeActionSequence(frames: frames) else { return nil }
                return merged.jpegData(compressionQuality: 0.95)
            }.value

            if let data = mergedData {
                let res = await PhotoLibraryService().saveNewPhotoData(data)
                await MainActor.run {
                    isExportingBoomerang = false
                    if case .success = res {
                        boomerangStatus = "Đã lưu ảnh Chuỗi Chuyển Động vào Thư viện!"
                    } else {
                        boomerangStatus = "Không thể lưu ảnh Chuỗi Chuyển Động."
                    }
                }
            } else {
                await MainActor.run {
                    isExportingBoomerang = false
                    boomerangStatus = "Không thể ghép chuỗi chuyển động."
                }
            }
        }
    }
}
