import SwiftUI

// MARK: - Live Pose Guides (Khung Gợi Ý Tạo Dáng Trực Tiếp Trên Camera)

enum CameraPoseGuide: String, CaseIterable, Identifiable {
    case none = "Tắt dáng"
    case portrait = "Chân dung"
    case fullBody = "Toàn thân"
    case cafeSit = "Quán cafe"
    case couple = "Cặp đôi"
    case sideProfile = "Góc nghiêng"

    var id: String { rawValue }
}

struct PoseGuideOverlayView: View {
    let pose: CameraPoseGuide

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            if pose != .none {
                ZStack {
                    posePath(w: w, h: h)
                        .stroke(
                            CamIDTheme.champagneGold.opacity(0.62),
                            style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round, dash: [7, 5])
                        )
                        .shadow(color: .black.opacity(0.55), radius: 3)

                    VStack {
                        Spacer()
                        Text("Khung tạo dáng: \(pose.rawValue)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(CamIDTheme.champagneGold)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.55), in: Capsule())
                            .padding(.bottom, 76)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func posePath(w: CGFloat, h: CGFloat) -> Path {
        Path { p in
            switch pose {
            case .none:
                break
            case .portrait:
                // Classic head & shoulders rule-of-thirds portrait silhouette
                let headW = w * 0.28
                let headH = h * 0.21
                p.addEllipse(in: CGRect(x: w * 0.5 - headW / 2, y: h * 0.22, width: headW, height: headH))
                // Eye level line
                p.move(to: CGPoint(x: w * 0.34, y: h * 0.31))
                p.addLine(to: CGPoint(x: w * 0.66, y: h * 0.31))
                // Neck + graceful curved shoulders
                p.move(to: CGPoint(x: w * 0.44, y: h * 0.43))
                p.addLine(to: CGPoint(x: w * 0.43, y: h * 0.49))
                p.addQuadCurve(to: CGPoint(x: w * 0.16, y: h * 0.66), control: CGPoint(x: w * 0.22, y: h * 0.52))
                p.addLine(to: CGPoint(x: w * 0.14, y: h * 0.88))

                p.move(to: CGPoint(x: w * 0.56, y: h * 0.43))
                p.addLine(to: CGPoint(x: w * 0.57, y: h * 0.49))
                p.addQuadCurve(to: CGPoint(x: w * 0.84, y: h * 0.66), control: CGPoint(x: w * 0.78, y: h * 0.52))
                p.addLine(to: CGPoint(x: w * 0.86, y: h * 0.88))

            case .fullBody:
                // Editorial standing pose: head near top 1/5, feet near bottom margin
                let headR = w * 0.085
                p.addEllipse(in: CGRect(x: w * 0.50 - headR, y: h * 0.13, width: headR * 2, height: headR * 2.3))
                // Torso & subtle S-curve hip
                p.move(to: CGPoint(x: w * 0.38, y: h * 0.27))
                p.addLine(to: CGPoint(x: w * 0.62, y: h * 0.27))
                p.addLine(to: CGPoint(x: w * 0.60, y: h * 0.52))
                p.addLine(to: CGPoint(x: w * 0.40, y: h * 0.52))
                p.closeSubpath()
                // Arms
                p.move(to: CGPoint(x: w * 0.38, y: h * 0.28))
                p.addLine(to: CGPoint(x: w * 0.30, y: h * 0.42))
                p.addLine(to: CGPoint(x: w * 0.39, y: h * 0.50))
                p.move(to: CGPoint(x: w * 0.62, y: h * 0.28))
                p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.48))
                // Legs (one slightly forward for taller proportion)
                p.move(to: CGPoint(x: w * 0.44, y: h * 0.52))
                p.addLine(to: CGPoint(x: w * 0.41, y: h * 0.88))
                p.move(to: CGPoint(x: w * 0.56, y: h * 0.52))
                p.addLine(to: CGPoint(x: w * 0.62, y: h * 0.86))
                // Ground horizon reference
                p.move(to: CGPoint(x: w * 0.18, y: h * 0.88))
                p.addLine(to: CGPoint(x: w * 0.82, y: h * 0.88))

            case .cafeSit:
                // Relaxed cafe table sitting pose + cup placement
                p.move(to: CGPoint(x: w * 0.08, y: h * 0.70))
                p.addLine(to: CGPoint(x: w * 0.92, y: h * 0.70))
                // Cup silhouette on table foreground
                p.addRoundedRect(in: CGRect(x: w * 0.68, y: h * 0.62, width: w * 0.10, height: h * 0.08), cornerSize: CGSize(width: 6, height: 6))
                // Person leaning gently
                let hr = w * 0.10
                p.addEllipse(in: CGRect(x: w * 0.44 - hr, y: h * 0.24, width: hr * 2, height: hr * 2.2))
                p.move(to: CGPoint(x: w * 0.26, y: h * 0.70))
                p.addQuadCurve(to: CGPoint(x: w * 0.36, y: h * 0.42), control: CGPoint(x: w * 0.25, y: h * 0.50))
                p.addLine(to: CGPoint(x: w * 0.56, y: h * 0.42))
                p.addQuadCurve(to: CGPoint(x: w * 0.60, y: h * 0.70), control: CGPoint(x: w * 0.64, y: h * 0.54))

            case .couple:
                // Two subjects close together
                let r1 = w * 0.095
                p.addEllipse(in: CGRect(x: w * 0.39 - r1, y: h * 0.23, width: r1 * 2, height: r1 * 2.2))
                p.addEllipse(in: CGRect(x: w * 0.61 - r1 * 0.9, y: h * 0.27, width: r1 * 1.8, height: r1 * 2.0))
                // Left shoulders
                p.move(to: CGPoint(x: w * 0.18, y: h * 0.82))
                p.addQuadCurve(to: CGPoint(x: w * 0.34, y: h * 0.42), control: CGPoint(x: w * 0.18, y: h * 0.48))
                p.addLine(to: CGPoint(x: w * 0.50, y: h * 0.45))
                // Right shoulders
                p.move(to: CGPoint(x: w * 0.82, y: h * 0.82))
                p.addQuadCurve(to: CGPoint(x: w * 0.67, y: h * 0.45), control: CGPoint(x: w * 0.82, y: h * 0.50))
                p.addLine(to: CGPoint(x: w * 0.50, y: h * 0.45))

            case .sideProfile:
                // Cinematic side look-over-shoulder on right vertical third
                let hr = w * 0.115
                p.addEllipse(in: CGRect(x: w * 0.62 - hr, y: h * 0.24, width: hr * 1.9, height: hr * 2.15))
                // Looking direction arrow to left negative space
                p.move(to: CGPoint(x: w * 0.48, y: h * 0.32))
                p.addLine(to: CGPoint(x: w * 0.24, y: h * 0.32))
                p.move(to: CGPoint(x: w * 0.29, y: h * 0.29))
                p.addLine(to: CGPoint(x: w * 0.24, y: h * 0.32))
                p.addLine(to: CGPoint(x: w * 0.29, y: h * 0.35))
                // Curved back & shoulder
                p.move(to: CGPoint(x: w * 0.46, y: h * 0.84))
                p.addQuadCurve(to: CGPoint(x: w * 0.62, y: h * 0.44), control: CGPoint(x: w * 0.48, y: h * 0.54))
                p.addQuadCurve(to: CGPoint(x: w * 0.84, y: h * 0.84), control: CGPoint(x: w * 0.84, y: h * 0.55))
            }
        }
    }
}

// MARK: - 3D Flatlay Top-Down Level Bubble (Chụp đồ ăn / sản phẩm phẳng 90°)

struct Flatlay3DLevelView: View {
    let gravityX: Double
    let gravityY: Double

