import SwiftUI

struct CompositionGuidesState: Equatable {
    var ruleOfThirds: Bool = true
    var horizon: Bool = true
    var diagonals: Bool = false
    var goldenRatio: Bool = false
    var centerFrame: Bool = false
    var leadingLines: Bool = false
}

struct CompositionOverlayView: View {
    let state: CompositionGuidesState
    let rollRadians: Double

    private let guideColor = Color.white.opacity(0.45)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                // 1. Quy tắc 1/3
                if state.ruleOfThirds {
                    Path { p in
                        for i in 1...2 {
                            let x = w * CGFloat(i) / 3.0
                            p.move(to: CGPoint(x: x, y: 0))
                            p.addLine(to: CGPoint(x: x, y: h))
                            let y = h * CGFloat(i) / 3.0
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: w, y: y))
                        }
                    }
                    .stroke(guideColor, lineWidth: 0.75)
                }

                // 2. Đường chéo
                if state.diagonals {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: 0))
                        p.addLine(to: CGPoint(x: w, y: h))
                        p.move(to: CGPoint(x: w, y: 0))
                        p.addLine(to: CGPoint(x: 0, y: h))
                    }
                    .stroke(CamIDTheme.champagneGold.opacity(0.42), style: StrokeStyle(lineWidth: 0.85, dash: [5, 5]))
                }

                // 3. Tỷ lệ vàng (Phi Grid 0.382 / 0.618)
                if state.goldenRatio {
                    let a: CGFloat = 0.382
                    let b: CGFloat = 0.618
                    Path { p in
                        p.move(to: CGPoint(x: w * a, y: 0))
                        p.addLine(to: CGPoint(x: w * a, y: h))
                        p.move(to: CGPoint(x: w * b, y: 0))
                        p.addLine(to: CGPoint(x: w * b, y: h))
                        p.move(to: CGPoint(x: 0, y: h * a))
                        p.addLine(to: CGPoint(x: w, y: h * a))
                        p.move(to: CGPoint(x: 0, y: h * b))
                        p.addLine(to: CGPoint(x: w, y: h * b))
                    }
                    .stroke(CamIDTheme.champagneGold.opacity(0.60), lineWidth: 0.9)
                }

                // 4. Khung hình trung tâm
                if state.centerFrame {
                    let insetW = w * 0.22
                    let insetH = h * 0.24
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(guideColor, style: StrokeStyle(lineWidth: 1.0, dash: [6, 4]))
                        .frame(width: w - insetW * 2, height: h - insetH * 2)
                        .position(x: w / 2, y: h / 2)

                    // Center crosshair
                    Path { p in
                        p.move(to: CGPoint(x: w / 2 - 10, y: h / 2))
                        p.addLine(to: CGPoint(x: w / 2 + 10, y: h / 2))
                        p.move(to: CGPoint(x: w / 2, y: h / 2 - 10))
                        p.addLine(to: CGPoint(x: w / 2, y: h / 2 + 10))
                    }
                    .stroke(CamIDTheme.champagneGold.opacity(0.85), lineWidth: 1.2)
                }

                // 5. Đường dẫn thị giác (Perspective converging lines toward focal point)
                if state.leadingLines {
                    let vanish = CGPoint(x: w / 2, y: h * 0.42)
                    Path { p in
                        for sx in [0.0, w * 0.25, w * 0.75, w] {
                            p.move(to: CGPoint(x: sx, y: h))
                            p.addLine(to: vanish)
                        }
                        p.move(to: CGPoint(x: 0, y: h * 0.42))
                        p.addLine(to: CGPoint(x: w, y: h * 0.42))
                    }
                    .stroke(Color.cyan.opacity(0.45), style: StrokeStyle(lineWidth: 0.9, dash: [4, 4]))
                }

                // 6. Đường chân trời (Live CoreMotion Horizon Level)
                if state.horizon {
                    let isLevel = abs(rollRadians) < 0.035
                    let horizonColor = isLevel ? CamIDTheme.champagneGold : Color.white.opacity(0.75)

                    ZStack {
                        // Fixed left/right reference ticks
                        HStack(spacing: 110) {
                            Rectangle().fill(Color.white.opacity(0.55)).frame(width: 18, height: 1.2)
                            Rectangle().fill(Color.white.opacity(0.55)).frame(width: 18, height: 1.2)
                        }
                        // Rotating live level bar
                        Rectangle()
                            .fill(horizonColor)
                            .frame(width: 96, height: isLevel ? 2.2 : 1.4)
                            .rotationEffect(.radians(-rollRadians))
                            .animation(.linear(duration: 0.08), value: rollRadians)
                    }
                    .position(x: w / 2, y: h / 2)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
