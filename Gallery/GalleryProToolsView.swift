import SwiftUI
import MapKit
import Photos
import PhotosUI

// MARK: - #21 Photo Map (MapKit Geotagged Photo Memory Pins)

struct GeotaggedPhotoPin: Identifiable {
    let id: String
    let asset: PHAsset
    let coordinate: CLLocationCoordinate2D
    let thumbnail: UIImage
}

struct PhotoMapSheet: View {
    @ObservedObject var photoLibrary: PhotoLibraryService
    let onOpenPhotoInEditor: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pins: [GeotaggedPhotoPin] = []
    @State private var isLoading = true
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 16.0544, longitude: 108.2022),
            span: MKCoordinateSpan(latitudeDelta: 12.0, longitudeDelta: 12.0)
        )
    )
    @State private var selectedPin: GeotaggedPhotoPin? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                Map(position: $cameraPosition) {
                    ForEach(pins) { pin in
                        Annotation("", coordinate: pin.coordinate) {
                            Button {
                                selectedPin = pin
                            } label: {
                                Image(uiImage: pin.thumbnail)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(CamIDTheme.champagneGold, lineWidth: 2.2)
                                    )
                                    .shadow(color: .black.opacity(0.6), radius: 5)
                            }
                        }
                    }
                }
                .mapStyle(.standard(elevation: .realistic))

                if isLoading {
                    ProgressView("Đang đọc tọa độ GPS từ Thư viện...")
                        .padding(16)
                        .background(Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 14))
                        .tint(CamIDTheme.champagneGold)
                        .foregroundStyle(.white)
                } else if pins.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "map.fill").font(.largeTitle).foregroundStyle(CamIDTheme.champagneGold)
                        Text("Chưa có ảnh chứa dữ liệu vị trí GPS")
                            .font(.subheadline.bold()).foregroundStyle(.white)
                        Text("Bật Dịch vụ Định vị cho Máy ảnh để ảnh chụp sau này được ghim lên bản đồ kỷ niệm.")
                            .font(.caption).foregroundStyle(CamIDTheme.textSecondary).multilineTextAlignment(.center)
                    }
                    .padding(20)
                    .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 18))
                    .padding(24)
                }

                // Bottom Count Pill
                if !pins.isEmpty {
                    VStack {
                        Spacer()
                        Text("Đã ghim \(pins.count) kỷ niệm có tọa độ GPS")
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.deepBlack)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(CamIDTheme.champagneGold, in: Capsule())
                            .padding(.bottom, 16)
                    }
                }
            }
            .navigationTitle("Bản Đồ Kỷ Niệm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
            .sheet(item: $selectedPin) { pin in
                NavigationStack {
                    ZStack {
                        CamIDTheme.charcoalBlack.ignoresSafeArea()
                        VStack(spacing: 16) {
                            Image(uiImage: pin.thumbnail)
                                .resizable().scaledToFit()
                                .frame(maxHeight: 320)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                            Text(String(format: "Tọa độ: %.4f°N, %.4f°E", pin.coordinate.latitude, pin.coordinate.longitude))
                                .font(.caption.monospaced()).foregroundStyle(CamIDTheme.champagneGold)
                            if let d = pin.asset.creationDate {
                                Text("Chụp lúc: \(d.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                            }
                            ChampagnePrimaryButton(title: "Mở Chỉnh Màu Trong CamID", icon: "slider.horizontal.3") {
                                Task {
                                    if let data = await photoLibrary.loadFullImageData(for: pin.asset) {
                                        selectedPin = nil
                                        dismiss()
                                        onOpenPhotoInEditor(data)
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                        .padding()
                    }
                    .navigationTitle("Chi tiết địa điểm")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Đóng") { selectedPin = nil }.foregroundStyle(CamIDTheme.champagneGold)
                        }
                    }
                }
                .preferredColorScheme(.dark)
            }
        }
        .preferredColorScheme(.dark)
        .task { await loadGeotaggedPins() }
    }

    private func loadGeotaggedPins() async {
        let withGPS = photoLibrary.recentAssets.filter { $0.location != nil }.prefix(50)
        var loaded: [GeotaggedPhotoPin] = []
        let mgr = PHImageManager.default()
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .fastFormat
        opts.isSynchronous = true
        opts.isNetworkAccessAllowed = true

        for asset in withGPS {
            guard let coord = asset.location?.coordinate else { continue }
            var thumb: UIImage?
            mgr.requestImage(for: asset, targetSize: CGSize(width: 140, height: 140), contentMode: .aspectFill, options: opts) { img, _ in
                thumb = img
            }
            if let thumb {
                loaded.append(GeotaggedPhotoPin(id: asset.localIdentifier, asset: asset, coordinate: coord, thumbnail: thumb))
            }
        }
        pins = loaded
        if let first = loaded.first {
            cameraPosition = .region(
                MKCoordinateRegion(center: first.coordinate, span: MKCoordinateSpan(latitudeDelta: 1.5, longitudeDelta: 1.5))
            )
        }
        isLoading = false
    }
}

// MARK: - #25 AI Gallery Cleaner (Finds Blurry & Duplicate Photos Safely)

struct CleanCandidateItem: Identifiable {
    let id: String
    let asset: PHAsset
    let thumbnail: UIImage
    let reason: String
    let score: Int
}

struct AIGalleryCleanerSheet: View {
    @ObservedObject var photoLibrary: PhotoLibraryService
    @Environment(\.dismiss) private var dismiss

    @State private var isScanning = false
    @State private var scanProgressText = "Bấm Quét để AI tìm ảnh rung mờ & ảnh chụp trùng góc."
    @State private var candidates: [CleanCandidateItem] = []
    @State private var selectedIDs: Set<String> = []
    @State private var statusBanner: String? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                VStack(spacing: 12) {
                    VStack(spacing: 8) {
                        Text(scanProgressText)
                            .font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                            .multilineTextAlignment(.center)
                        if let st = statusBanner {
                            Text(st).font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                        }
                        ChampagnePrimaryButton(title: isScanning ? "AI đang phân tích độ nét & ảnh trùng..." : "Quét 60 Ảnh Gần Nhất", icon: "sparkles.rectangle.stack", isDisabled: isScanning) {
                            runAIScan()
                        }
                    }
                    .padding(14).camIDCard()
                    .padding(.horizontal, 14)

                    if !candidates.isEmpty {
                        HStack {
                            Text("Tìm thấy \(candidates.count) ảnh gợi ý dọn").font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
                            Spacer()
                            Button("Chọn tất cả") { selectedIDs = Set(candidates.map { $0.id }) }
                                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                        }
                        .padding(.horizontal, 16)

                        ScrollView {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                                ForEach(candidates) { item in
                                    let sel = selectedIDs.contains(item.id)
                                    ZStack(alignment: .topTrailing) {
                                        Image(uiImage: item.thumbnail)
                                            .resizable().scaledToFill()
                                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 120, maxHeight: 120)
                                            .clipped()
                                            .onTapGesture {
                                                if sel { selectedIDs.remove(item.id) } else { selectedIDs.insert(item.id) }
                                            }
                                        Image(systemName: sel ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(sel ? CamIDTheme.dangerRed : .white)
                                            .padding(6)

                                        VStack {
                                            Spacer()
                                            Text(item.reason)
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 6).padding(.vertical, 3)
                                                .background(Color.black.opacity(0.75), in: Capsule())
                                                .padding(5)
                                        }
                                    }
                                    .frame(height: 120)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(sel ? CamIDTheme.dangerRed : Color.white.opacity(0.14), lineWidth: sel ? 2 : 0.8))
                                }
                            }
                            .padding(.horizontal, 14)
                        }

                        if !selectedIDs.isEmpty {
                            Button {
                                deleteSelectedAssets()
                            } label: {
                                Label("Xóa \(selectedIDs.count) ảnh đã chọn (iOS xác nhận)", systemImage: "trash.fill")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                                    .background(CamIDTheme.dangerRed, in: RoundedRectangle(cornerRadius: 14))
                            }
                            .padding(.horizontal, 16).padding(.bottom, 12)
                        }
                    } else {
                        Spacer()
                    }
                }
                .padding(.top, 8)
            }
            .navigationTitle("AI Quét Ảnh Mờ & Trùng")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func runAIScan() {
        let pool = Array(photoLibrary.recentAssets.prefix(60))
        guard !pool.isEmpty else {
            scanProgressText = "Thư viện hiện chưa có ảnh để quét."
            return
        }
        isScanning = true
        candidates = []
        selectedIDs = []
        statusBanner = nil

        Task {
            var found: [CleanCandidateItem] = []
            var seenHashes: [(hash: UInt64, score: Int, id: String)] = []
            let mgr = PHImageManager.default()
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .fastFormat
            opts.isSynchronous = true

            for (idx, asset) in pool.enumerated() {
                await MainActor.run { scanProgressText = "Đang quét ảnh \(idx + 1)/\(pool.count)..." }
                var thumb: UIImage?
                mgr.requestImage(for: asset, targetSize: CGSize(width: 220, height: 220), contentMode: .aspectFill, options: opts) { img, _ in
                    thumb = img
                }
                guard let thumb else { continue }
                let (score, hash): (Int, UInt64) = await Task.detached(priority: .userInitiated) {
                    let s = SmartPhotoScoringService.scoreImage(thumb)
                    let h = computeDHash(thumb)
                    return (s, h)
                }.value

                if score < 42 {
                    found.append(CleanCandidateItem(id: asset.localIdentifier, asset: asset, thumbnail: thumb, reason: "Mờ (\(score)đ)", score: score))
                } else if let match = seenHashes.first(where: { ($0.hash ^ hash).nonzeroBitCount <= 6 }) {
                    // Keep sharper one; flag weaker duplicate
                    if score <= match.score {
                        found.append(CleanCandidateItem(id: asset.localIdentifier, asset: asset, thumbnail: thumb, reason: "Trùng góc", score: score))
                    }
                }
                seenHashes.append((hash, score, asset.localIdentifier))
            }

            await MainActor.run {
                isScanning = false
                candidates = found
                selectedIDs = Set(found.map { $0.id })
                scanProgressText = found.isEmpty
                    ? "Tuyệt vời! 60 ảnh gần nhất đều sắc nét và không bị trùng."
                    : "Đã hoàn tất quét · Chọn ảnh muốn dọn để giải phóng dung lượng."
            }
        }
    }

    private func deleteSelectedAssets() {
        let toDelete = candidates.filter { selectedIDs.contains($0.id) }.map { $0.asset }
        guard !toDelete.isEmpty else { return }
        Task {
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.deleteAssets(toDelete as NSArray)
                }
                candidates.removeAll { selectedIDs.contains($0.id) }
                selectedIDs.removeAll()
                photoLibrary.reloadLibrary()
                statusBanner = "Đã dọn sạch ảnh đã chọn khỏi Thư viện!"
            } catch {
                statusBanner = "Đã hủy xóa ảnh."
            }
        }
    }
}

