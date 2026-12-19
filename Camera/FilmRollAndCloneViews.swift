import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - #38 Pre-Capture Time-Travel Frame Picker (15 Frames Buffered BEFORE Shutter Tap!)

struct PreCapturePickerSheet: View {
    let frames: [UIImage]
    @ObservedObject var photoLibrary: PhotoLibraryService
    let onEditImage: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedIndex: Int = 0
    @State private var statusText: String? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                VStack(spacing: 14) {
                    Text("Kéo chọn đúng khoảnh khắc TRƯỚC lúc bấm nút chụp!")
                        .font(.caption)
                        .foregroundStyle(CamIDTheme.textSecondary)

                    if frames.indices.contains(selectedIndex) {
                        Image(uiImage: frames[selectedIndex])
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 370)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .padding(.horizontal, 12)
                    }

                    if let status = statusText {
                        Text(status)
                            .font(.caption.bold())
                            .foregroundStyle(CamIDTheme.champagneGold)
                    }

                    // Filmstrip timeline scrubber
                    VStack(spacing: 6) {
                        let offsetMs = (selectedIndex - (frames.count - 1)) * 100
                        Text(offsetMs == 0 ? "Khoảnh khắc bấm máy (0.0s)" : String(format: "Quay ngược %.1f giây trước bấm máy", Double(offsetMs) / 1000.0))
                            .font(.caption.monospaced().bold())
                            .foregroundStyle(CamIDTheme.champagneGold)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(frames.indices, id: \.self) { idx in
                                    Image(uiImage: frames[idx])
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 56, height: 74)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .strokeBorder(idx == selectedIndex ? CamIDTheme.champagneGold : Color.clear, lineWidth: 2.5)
                                        )
                                        .onTapGesture { selectedIndex = idx }
                                }
                            }
                            .padding(.horizontal, 14)
                        }
                    }

                    HStack(spacing: 10) {
                        ChampagnePrimaryButton(title: "Lưu khoảnh khắc này", icon: "square.and.arrow.down") {
                            guard frames.indices.contains(selectedIndex),
                                  let data = frames[selectedIndex].jpegData(compressionQuality: 0.95) else { return }
                            Task {
                                let res = await photoLibrary.saveNewPhotoData(data)
                                if case .success = res {
                                    statusText = "Đã lưu khung hình #\(selectedIndex + 1) vào Thư viện!"
                                }
                            }
                        }
                        Button("Chỉnh màu") {
                            guard frames.indices.contains(selectedIndex),
                                  let data = frames[selectedIndex].jpegData(compressionQuality: 0.95) else { return }
                            onEditImage(data)
                            dismiss()
                        }
                        .font(.caption.bold())
                        .foregroundStyle(CamIDTheme.champagneGold)
                        .padding(.horizontal, 14).padding(.vertical, 13)
                        .background(CamIDTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                .padding(.top, 8)
            }
            .navigationTitle("Quay Ngược Thời Gian (\(frames.count) khung)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            selectedIndex = max(0, frames.count - 1)
        }
    }
}

// MARK: - #17 Disposable Film Roll Lab Sheet (12 / 24 / 36 Shots -> Develop Roll + Contact Sheet!)

struct DisposableFilmRollSheet: View {
    @ObservedObject var store: DisposableFilmRollStore
    @ObservedObject var photoLibrary: PhotoLibraryService
    @Environment(\.dismiss) private var dismiss

