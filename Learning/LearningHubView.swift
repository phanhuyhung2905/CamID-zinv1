import SwiftUI
import SwiftData

struct LearningHubView: View {
    @ObservedObject var preferences: PreferencesStore
    let onSelectPresetForEditing: (ColorPreset) -> Void
    let onOpenEditor: () -> Void
    let onOpenCamera: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Query private var progressEntries: [LessonProgressEntry]
    @Query(sort: \CustomColorPreset.createdAt, order: .reverse) private var savedCustomPresets: [CustomColorPreset]
    @Query private var favoriteEntries: [FavoritePresetEntry]

    @State private var selectedLesson: LearningLesson? = nil
    @State private var showPresetBrowser = false
    @State private var showDOFCalculator = false
    @State private var showPhotoQuest = false
    @State private var goldenAlertFeedback: String? = nil
    @StateObject private var goldenHourService = GoldenHourService()

    private var completedLessonIDs: Set<Int> {
        Set(progressEntries.filter { $0.isCompleted }.map { $0.lessonID })
    }

    private var featuredPresets: [ColorPreset] {
        let picks = ["cinema_pro", "teal_orange", "seoul_soft", "tokyo_film", "golden_luxury", "classic_noir"]
        return picks.compactMap { id in PresetLibrary.builtInPresets.first(where: { $0.id == id }) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        heroHeader

                        quickLaunchRow

                        goldenHourCard

                        // Field Pro Tools (#31 DOF Calculator & #36 30-Day Photo Quest)
                        HStack(spacing: 12) {
                            Button { showDOFCalculator = true } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "scope")
                                        .font(.title3).foregroundStyle(CamIDTheme.champagneGold)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Tính Vùng Nét").font(.subheadline.bold()).foregroundStyle(CamIDTheme.pureWhite)
                                        Text("DOF · Siêu nét").font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(13).camIDCard(cornerRadius: 16)
                            }

                            Button { showPhotoQuest = true } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "flame.fill")
                                        .font(.title3).foregroundStyle(CamIDTheme.champagneGold)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Thử Thách 30 Ngày").font(.subheadline.bold()).foregroundStyle(CamIDTheme.pureWhite)
                                        Text("\(preferences.completedQuestDays.count)/30 hoàn thành").font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(13).camIDCard(cornerRadius: 16)
                            }
                        }

                        featuredPresetsSection

                        learningCenterSection

                        Spacer(minLength: 20)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }
            }
            .navigationBarHidden(true)
            .sheet(item: $selectedLesson) { lesson in
                LessonDetailView(
                    lesson: lesson,
                    isCompleted: completedLessonIDs.contains(lesson.id),
                    onToggleComplete: { toggleLessonCompletion(lesson.id) },
                    onPracticeCamera: {
                        selectedLesson = nil
                        onOpenCamera()
                    },
                    onPracticeEditor: {
                        selectedLesson = nil
                        onOpenEditor()
                    }
                )
            }
            .sheet(isPresented: $showPresetBrowser) {
                PresetBrowserView(
                    customPresets: savedCustomPresets.compactMap { $0.toColorPreset() },
                    favoriteIDs: Set(favoriteEntries.map { $0.presetID }),
                    onToggleFavorite: toggleFavorite,
                    onApplyPreset: { preset in
                        onSelectPresetForEditing(preset)
                    }
                )
            }
            .sheet(isPresented: $showDOFCalculator) {
                DOFHyperfocalCalculatorSheet()
            }
            .sheet(isPresented: $showPhotoQuest) {
                ThirtyDayPhotoQuestSheet(preferences: preferences, onOpenCamera: onOpenCamera)
            }
        }
    }

    // MARK: - Home Hero Header (Screen #3: Trang chủ / Khám phá)

    private var heroHeader: some View {
        HStack(spacing: 14) {
            BrandAvatarView(size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text("CamID")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(CamIDTheme.pureWhite)
                Text("Nhiếp ảnh trong tầm tay")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(CamIDTheme.champagneGold)
            }
            Spacer()
            Button {
                showPresetBrowser = true
            } label: {
                Text("Kho bộ màu")
                    .font(.caption.bold())
                    .foregroundStyle(CamIDTheme.deepBlack)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(CamIDTheme.champagneGold, in: Capsule())
            }
        }
    }

    // MARK: - Quick Launch Actions

    private var quickLaunchRow: some View {
        HStack(spacing: 12) {
            Button(action: onOpenEditor) {
                HStack(spacing: 10) {
                    Image(systemName: "wand.and.stars")
                        .font(.title3)
                        .foregroundStyle(CamIDTheme.champagneGold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Chỉnh 1 chạm")
                            .font(.subheadline.bold())
                            .foregroundStyle(CamIDTheme.pureWhite)
                        Text("\(PresetLibrary.builtInPresets.count) bộ màu sẵn")
                            .font(.caption2)
                            .foregroundStyle(CamIDTheme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .camIDCard(cornerRadius: 16)
            }

            Button(action: onOpenCamera) {
                HStack(spacing: 10) {
                    Image(systemName: "camera.aperture")
                        .font(.title3)
                        .foregroundStyle(CamIDTheme.champagneGold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Chụp Pro")
                            .font(.subheadline.bold())
                            .foregroundStyle(CamIDTheme.pureWhite)
                        Text("ISO · Màn trập")
                            .font(.caption2)
                            .foregroundStyle(CamIDTheme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .camIDCard(cornerRadius: 16)
            }
        }
    }

    // MARK: - Golden Hour & Blue Hour Offline Astronomy Card (Auto GPS Place & Current Light Zone)

    private var goldenHourCard: some View {
        let s = goldenHourService.schedule
        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("LỊCH GIỜ VÀNG & GIỜ XANH", systemImage: "sun.horizon.fill")
                        .font(.caption.bold())
                        .foregroundStyle(CamIDTheme.champagneGold)

                    // Exact Detected Place + Region
                    HStack(spacing: 5) {
                        Image(systemName: goldenHourService.isUsingGPS ? "mappin.and.ellipse" : "building.2.fill")
                            .font(.caption2)
                            .foregroundStyle(CamIDTheme.champagneGold)
                        Text(s.locationName)
                            .font(.subheadline.bold())
                            .foregroundStyle(CamIDTheme.pureWhite)
                            .lineLimit(1)
                    }
                    Text("\(s.regionSubtitle) · \(s.coordinateText)")
                        .font(.caption2)
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
                Spacer()
                Button {
                    goldenHourService.requestGPSLocation()
                } label: {
                    HStack(spacing: 4) {
                        if goldenHourService.isLocating {
                            ProgressView().scaleEffect(0.65).tint(CamIDTheme.deepBlack)
                        } else {
                            Image(systemName: "location.fill")
                        }
                        Text(goldenHourService.isUsingGPS ? "GPS Bật" : "Định vị")
                    }
                    .font(.caption2.bold())
                    .foregroundStyle(goldenHourService.isUsingGPS ? CamIDTheme.deepBlack : CamIDTheme.champagneGold)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(goldenHourService.isUsingGPS ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                }
            }

            // Current Lighting Zone Live Banner (Shows EXACT current zone: Blue Hour / Golden Hour / Daylight / Night)
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(hex: s.currentZoneHex))
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Hiện tại: \(s.currentLightingZoneTitle)")
                        .font(.caption.bold())
                        .foregroundStyle(Color(hex: s.currentZoneHex))
                    Text(s.nextHighlightLabel)
                        .font(.caption2)
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 12))

            if let err = goldenHourService.gpsErrorText {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(CamIDTheme.dangerRed)
            }

            // #26B Local Golden Hour Notification Button
            HStack {
                Button {
                    Task {
                        goldenAlertFeedback = await GoldenHourNotificationScheduler.scheduleReminder(for: s)
                    }
                } label: {
                    Label("Nhắc trước 20 phút khi tới Giờ Vàng", systemImage: "bell.badge.fill")
                        .font(.caption2.bold())
                        .foregroundStyle(CamIDTheme.champagneGold)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(CamIDTheme.deepBlack, in: Capsule())
                        .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.4), lineWidth: 0.8))
                }
                Spacer()
            }
            if let alertFb = goldenAlertFeedback {
                Text(alertFb)
                    .font(.caption2.bold())
                    .foregroundStyle(CamIDTheme.champagneGold)
            }

            // Quick Vietnam City Picker
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(VietnamCityPreset.presets) { city in
                        let sel = (!goldenHourService.isUsingGPS && goldenHourService.selectedCity.id == city.id)
                        Button(city.name) {
                            goldenHourService.selectCity(city)
                        }
                        .font(.caption2.bold())
                        .foregroundStyle(sel ? CamIDTheme.deepBlack : CamIDTheme.textSecondary)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(sel ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                    }
                }
            }

            HStack(spacing: 8) {
                solarBadge(title: "Giờ Xanh sáng", time: s.formatTime(s.morningBlueHourStart), color: Color(hex: "60A5FA"))
                solarBadge(title: "Bình minh", time: s.formatTime(s.sunrise), color: CamIDTheme.champagneGold)
                solarBadge(title: "Giờ Vàng chiều", time: s.formatTime(s.eveningGoldenStart), color: Color(hex: "F59E0B"))
                solarBadge(title: "Hoàng hôn", time: s.formatTime(s.sunset), color: Color(hex: "F97316"))
            }
        }
        .padding(14)
        .camIDCard(cornerRadius: 18)
    }

    private func solarBadge(title: String, time: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(CamIDTheme.textSecondary)
                .lineLimit(1)
            Text(time)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Featured Exclusive Presets Showcase

    private var featuredPresetsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("BỘ MÀU NỔI BẬT")
                    .font(.caption.bold())
                    .tracking(1.0)
                    .foregroundStyle(CamIDTheme.champagneGold)
                Spacer()
                Button("Xem tất cả") {
                    showPresetBrowser = true
                }
                .font(.caption.bold())
                .foregroundStyle(CamIDTheme.textSecondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(featuredPresets) { preset in
                        Button {
                            onSelectPresetForEditing(preset)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Circle()
                                        .fill(preset.accentColor)
                                        .frame(width: 12, height: 12)
                                    Text(preset.category.rawValue)
                                        .font(.caption2.bold())
                                        .foregroundStyle(CamIDTheme.textSecondary)
                                    Spacer()
                                }
                                Text(preset.name)
                                    .font(.headline)
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                Text(preset.descriptionVN)
                                    .font(.caption2)
                                    .foregroundStyle(CamIDTheme.textSecondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(14)
                            .frame(width: 175, height: 112, alignment: .topLeading)
                            .camIDCard(cornerRadius: 16)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Learning Center (14 Vietnamese Photography Lessons)

    private var learningCenterSection: some View {
        let total = LearningContentData.allLessons.count
        let done = completedLessonIDs.count

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TRUNG TÂM HỌC NHIẾP ẢNH")
                        .font(.caption.bold())
                        .tracking(1.0)
                        .foregroundStyle(CamIDTheme.champagneGold)
                    Text("14 bài học từ cơ bản đến phong cách điện ảnh")
                        .font(.caption)
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
                Spacer()
                Text("\(done)/\(total)")
                    .font(.caption.monospaced().bold())
                    .foregroundStyle(CamIDTheme.champagneGold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(CamIDTheme.surfaceElevated, in: Capsule())
            }

            // Progress bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(CamIDTheme.surfaceGray)
                    Capsule()
                        .fill(CamIDTheme.champagneGold)
                        .frame(width: max(8, geo.size.width * CGFloat(done) / CGFloat(max(1, total))))
                }
            }
            .frame(height: 6)

            VStack(spacing: 10) {
                ForEach(LearningContentData.allLessons) { lesson in
                    let isDone = completedLessonIDs.contains(lesson.id)
                    Button {
                        selectedLesson = lesson
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isDone ? CamIDTheme.champagneGold.opacity(0.22) : CamIDTheme.surfaceGray)
                                    .frame(width: 44, height: 44)
                                Image(systemName: isDone ? "checkmark.circle.fill" : "book.pages.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(isDone ? CamIDTheme.champagneGold : CamIDTheme.pureWhite)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(lesson.numberLabel)
                                        .font(.caption2.bold())
                                        .foregroundStyle(CamIDTheme.champagneGold)
                                    Text("· \(lesson.level) · \(lesson.durationMinutes) phút")
                                        .font(.caption2)
                                        .foregroundStyle(CamIDTheme.textSecondary)
                                }
                                Text(lesson.title)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(CamIDTheme.pureWhite)
                                Text(lesson.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(CamIDTheme.textSecondary)
                                    .lineLimit(1)
                            }

                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(CamIDTheme.textMuted)
                        }
                        .padding(12)
                        .camIDCard(cornerRadius: 16)
                    }
                }
            }
        }
    }

    private func toggleLessonCompletion(_ lessonID: Int) {
        if let existing = progressEntries.first(where: { $0.lessonID == lessonID }) {
            existing.isCompleted.toggle()
            existing.lastOpenedAt = Date()
        } else {
            modelContext.insert(LessonProgressEntry(lessonID: lessonID, isCompleted: true))
        }
        try? modelContext.save()
    }

    private func toggleFavorite(_ presetID: String) {
        if let existing = favoriteEntries.first(where: { $0.presetID == presetID }) {
            modelContext.delete(existing)
        } else {
            modelContext.insert(FavoritePresetEntry(presetID: presetID))
        }
        try? modelContext.save()
    }
}

