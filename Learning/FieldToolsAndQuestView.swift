import SwiftUI
import UserNotifications

// MARK: - #26B Local Golden Hour / Blue Hour Notification Scheduler

enum GoldenHourNotificationScheduler {
    static func scheduleReminder(for schedule: SolarPhotographySchedule) async -> String {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        guard granted else {
            return "Chưa cấp quyền Thông báo. Hãy bật trong Cài đặt iPhone."
        }

        let now = Date()
        let targetDate: Date
        let label: String
        if schedule.eveningGoldenStart.addingTimeInterval(-20 * 60) > now {
            targetDate = schedule.eveningGoldenStart.addingTimeInterval(-20 * 60)
            label = "Giờ Vàng chiều (\(schedule.formatTime(schedule.eveningGoldenStart)))"
        } else {
            let tomorrowMorning = schedule.sunrise.addingTimeInterval(24 * 3600 - 20 * 60)
            targetDate = tomorrowMorning
            label = "Bình minh ngày mai (\(schedule.formatTime(schedule.sunrise)))"
        }

        let content = UNMutableNotificationContent()
        content.title = "CamID · Sắp đến giờ ánh sáng đẹp!"
        content.body = "Còn 20 phút nữa tới \(label) tại \(schedule.locationName). Chuẩn bị máy ảnh ngay!"
        content.sound = .default

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: targetDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let req = UNNotificationRequest(identifier: "camid_golden_hour_alert", content: content, trigger: trigger)

        center.removePendingNotificationRequests(withIdentifiers: ["camid_golden_hour_alert"])
        do {
            try await center.add(req)
            return "Đã đặt nhắc trước 20 phút cho \(label)!"
        } catch {
            return "Không thể đặt lịch nhắc: \(error.localizedDescription)"
        }
    }
}

// MARK: - #31 DOF & Hyperfocal Distance Pro Calculator

struct DOFHyperfocalCalculatorSheet: View {
    @Environment(\.dismiss) private var dismiss

    enum SensorPreset: String, CaseIterable, Identifiable {
        case fullFrame = "Full-Frame (35mm)"
        case apsc = "APS-C (1.5×)"
        case iphoneMain = "iPhone 1× (Cảm biến lớn)"
        case m43 = "Micro 4/3 (2×)"

        var id: String { rawValue }
        var circleOfConfusionMM: Double {
            switch self {
            case .fullFrame: return 0.030
            case .apsc: return 0.020
            case .iphoneMain: return 0.0085
            case .m43: return 0.015
            }
        }
        var defaultFocalMM: Double {
            switch self {
            case .fullFrame: return 50
            case .apsc: return 35
            case .iphoneMain: return 6.86
            case .m43: return 25
            }
        }
    }

    @State private var sensor: SensorPreset = .fullFrame
    @State private var focalMM: Double = 50.0
    @State private var apertureF: Double = 2.8
    @State private var subjectMeters: Double = 3.0

    private var hyperfocalMeters: Double {
        let c = sensor.circleOfConfusionMM
        let hMM = (focalMM * focalMM) / (apertureF * c) + focalMM
        return max(0.1, hMM / 1000.0)
    }

    private var nearLimitMeters: Double {
        let h = hyperfocalMeters * 1000.0
        let s = subjectMeters * 1000.0
        let dn = (h * s) / max(1.0, (h + (s - focalMM)))
        return max(0.05, dn / 1000.0)
    }