    private var offsetX: CGFloat { CGFloat(max(-1, min(1, gravityX))) * 46 }
    private var offsetY: CGFloat { CGFloat(max(-1, min(1, -gravityY))) * 46 }
    private var isFlatAligned: Bool { hypot(gravityX, gravityY) < 0.048 }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                // Fixed center target crosshair
                Circle()
                    .strokeBorder(isFlatAligned ? CamIDTheme.champagneGold : Color.white.opacity(0.65), lineWidth: isFlatAligned ? 2.5 : 1.5)
                    .frame(width: 44, height: 44)
                Path { p in
                    p.move(to: CGPoint(x: 22, y: 12))
                    p.addLine(to: CGPoint(x: 22, y: 32))
                    p.move(to: CGPoint(x: 12, y: 22))
                    p.addLine(to: CGPoint(x: 32, y: 22))
                }
                .stroke(isFlatAligned ? CamIDTheme.champagneGold : Color.white.opacity(0.7), lineWidth: 1.4)
                .frame(width: 44, height: 44)

                // Moving gravity bubble
                Circle()
                    .strokeBorder(isFlatAligned ? CamIDTheme.champagneGold : Color.cyan.opacity(0.9), lineWidth: 2.2)
                    .background(Circle().fill((isFlatAligned ? CamIDTheme.champagneGold : Color.cyan).opacity(0.18)))
                    .frame(width: 40, height: 40)
                    .offset(x: offsetX, y: offsetY)
                    .animation(.linear(duration: 0.06), value: offsetX)
            }
            .frame(width: 120, height: 120)