// MARK: - Lesson Detail View (Screen #14: Chi tiết bài học)

struct LessonDetailView: View {
    let lesson: LearningLesson
    let isCompleted: Bool
    let onToggleComplete: () -> Void
    let onPracticeCamera: () -> Void
    let onPracticeEditor: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.charcoalBlack.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        // Visual Diagram Illustration
                        LessonVisualDiagram(style: lesson.diagramStyle)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(lesson.numberLabel) · \(lesson.level) · \(lesson.durationMinutes) phút")
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.champagneGold)
                            Text(lesson.title)
                                .font(.title2.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                            Text(lesson.subtitle)
                                .font(.subheadline)
                                .foregroundStyle(CamIDTheme.textSecondary)
                        }

                        lessonBlock(title: "GIẢI THÍCH CỐT LÕI", icon: "lightbulb.fill", body: lesson.explanation)

                        lessonBlock(title: "VÍ DỤ THỰC TẾ", icon: "camera.metering.center.weighted", body: lesson.realExample)

                        // Tips
                        VStack(alignment: .leading, spacing: 10) {
                            Label("MẸO SỬ DỤNG THỰC CHIẾN", systemImage: "star.fill")
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.champagneGold)
                            ForEach(lesson.tips, id: \.self) { tip in
                                HStack(alignment: .top, spacing: 8) {
                                    Circle()
                                        .fill(CamIDTheme.champagneGold)
                                        .frame(width: 6, height: 6)
                                        .padding(.top, 6)
                                    Text(tip)
                                        .font(.subheadline)
                                        .foregroundStyle(CamIDTheme.pureWhite.opacity(0.92))
                                }
                            }
                        }
                        .padding(16)
                        .camIDCard()

                        // Practice Exercise
                        VStack(alignment: .leading, spacing: 12) {
                            Label("BÀI TẬP THỰC HÀNH", systemImage: "figure.walk.motion")
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.champagneGold)
                            Text(lesson.practiceExercise)
                                .font(.subheadline)
                                .foregroundStyle(CamIDTheme.pureWhite)

                            HStack(spacing: 10) {
                                Button {
                                    onPracticeCamera()
                                } label: {
                                    Label("Mở Máy ảnh", systemImage: "camera.aperture")
                                        .font(.caption.bold())
                                        .foregroundStyle(CamIDTheme.pureWhite)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(CamIDTheme.surfaceGray, in: RoundedRectangle(cornerRadius: 12))
                                }

                                Button {
                                    onPracticeEditor()
                                } label: {
                                    Label("Mở Chỉnh ảnh", systemImage: "slider.horizontal.3")
                                        .font(.caption.bold())
                                        .foregroundStyle(CamIDTheme.pureWhite)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(CamIDTheme.surfaceGray, in: RoundedRectangle(cornerRadius: 12))
                                }
                            }
                        }
                        .padding(16)
                        .camIDCard()

                        ChampagnePrimaryButton(
                            title: isCompleted ? "Đã hoàn thành bài học (Bấm để bỏ đánh dấu)" : "Đánh dấu hoàn thành bài học",
                            icon: isCompleted ? "checkmark.seal.fill" : "checkmark.circle"
                        ) {
                            onToggleComplete()
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(lesson.numberLabel)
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

    private func lessonBlock(title: String, icon: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.caption.bold())
                .foregroundStyle(CamIDTheme.champagneGold)
            Text(body)
                .font(.subheadline)
                .lineSpacing(4)
                .foregroundStyle(CamIDTheme.pureWhite.opacity(0.92))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .camIDCard()
    }
}

