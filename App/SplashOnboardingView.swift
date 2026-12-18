import SwiftUI

// MARK: - Screen #1: Màn hình khởi động (Splash)

struct SplashScreenView: View {
    @State private var scale: CGFloat = 0.86
    @State private var opacity: Double = 0.0

    var body: some View {
        ZStack {
            CamIDTheme.deepBlack.ignoresSafeArea()

            VStack(spacing: 18) {
                BrandAvatarView(size: 102)
                    .scaleEffect(scale)

                VStack(spacing: 6) {
                    Text("CamID")
                        .font(.system(size: 32, weight: .bold))
                        .tracking(2.0)
                        .foregroundStyle(CamIDTheme.pureWhite)

                    Text("NHIẾP ẢNH TRONG TẦM TAY")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(2.6)
                        .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
            .opacity(opacity)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.65)) {
                scale = 1.0
                opacity = 1.0
            }
        }
    }
}

// MARK: - Screen #2: Màn hình giới thiệu (Onboarding)

struct OnboardingView: View {
    let onFinish: () -> Void
    @State private var pageIndex: Int = 0

    private let slides: [(icon: String, title: String, desc: String)] = [
        (
            "camera.filters",
            "63 Bộ Màu Độc Quyền Chỉnh Một Chạm",
            "Chọn ảnh, chạm bộ màu yêu thích để xem kết quả tức thì, tinh chỉnh cường độ 0–100% và lưu ảnh chất lượng cao mà không làm hỏng ảnh gốc."
        ),
        (
            "camera.aperture",
            "Máy Ảnh Chuyên Nghiệp Thông Số Thật",
            "Kiểm soát trực tiếp ISO, tốc độ màn trập, bù sáng EV, lấy nét thủ công, cân bằng trắng và 6 lớp trợ lý bố cục ngay trên khung ngắm."
        ),
        (
            "waveform.path.ecg.rectangle",
            "Phòng Chỉnh Màu & Học Nhiếp Ảnh",
            "Đường cong RGB từng kênh, HSL 8 dải, Chia tông, Phân tích EXIF + Histogram và 14 bài học nhiếp ảnh tiếng Việt hoàn toàn ngoại tuyến."
        )
    ]

    var body: some View {
        ZStack {
            CamIDTheme.deepBlack.ignoresSafeArea()

            VStack(spacing: 24) {
                HStack {
                    BrandAvatarView(size: 36)
                    Text("CamID")
                        .font(.headline)
                        .foregroundStyle(CamIDTheme.pureWhite)
                    Spacer()
                    Button("Bỏ qua") {
                        onFinish()
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CamIDTheme.textSecondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                TabView(selection: $pageIndex) {
                    ForEach(Array(slides.enumerated()), id: \.offset) { idx, slide in
                        VStack(spacing: 22) {
                            Spacer()
                            ZStack {
                                Circle()
                                    .fill(CamIDTheme.champagneGold.opacity(0.12))
                                    .frame(width: 132, height: 132)
                                Circle()
                                    .strokeBorder(CamIDTheme.champagneGold.opacity(0.45), lineWidth: 1.2)
                                    .frame(width: 132, height: 132)
                                Image(systemName: slide.icon)
                                    .font(.system(size: 50, weight: .light))
                                    .foregroundStyle(CamIDTheme.champagneGold)
                            }

                            Text(slide.title)
                                .font(.title2.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)

                            Text(slide.desc)
                                .font(.subheadline)
                                .foregroundStyle(CamIDTheme.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineSpacing(4)
                                .padding(.horizontal, 28)

                            Spacer()
                        }
                        .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                // Page indicators
                HStack(spacing: 8) {
                    ForEach(0..<slides.count, id: \.self) { i in
                        Capsule()
                            .fill(pageIndex == i ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray)
                            .frame(width: pageIndex == i ? 24 : 8, height: 7)
                            .animation(.spring(response: 0.28), value: pageIndex)
                    }
                }

                ChampagnePrimaryButton(
                    title: pageIndex == slides.count - 1 ? "Bắt đầu trải nghiệm CamID" : "Tiếp tục",
                    icon: pageIndex == slides.count - 1 ? "sparkles" : "arrow.right"
                ) {
                    if pageIndex < slides.count - 1 {
                        withAnimation { pageIndex += 1 }
                    } else {
                        onFinish()
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 24)
            }
        }
        .preferredColorScheme(.dark)
    }
}