    private var farLimitMeters: Double? {
        let h = hyperfocalMeters * 1000.0
        let s = subjectMeters * 1000.0
        if s >= h { return nil } // Infinite!
        let df = (h * s) / max(1.0, (h - (s - focalMM)))
        return df / 1000.0
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        // Results Card
                        VStack(spacing: 12) {
                            Text("KẾT QUẢ VÙNG NÉT & SIÊU NÉT (HYPERFOCAL)")
                                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

                            HStack(spacing: 10) {
                                metricBox(title: "Siêu nét (Hyperfocal)", value: String(format: "%.2f m", hyperfocalMeters))
                                metricBox(title: "Độ sâu vùng nét", value: farLimitMeters == nil ? "Vô cực (∞)" : String(format: "%.2f m", max(0, (farLimitMeters ?? 0) - nearLimitMeters)))
                            }
                            HStack(spacing: 10) {
                                metricBox(title: "Vùng nét gần nhất", value: String(format: "%.2f m", nearLimitMeters))
                                metricBox(title: "Vùng nét xa nhất", value: farLimitMeters == nil ? "Vô cực (∞)" : String(format: "%.2f m", farLimitMeters!))
                            }

                            Text("Mẹo: Lấy nét đúng khoảng Siêu nét (\(String(format: "%.2fm", hyperfocalMeters))) để cảnh nét sắc từ \(String(format: "%.2fm", hyperfocalMeters / 2.0)) tới tận chân trời (∞)!")
                                .font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(14).camIDCard()

                        // Parameter Sliders
                        VStack(alignment: .leading, spacing: 14) {
                            Text("CẤU HÌNH CẢM BIẾN & ỐNG KÍNH")
                                .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)

                            Picker("Cảm biến", selection: $sensor) {
                                ForEach(SensorPreset.allCases) { s in Text(s.rawValue).tag(s) }
                            }
                            .pickerStyle(.menu)
                            .tint(CamIDTheme.champagneGold)
                            .onChange(of: sensor) { _, newS in focalMM = newS.defaultFocalMM }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Tiêu cự thật (mm)").font(.caption.bold()).foregroundStyle(.white)
                                    Spacer()
                                    Text(String(format: "%.1f mm", focalMM)).font(.caption.monospaced().bold()).foregroundStyle(CamIDTheme.champagneGold)
                                }
                                Slider(value: $focalMM, in: 4...200, step: 0.5).tint(CamIDTheme.champagneGold)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Khẩu độ (f-stop)").font(.caption.bold()).foregroundStyle(.white)
                                    Spacer()
                                    Text(String(format: "f/%.1f", apertureF)).font(.caption.monospaced().bold()).foregroundStyle(CamIDTheme.champagneGold)
                                }
                                Slider(value: $apertureF, in: 1.2...22.0, step: 0.2).tint(CamIDTheme.champagneGold)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Khoảng cách tới chủ thể").font(.caption.bold()).foregroundStyle(.white)
                                    Spacer()
                                    Text(String(format: "%.1f m", subjectMeters)).font(.caption.monospaced().bold()).foregroundStyle(CamIDTheme.champagneGold)
                                }
                                Slider(value: $subjectMeters, in: 0.3...30.0, step: 0.1).tint(CamIDTheme.champagneGold)
                            }
                        }
                        .padding(14).camIDCard()
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Máy Tính Vùng Nét DOF")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func metricBox(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
            Text(value).font(.headline.monospaced().bold()).foregroundStyle(CamIDTheme.pureWhite)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - #36 30-Day Photography Quest & Achievement Badges

struct PhotoQuestItem: Identifiable {
    let id: Int
    let title: String
    let hint: String
}

struct ThirtyDayPhotoQuestSheet: View {
    @ObservedObject var preferences: PreferencesStore
    let onOpenCamera: () -> Void
    @Environment(\.dismiss) private var dismiss