// MARK: - Custom Vector Visual Illustrations for Lessons

struct LessonVisualDiagram: View {
    let style: LessonDiagramStyle

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [CamIDTheme.deepBlack, CamIDTheme.surfaceElevated],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            switch style {
            case .aperture:
                HStack(spacing: 22) {
                    apertureCircle(size: 62, label: "f/1.8", sub: "Xóa phông")
                    apertureCircle(size: 40, label: "f/4.0", sub: "Cân bằng")
                    apertureCircle(size: 20, label: "f/11", sub: "Nét sâu")
                }
            case .exposureTriangle:
                VStack(spacing: 14) {
                    badge("KHẨU ĐỘ (f/)")
                    HStack(spacing: 56) {
                        badge("TỐC ĐỘ (1/s)")
                        badge("ISO")
                    }
                }
            case .ruleOfThirds:
                ZStack {
                    GeometryReader { g in
                        Path { p in
                            for i in 1...2 {
                                let x = g.size.width * CGFloat(i) / 3
                                p.move(to: CGPoint(x: x, y: 14))
                                p.addLine(to: CGPoint(x: x, y: g.size.height - 14))
                                let y = g.size.height * CGFloat(i) / 3
                                p.move(to: CGPoint(x: 24, y: y))
                                p.addLine(to: CGPoint(x: g.size.width - 24, y: y))
                            }
                        }
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)

                        Circle()
                            .fill(CamIDTheme.champagneGold)
                            .frame(width: 14, height: 14)
                            .position(x: g.size.width / 3, y: g.size.height / 3)
                        Circle()
                            .fill(CamIDTheme.champagneGold)
                            .frame(width: 14, height: 14)
                            .position(x: g.size.width * 2 / 3, y: g.size.height / 3)
                    }
                }
            case .whiteBalance:
                VStack(spacing: 10) {
                    LinearGradient(
                        colors: [Color(hex: "3B82F6"), Color.white, Color(hex: "F59E0B")],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(height: 18)
                    .clipShape(Capsule())
                    .padding(.horizontal, 28)

                    HStack {
                        Text("2800K · Lạnh").font(.caption2).foregroundStyle(Color(hex: "93C5FD"))
                        Spacer()
                        Text("5500K · Chuẩn").font(.caption2.bold()).foregroundStyle(CamIDTheme.pureWhite)
                        Spacer()
                        Text("8000K · Ấm").font(.caption2).foregroundStyle(CamIDTheme.champagneGold)
                    }
                    .padding(.horizontal, 28)
                }
            default:
                VStack(spacing: 10) {
                    Image(systemName: iconForStyle(style))
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(CamIDTheme.champagneGold)
                    Text("Minh họa kỹ thuật CamID")
                        .font(.caption.bold())
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
            }
        }
        .frame(height: 148)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(CamIDTheme.champagneGold.opacity(0.32), lineWidth: 1)
        )
    }

    private func apertureCircle(size: CGFloat, label: String, sub: String) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().strokeBorder(CamIDTheme.champagneGold.opacity(0.4), lineWidth: 2).frame(width: 66, height: 66)
                Circle().fill(CamIDTheme.champagneGold.opacity(0.85)).frame(width: size, height: size)
            }
            Text(label).font(.caption.bold()).foregroundStyle(CamIDTheme.pureWhite)
            Text(sub).font(.caption2).foregroundStyle(CamIDTheme.textSecondary)
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption.bold())
            .foregroundStyle(CamIDTheme.deepBlack)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(CamIDTheme.champagneGold, in: Capsule())
    }

    private func iconForStyle(_ style: LessonDiagramStyle) -> String {
        switch style {
        case .overview: return "camera.aperture"
        case .iso: return "sparkles"
        case .shutter: return "timer"
        case .portrait: return "person.crop.rectangle"
        case .landscape: return "mountain.2"
        case .street: return "building.2"
        case .night: return "moon.stars"
        case .naturalLight: return "sun.max"
        case .colorGrading: return "paintpalette"
        case .cinemaStyle: return "film"
        default: return "camera.viewfinder"
        }
    }
}
