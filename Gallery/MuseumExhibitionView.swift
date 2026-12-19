import SwiftUI
import Photos

// MARK: - #50 Full-Screen Museum Exhibition Slideshow Mode

struct MuseumExhibitionView: View {
    let assets: [PHAsset]
    @ObservedObject var photoLibrary: PhotoLibraryService
    @Environment(\.dismiss) private var dismiss

    @State private var currentIndex: Int = 0
    @State private var displayedImage: UIImage? = nil
    @State private var exifFooterText: String = ""
    @State private var dateHeaderText: String = ""
    @State private var isPlaying: Bool = true
    @State private var intervalSeconds: Double = 5.0
    @State private var showControls: Bool = true
    @State private var zoomScale: CGFloat = 1.0
    @State private var timer: Timer? = nil

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let img = displayedImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(zoomScale)
                    .padding(18)
                    .transition(.opacity)
                    .id(currentIndex)
            } else if assets.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "photo.artframe").font(.system(size: 46)).foregroundStyle(CamIDTheme.champagneGold)
                    Text("Chưa có ảnh trong Thư viện để triển lãm")
                        .font(.subheadline).foregroundStyle(CamIDTheme.textSecondary)
                }
            } else {
                ProgressView().tint(CamIDTheme.champagneGold)
            }

            // Subtle Museum Placard at Bottom-Left
            VStack {
                if showControls {
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                                .padding(10)
                                .background(Color.white.opacity(0.14), in: Circle())
                        }
                        Spacer()
                        Text("TRIỂN LÃM CAMID  ·  \(min(currentIndex + 1, max(1, assets.count)))/\(assets.count)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CamIDTheme.champagneGold)
                        Spacer()
                        Menu {
                            Button("Nhanh (3 giây)") { intervalSeconds = 3.0; restartTimer() }
                            Button("Vừa (5 giây)") { intervalSeconds = 5.0; restartTimer() }
                            Button("Chậm bảo tàng (8 giây)") { intervalSeconds = 8.0; restartTimer() }
                        } label: {
                            Text("\(Int(intervalSeconds))s")
                                .font(.caption.monospaced().bold())
                                .foregroundStyle(CamIDTheme.champagneGold)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Color.white.opacity(0.12), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                }

                Spacer()

                // Museum EXIF Placard
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 3) {
                        if !dateHeaderText.isEmpty {
                            Text(dateHeaderText)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(CamIDTheme.champagneGold.opacity(0.85))
                        }
                        if !exifFooterText.isEmpty {
                            Text(exifFooterText)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.62))
                        }
                    }
                    Spacer()

                    if showControls && !assets.isEmpty {
                        HStack(spacing: 14) {
                            Button { step(by: -1) } label: {
                                Image(systemName: "backward.fill").foregroundStyle(.white)
                            }
                            Button {
                                isPlaying.toggle()
                                if isPlaying { restartTimer() } else { timer?.invalidate(); timer = nil }
                            } label: {
                                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                    .foregroundStyle(CamIDTheme.deepBlack)
                                    .frame(width: 36, height: 36)
                                    .background(CamIDTheme.champagneGold, in: Circle())
                            }
                            Button { step(by: 1) } label: {
                                Image(systemName: "forward.fill").foregroundStyle(.white)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 22)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.25)) { showControls.toggle() }
        }
        .statusBarHidden(true)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            loadCurrentSlide()
            restartTimer()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            timer?.invalidate(); timer = nil
        }
    }

    private func step(by delta: Int) {
        guard !assets.isEmpty else { return }
        currentIndex = (currentIndex + delta + assets.count) % assets.count
        loadCurrentSlide()
        if isPlaying { restartTimer() }
    }

    private func restartTimer() {
        timer?.invalidate()
        guard isPlaying, assets.count > 1 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: intervalSeconds, repeats: true) { _ in
            Task { @MainActor in
                step(by: 1)
            }
        }
    }

    private func loadCurrentSlide() {
        guard assets.indices.contains(currentIndex) else { return }
        let asset = assets[currentIndex]
        if let d = asset.creationDate {
            dateHeaderText = d.formatted(date: .long, time: .shortened)
        } else {
            dateHeaderText = "CamID Exhibition"
        }

        Task {
            guard let data = await photoLibrary.loadFullImageData(for: asset),
                  let ui = ImageUtilities.downsample(data: data, maxPixelSize: 1800) else { return }
            let exif = RealEXIFSummary.extract(from: data)
            let specs = [exif.deviceLine, exif.specsLine].compactMap { $0 }.joined(separator: "  ·  ")
            await MainActor.run {
                zoomScale = 1.0
                withAnimation(.easeInOut(duration: 0.55)) {
                    displayedImage = ui
                    exifFooterText = specs.isEmpty ? "CamID Gallery · Nhiếp ảnh trong tầm tay" : specs
                }
                withAnimation(.linear(duration: intervalSeconds)) {
                    zoomScale = 1.045
                }
            }
        }
    }
}