    private let quests: [PhotoQuestItem] = [
        PhotoQuestItem(id: 1, title: "Ánh sáng xuyên cửa sổ", hint: "Chụp 1 góc sáng xiên tạo bóng đổ rõ nét trong nhà."),
        PhotoQuestItem(id: 2, title: "Quy tắc 1/3 kinh điển", hint: "Đặt chủ thể chính vào giao điểm 1/3 trái hoặc phải."),
        PhotoQuestItem(id: 3, title: "Chân dung ngược sáng (Giờ Vàng)", hint: "Chụp viền tóc vàng óng ánh lúc 16h30–17h30."),
        PhotoQuestItem(id: 4, title: "Tối giản Đen Trắng", hint: "Dùng bộ màu Classic Noir chụp kiến trúc hoặc bóng người."),
        PhotoQuestItem(id: 5, title: "Góc chụp từ dưới thấp", hint: "Hạ máy sát mặt đất để chủ thể trông cao lớn và hùng vĩ."),
        PhotoQuestItem(id: 6, title: "Phản chiếu mặt nước / kính", hint: "Tìm vũng nước mưa hoặc cửa kính quán cafe để chụp phản chiếu."),
        PhotoQuestItem(id: 7, title: "Đường dẫn thị giác", hint: "Dùng hàng cây, cầu thang hoặc con đường dẫn mắt vào chủ thể."),
        PhotoQuestItem(id: 8, title: "Khung trong khung (Framing)", hint: "Chụp xuyên qua khung cửa, mái vòm hoặc tán lá."),
        PhotoQuestItem(id: 9, title: "Khoảnh khắc đường phố", hint: "Bắt 1 hành động tự nhiên của người qua đường bằng Auto Chụp."),
        PhotoQuestItem(id: 10, title: "Chụp đồ ăn Flatlay 90°", hint: "Dùng Tâm cân bằng 3D chụp thẳng từ trên xuống bàn cafe."),
        PhotoQuestItem(id: 11, title: "Đêm neon điện ảnh", hint: "Bật Chụp Đêm Chồng Khung kết hợp bộ màu Urban Night."),
        PhotoQuestItem(id: 12, title: "Sắc màu đơn sắc (Color Splash)", hint: "Chụp 1 vật thể màu đỏ/vàng nổi bật giữa nền trung tính."),
        PhotoQuestItem(id: 13, title: "Chuyển động lia máy (Panning)", hint: "Thử hiệu ứng Nhòe lia máy cho xe chạy trên phố."),
        PhotoQuestItem(id: 14, title: "Chi tiết Macro cận cảnh", hint: "Bật Kính lúp 3× chụp gân lá, giọt nước hoặc đồng hồ."),
        PhotoQuestItem(id: 15, title: "Bóng đổ hình học", hint: "Săn những đường bóng đổ sắc cạnh lúc nắng trưa/chiều."),
        PhotoQuestItem(id: 16, title: "Màu phim Nhật Bản nhẹ nhàng", hint: "Áp bộ màu Kyoto Morning / Fuji Mood cho bầu trời và cây xanh."),
        PhotoQuestItem(id: 17, title: "Kể chuyện bằng bàn tay", hint: "Chụp cận cảnh đôi tay đang làm việc, pha trà hay cầm sách."),
        PhotoQuestItem(id: 18, title: "Hoàng hôn Giờ Xanh (Blue Hour)", hint: "Chụp phố lên đèn trong 20 phút sau khi mặt trời lặn."),
        PhotoQuestItem(id: 19, title: "Phơi sáng vệt đèn xe", hint: "Bật chế độ Vẽ Ánh Sáng / Phơi sáng lâu chụp dòng xe tối."),
        PhotoQuestItem(id: 20, title: "Đối xứng hoàn hảo", hint: "Chụp hành lang, cầu hoặc mặt tiền tòa nhà cân đối 2 bên."),
        PhotoQuestItem(id: 21, title: "Chân dung không nhìn máy", hint: "Để mẫu nhìn ra xa hoặc cúi nhẹ tạo cảm giác điện ảnh tự nhiên."),
        PhotoQuestItem(id: 22, title: "Ảnh Nhân Bản sáng tạo", hint: "Dùng chế độ Clone 2 nửa tạo 2 phiên bản của chính bạn."),
        PhotoQuestItem(id: 23, title: "Bìa tạp chí Chữ sau người", hint: "Tạo 1 tấm ảnh poster tiêu đề ẩn sau chủ thể trong Phòng AI."),
        PhotoQuestItem(id: 24, title: "Mây trời & Không gian âm", hint: "Để bầu trời chiếm 70% khung hình tạo cảm giác rộng thoáng."),
        PhotoQuestItem(id: 25, title: "Dải phim nhựa 35mm", hint: "Chụp 4 khoảnh khắc trong 1 ngày rồi ghép thành Dải phim 35mm."),
        PhotoQuestItem(id: 26, title: "Chụp trong quán quen", hint: "Dùng tông ấm Vintage Soul hoặc Classic Brown."),
        PhotoQuestItem(id: 27, title: "Xóa đám đông du lịch", hint: "Thử Crowd Eraser ở một góc phố đông người đi lại."),
        PhotoQuestItem(id: 28, title: "Ảnh Nổi 3D Parallax", hint: "Chụp chủ thể tách biệt nền rồi xuất 1 Video 3D chuyển động."),
        PhotoQuestItem(id: 29, title: "Bộ ảnh đồng bộ 5 tấm", hint: "Dùng Đồng Bộ Bộ Ảnh để 5 tấm trong ngày cùng 1 gu màu."),
        PhotoQuestItem(id: 30, title: "Sách Ảnh Kỷ Niệm PDF", hint: "Tổng hợp 10 ảnh đẹp nhất tháng thành cuốn Photobook PDF của riêng bạn!")
    ]