            Text(isFlatAligned ? "90° PHẲNG CHUẨN" : "Cân bằng chụp phẳng")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isFlatAligned ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(isFlatAligned ? CamIDTheme.champagneGold : Color.black.opacity(0.62), in: Capsule())
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 3× Focus Loupe (Kính Lúp Kiểm Tra Nét Căng Khi Lấy Nét Tay / Macro)

struct FocusLoupeOverlayView: View {
    let loupeImage: UIImage?

    var body: some View {
        ZStack {
            if let img = loupeImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 132, height: 132)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(Color.black.opacity(0.6))
                    .frame(width: 132, height: 132)
                    .overlay(ProgressView().tint(CamIDTheme.champagneGold))
            }

            // Center precision reticle
            Path { p in
                p.move(to: CGPoint(x: 66, y: 54))
                p.addLine(to: CGPoint(x: 66, y: 78))
                p.move(to: CGPoint(x: 54, y: 66))
                p.addLine(to: CGPoint(x: 78, y: 66))
            }
            .stroke(CamIDTheme.champagneGold.opacity(0.9), lineWidth: 1.2)
            .frame(width: 132, height: 132)

            Circle()
                .strokeBorder(CamIDTheme.champagneGold, lineWidth: 2.2)
                .frame(width: 132, height: 132)

            VStack {
                Spacer()
                Text("KÍNH LÚP 3×")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(CamIDTheme.deepBlack)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(CamIDTheme.champagneGold, in: Capsule())
                    .offset(y: 6)
            }
            .frame(width: 132, height: 132)
        }
        .shadow(color: .black.opacity(0.65), radius: 10)
        .allowsHitTesting(false)
    }
}

// MARK: - #48 Leica M Rangefinder Framelines (35mm / 50mm / 85mm Preview Inside 24mm Wide View)

enum RangefinderFrameline: String, CaseIterable, Identifiable {
    case off = "Tắt khung Leica"
    case mm35 = "35mm"
    case mm50 = "50mm"
    case mm85 = "85mm"

    var id: String { rawValue }

    /// Relative linear field-of-view scale compared to 24mm main wide lens
    var relativeScale: CGFloat {
        switch self {
        case .off: return 1.0
        case .mm35: return 24.0 / 35.0
        case .mm50: return 24.0 / 50.0
        case .mm85: return 24.0 / 85.0
        }
    }
}

struct LeicaRangefinderOverlayView: View {
    let frameline: RangefinderFrameline

    var body: some View {
        GeometryReader { geo in
            if frameline != .off {
                let w = geo.size.width * frameline.relativeScale
                let h = geo.size.height * frameline.relativeScale
                let ox = (geo.size.width - w) / 2
                let oy = (geo.size.height - h) / 2
                let cornerLen: CGFloat = min(28, min(w, h) * 0.24)

                ZStack {
                    // Authentic Leica M luminous corner bright-lines
                    Path { p in
                        // Top-left
                        p.move(to: CGPoint(x: ox, y: oy + cornerLen))
                        p.addLine(to: CGPoint(x: ox, y: oy))
                        p.addLine(to: CGPoint(x: ox + cornerLen, y: oy))
                        // Top-right
                        p.move(to: CGPoint(x: ox + w - cornerLen, y: oy))
                        p.addLine(to: CGPoint(x: ox + w, y: oy))
                        p.addLine(to: CGPoint(x: ox + w, y: oy + cornerLen))
                        // Bottom-left
                        p.move(to: CGPoint(x: ox, y: oy + h - cornerLen))
                        p.addLine(to: CGPoint(x: ox, y: oy + h))
                        p.addLine(to: CGPoint(x: ox + cornerLen, y: oy + h))
                        // Bottom-right
                        p.move(to: CGPoint(x: ox + w - cornerLen, y: oy + h))
                        p.addLine(to: CGPoint(x: ox + w, y: oy + h))
                        p.addLine(to: CGPoint(x: ox + w, y: oy + h - cornerLen))
                    }
                    .stroke(Color.white.opacity(0.92), style: StrokeStyle(lineWidth: 1.8, lineCap: .square))
                    .shadow(color: CamIDTheme.champagneGold.opacity(0.65), radius: 3)

                    // Focal length luminous tag inside top-left corner
                    Text("LEICA \(frameline.rawValue)")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(CamIDTheme.champagneGold)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.black.opacity(0.6), in: Capsule())
                        .position(x: ox + 42, y: oy - 12)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