    @State private var chosenStock: DisposableFilmStock = .kodakGold
    @State private var chosenCapacity: Int = 12
    @State private var isDeveloping = false
    @State private var developedSheetImage: UIImage? = nil
    @State private var feedbackText: String? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        if let sheet = developedSheetImage {
                            VStack(spacing: 12) {
                                Text("ĐÃ TRÁNG PHIM THÀNH CÔNG!")
                                    .font(.headline.bold()).foregroundStyle(CamIDTheme.champagneGold)
                                Image(uiImage: sheet)
                                    .resizable().scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                if let fb = feedbackText {
                                    Text(fb).font(.caption).foregroundStyle(CamIDTheme.pureWhite)
                                }
                                ChampagnePrimaryButton(title: "Lắp cuộn phim mới", icon: "film") {
                                    developedSheetImage = nil
                                    feedbackText = nil
                                }
                            }
                            .padding(14).camIDCard()
                        } else if store.roll.isActive {
                            // Active Roll Status Card (Unrevealed Film!)
                            VStack(spacing: 14) {
                                Image(systemName: "film.stack.fill")
                                    .font(.system(size: 46))
                                    .foregroundStyle(CamIDTheme.champagneGold)

                                Text("Cuộn đang chụp: \(store.roll.stock.rawValue)")
                                    .font(.headline).foregroundStyle(CamIDTheme.pureWhite)
                                Text("Đã chụp \(store.roll.shotFileNames.count) / \(store.roll.capacity) kiểu (chưa xem trước)")
                                    .font(.subheadline.bold()).foregroundStyle(CamIDTheme.champagneGold)

                                ProgressView(value: Double(store.roll.shotFileNames.count), total: Double(max(1, store.roll.capacity)))
                                    .tint(CamIDTheme.champagneGold)

                                Text("Chụp như máy phim thật: Ảnh được giấu kín trong cuộn phim cho đến khi bạn bấm Tráng Phim để rửa hàng loạt kèm Contact Sheet!")
                                    .font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                                    .multilineTextAlignment(.center)

                                ChampagnePrimaryButton(
                                    title: isDeveloping ? "Đang tráng phim trong phòng tối..." : "Tráng Phim Ngay (\(store.roll.shotFileNames.count) ảnh)",
                                    icon: "sparkles",
                                    isDisabled: store.roll.shotFileNames.isEmpty || isDeveloping
                                ) {
                                    isDeveloping = true
                                    Task {
                                        let result = await store.developAllShots(photoLibrary: photoLibrary)
                                        await MainActor.run {
                                            isDeveloping = false
                                            developedSheetImage = result.contactSheet
                                            feedbackText = "Đã lưu \(result.savedCount) ảnh phim + 1 bảng Contact Sheet vào Thư viện!"
                                        }
                                    }
                                }

                                Button("Hủy cuộn phim này", role: .destructive) {
                                    store.discardRoll()
                                }
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.dangerRed)
                            }
                            .padding(16).camIDCard()
                        } else {
                            // Setup New Disposable Film Roll
                            VStack(alignment: .leading, spacing: 14) {
                                Text("CHỌN CUỘN PHIM CỔ ĐIỂN")
                                    .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

                                ForEach(DisposableFilmStock.allCases) { st in
                                    Button { chosenStock = st } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(st.rawValue).font(.subheadline.bold()).foregroundStyle(CamIDTheme.pureWhite)
                                                Text(st.descriptionVN).font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                                            }
                                            Spacer()
                                            Image(systemName: chosenStock == st ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(chosenStock == st ? CamIDTheme.champagneGold : CamIDTheme.textMuted)
                                        }
                                        .padding(12)
                                        .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(chosenStock == st ? CamIDTheme.champagneGold : Color.clear, lineWidth: 1.2))
                                    }
                                }

                                Text("SỐ KIỂU MỖI CUỘN").font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                                Picker("Số kiểu", selection: $chosenCapacity) {
                                    Text("12 kiểu").tag(12)
                                    Text("24 kiểu").tag(24)
                                    Text("36 kiểu").tag(36)
                                }
                                .pickerStyle(.segmented)

                                ChampagnePrimaryButton(title: "Lắp Cuộn Phim & Bắt Đầu Chụp", icon: "camera.aperture") {
                                    store.startNewRoll(stock: chosenStock, capacity: chosenCapacity)
                                    dismiss()
                                }
                            }
                            .padding(14).camIDCard()
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Máy Phim Cổ Điển")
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

// MARK: - #18 Clone Photo (2 You in 1 Frame) & Mirror Symmetry Composer

enum CloneMirrorComposer {
    /// Blends left half of shot1 and right half of shot2 with a smooth feathered seam so two copies of the same person appear in 1 frame!
    static func mergeClone(leftHalfShot: UIImage, rightHalfShot: UIImage) -> UIImage? {
        let a = ImageUtilities.normalizedOrientation(leftHalfShot)
        let b = ImageUtilities.normalizedOrientation(rightHalfShot)
        guard let aCG = a.cgImage, let bCG = b.cgImage else { return a }
        let aCI = CIImage(cgImage: aCG)
        let extent = aCI.extent
        let bCI = CIImage(cgImage: bCG).transformed(
            by: CGAffineTransform(
                scaleX: extent.width / max(1, CGFloat(bCG.width)),
                y: extent.height / max(1, CGFloat(bCG.height))
            )
        ).cropped(to: extent)

        // Smooth horizontal gradient mask at center seam (feather width = 8%)
        let grad = CIFilter.linearGradient()
        grad.point0 = CGPoint(x: extent.width * 0.46, y: extent.midY)
        grad.point1 = CGPoint(x: extent.width * 0.54, y: extent.midY)
        grad.color0 = CIColor.black // keeps left (backgroundImage = aCI)
        grad.color1 = CIColor.white // shows right (inputImage = bCI)

        let blend = CIFilter.blendWithMask()
        blend.inputImage = bCI
        blend.backgroundImage = aCI
        blend.maskImage = grad.outputImage?.cropped(to: extent)

        guard let outCI = blend.outputImage?.cropped(to: extent),
              let outCG = ImageProcessingEngine.shared.ciContext.createCGImage(outCI, from: extent) else {
            return a
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }

    /// Creates artistic horizontal or vertical mirror symmetry photograph!
    static func createMirrorSymmetry(from image: UIImage, vertical: Bool) -> UIImage {
        let norm = ImageUtilities.normalizedOrientation(image)
        let size = norm.size
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            let cg = ctx.cgContext
            norm.draw(in: CGRect(origin: .zero, size: size))
            cg.saveGState()
            if vertical {
                cg.clip(to: CGRect(x: 0, y: size.height / 2, width: size.width, height: size.height / 2))
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: 1, y: -1)
                norm.draw(in: CGRect(origin: .zero, size: size))
            } else {
                cg.clip(to: CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height))
                cg.translateBy(x: size.width, y: 0)
                cg.scaleBy(x: -1, y: 1)
                norm.draw(in: CGRect(origin: .zero, size: size))
            }
            cg.restoreGState()
        }
    }
}