    private var doneCount: Int { preferences.completedQuestDays.count }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        // Progress & Milestone Badges Card
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("THỬ THÁCH NHIẾP ẢNH 30 NGÀY")
                                        .font(.caption.bold()).foregroundStyle(CamIDTheme.champagneGold)
                                    Text("Đã hoàn thành \(doneCount)/30 nhiệm vụ")
                                        .font(.headline).foregroundStyle(CamIDTheme.pureWhite)
                                }
                                Spacer()
                                Text("\(Int(Double(doneCount) / 30.0 * 100))%")
                                    .font(.title2.bold()).foregroundStyle(CamIDTheme.champagneGold)
                            }
                            ProgressView(value: Double(doneCount), total: 30.0).tint(CamIDTheme.champagneGold)

                            HStack(spacing: 8) {
                                badgePill(title: "3 Ngày", unlocked: doneCount >= 3)
                                badgePill(title: "7 Ngày", unlocked: doneCount >= 7)
                                badgePill(title: "15 Ngày", unlocked: doneCount >= 15)
                                badgePill(title: "30 Ngày ★", unlocked: doneCount >= 30)
                            }
                        }
                        .padding(14).camIDCard()

                        // Quest List
                        VStack(spacing: 10) {
                            ForEach(quests) { q in
                                let done = preferences.completedQuestDays.contains(q.id)
                                HStack(spacing: 12) {
                                    Button {
                                        preferences.toggleQuestDay(q.id)
                                        preferences.triggerHaptic(.light)
                                    } label: {
                                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(done ? CamIDTheme.champagneGold : CamIDTheme.textMuted)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Ngày \(q.id): \(q.title)")
                                            .font(.subheadline.bold())
                                            .foregroundStyle(done ? CamIDTheme.champagneGold : CamIDTheme.pureWhite)
                                            .strikethrough(done, color: CamIDTheme.champagneGold.opacity(0.6))
                                        Text(q.hint)
                                            .font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                                    }
                                    Spacer()
                                    Button {
                                        dismiss()
                                        onOpenCamera()
                                    } label: {
                                        Image(systemName: "camera.fill")
                                            .font(.caption)
                                            .foregroundStyle(CamIDTheme.champagneGold)
                                            .padding(8)
                                            .background(CamIDTheme.deepBlack, in: Circle())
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
            .navigationTitle("Thử Thách 30 Ngày")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Xong") { dismiss() }.foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func badgePill(title: String, unlocked: Bool) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(unlocked ? CamIDTheme.deepBlack : CamIDTheme.textMuted)
            .frame(maxWidth: .infinity).padding(.vertical, 6)
            .background(unlocked ? CamIDTheme.champagneGold : CamIDTheme.deepBlack, in: Capsule())
    }
}