private func computeDHash(_ image: UIImage) -> UInt64 {
    guard let cg = image.cgImage else { return 0 }
    let w = 9, h = 8
    var gray = [UInt8](repeating: 0, count: w * h)
    let cs = CGColorSpaceCreateDeviceGray()
    guard let ctx = CGContext(data: &gray, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: cs, bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    var hash: UInt64 = 0
    var bit: UInt64 = 1
    for y in 0..<h {
        for x in 0..<8 {
            if gray[y * w + x] > gray[y * w + x + 1] { hash |= bit }
            bit <<= 1
        }
    }
    return hash
}

// MARK: - #35 Instagram / Threads 3-Column Feed Grid Planner

struct FeedGridPlannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var gridPhotos: [FeedTileItem] = []
    @State private var selectedForSwapID: UUID? = nil

    struct FeedTileItem: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    private let cols = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                VStack(spacing: 12) {
                    // Mock Profile Header
                    HStack(spacing: 12) {
                        BrandAvatarView(size: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Lưới Feed Instagram / Threads")
                                .font(.subheadline.bold()).foregroundStyle(CamIDTheme.pureWhite)
                            Text("Chạm 2 ảnh liên tiếp để hoán đổi vị trí & kiểm tra độ hài hòa màu sắc")
                                .font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16).padding(.top, 8)

                    PhotosPicker(selection: $pickerItems, maxSelectionCount: 15, matching: .images) {
                        Label(gridPhotos.isEmpty ? "Chọn 3–15 ảnh để xếp thử lưới Feed" : "Thêm ảnh vào lưới (\(gridPhotos.count)/15)", systemImage: "plus.square.on.square")
                            .font(.caption.bold()).foregroundStyle(CamIDTheme.deepBlack)
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(CamIDTheme.champagneGold, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .padding(.horizontal, 16)

                    if gridPhotos.isEmpty {
                        Spacer()
                        Text("Chưa có ảnh nào trên lưới xem trước")
                            .font(.subheadline).foregroundStyle(CamIDTheme.textMuted)
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVGrid(columns: cols, spacing: 2) {
                                ForEach(gridPhotos) { item in
                                    let isSwapping = selectedForSwapID == item.id
                                    ZStack(alignment: .topTrailing) {
                                        Image(uiImage: item.image)
                                            .resizable().scaledToFill()
                                            .frame(minWidth: 0, maxWidth: .infinity)
                                            .aspectRatio(1.0, contentMode: .fill)
                                            .clipped()
                                            .overlay(Rectangle().strokeBorder(isSwapping ? CamIDTheme.champagneGold : Color.clear, lineWidth: 3))
                                            .onTapGesture { handleTileTap(item.id) }

                                        Button {
                                            gridPhotos.removeAll { $0.id == item.id }
                                            if selectedForSwapID == item.id { selectedForSwapID = nil }
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(.white.opacity(0.85))
                                                .shadow(radius: 3)
                                                .padding(4)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 2)
                        }
                    }
                }
            }
            .navigationTitle("Lập Kế Hoạch Lưới Feed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !gridPhotos.isEmpty {
                        Button("Xóa lưới") { gridPhotos.removeAll(); selectedForSwapID = nil }
                            .foregroundStyle(CamIDTheme.dangerRed)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    for it in items {
                        if let d = try? await it.loadTransferable(type: Data.self),
                           let ui = ImageUtilities.downsample(data: d, maxPixelSize: 600) {
                            gridPhotos.append(FeedTileItem(image: ui))
                        }
                    }
                    pickerItems = []
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func handleTileTap(_ id: UUID) {
        guard let firstID = selectedForSwapID else {
            selectedForSwapID = id
            return
        }
        if firstID == id {
            selectedForSwapID = nil
            return
        }
        if let idxA = gridPhotos.firstIndex(where: { $0.id == firstID }),
           let idxB = gridPhotos.firstIndex(where: { $0.id == id }) {
            withAnimation(.spring(response: 0.25)) {
                gridPhotos.swapAt(idxA, idxB)
            }
        }
        selectedForSwapID = nil
    }
}
