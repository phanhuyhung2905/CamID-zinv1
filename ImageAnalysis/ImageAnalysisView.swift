import SwiftUI

struct ImageAnalysisView: View {
    let imageData: Data
    let previewImage: UIImage?

    @Environment(\.dismiss) private var dismiss
    @State private var report: PhotoAnalysisReport? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                if let report {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 16) {
                            if let previewImage {
                                Image(uiImage: previewImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxHeight: 200)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }

                            // Real RGB Histogram Card
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("BIỂU ĐỒ ÁNH SÁNG & MÀU SẮC (HISTOGRAM)")
                                        .font(.caption.bold())
                                        .foregroundStyle(CamIDTheme.champagneGold)
                                    Spacer()
                                    Text("Sáng TB: \(report.averageBrightnessPercent)%")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(CamIDTheme.textSecondary)
                                }
                                RealHistogramView(histogram: report.histogram)
                                Text("Độ tương phản đo được: \(report.contrastScoreText)")
                                    .font(.caption)
                                    .foregroundStyle(CamIDTheme.textSecondary)
                            }
                            .padding(14)
                            .camIDCard()

                            // Vision Analysis Card
                            VStack(alignment: .leading, spacing: 10) {
                                Text("PHÂN TÍCH THỊ GIÁC (VISION)")
                                    .font(.caption.bold())
                                    .foregroundStyle(CamIDTheme.champagneGold)

                                infoRow("Khuôn mặt phát hiện", "\(report.detectedFaceCount)")
                                infoRow("Dữ liệu chiều sâu chân dung", report.hasDepthData ? "Có hỗ trợ bản đồ chiều sâu" : "Không có (dùng tách chủ thể Vision)")

                                if !report.sceneLabels.isEmpty {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("Ngữ cảnh nhận diện")
                                            .font(.caption)
                                            .foregroundStyle(CamIDTheme.textSecondary)
                                        HStack(spacing: 6) {
                                            ForEach(report.sceneLabels, id: \.self) { label in
                                                Text(label)
                                                    .font(.caption2.bold())
                                                    .foregroundStyle(CamIDTheme.pureWhite)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(CamIDTheme.surfaceGray, in: Capsule())
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(14)
                            .camIDCard()

                            // File & Real EXIF Card (Never fabricates absent EXIF!)
                            VStack(alignment: .leading, spacing: 10) {
                                Text("THÔNG SỐ TỆP & EXIF THỰC TẾ")
                                    .font(.caption.bold())
                                    .foregroundStyle(CamIDTheme.champagneGold)

                                infoRow("Độ phân giải", report.resolutionText)
                                infoRow("Định dạng", report.formatName)
                                if let size = report.fileSizeBytes {
                                    infoRow("Dung lượng", ImageUtilities.formattedFileSize(size))
                                }
                                if let profile = report.colorProfile {
                                    infoRow("Không gian màu", profile)
                                }
                                if let device = report.deviceModel {
                                    infoRow("Thiết bị chụp", device)
                                }
                                if let lens = report.lensModel {
                                    infoRow("Ống kính", lens)
                                }
                                if let iso = report.iso {
                                    infoRow("ISO", "\(iso)")
                                }
                                if let shutter = report.shutterSpeedText {
                                    infoRow("Tốc độ màn trập", shutter)
                                }
                                if let aperture = report.apertureText {
                                    infoRow("Khẩu độ", aperture)
                                }
                                if let focal = report.focalLengthText {
                                    infoRow("Tiêu cự", focal)
                                }
                                if let date = report.captureDate {
                                    infoRow("Thời gian chụp", formattedDate(date))
                                }
                                if let lat = report.latitude, let lon = report.longitude {
                                    infoRow("Tọa độ vị trí", String(format: "%.5f, %.5f", lat, lon))
                                }

                                if report.iso == nil && report.shutterSpeedText == nil && report.apertureText == nil {
                                    Text("Tệp ảnh này không chứa dữ liệu EXIF máy ảnh (ví dụ ảnh tải từ mạng hoặc ảnh chụp màn hình). CamID chỉ hiển thị dữ liệu thực tế có trong ảnh.")
                                        .font(.caption2)
                                        .foregroundStyle(CamIDTheme.textMuted)
                                        .padding(.top, 4)
                                }
                            }
                            .padding(14)
                            .camIDCard()
                        }
                        .padding(16)
                    }
                } else {
                    VStack(spacing: 12) {
                        ProgressView().tint(CamIDTheme.champagneGold)
                        Text("Đang phân tích ảnh...")
                            .font(.subheadline)
                            .foregroundStyle(CamIDTheme.textSecondary)
                    }
                }
            }
            .navigationTitle("Phân tích ảnh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            report = await ImageAnalyzerService.analyze(data: imageData)
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.caption)
                .foregroundStyle(CamIDTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.caption.bold())
                .foregroundStyle(CamIDTheme.pureWhite)
                .multilineTextAlignment(.trailing)
        }
    }

    private func formattedDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "HH:mm · dd/MM/yyyy"
        return f.string(from: date)
    }
}
