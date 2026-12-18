import SwiftUI

// MARK: - Brand Avatar View (from taoanhdep_logo_block_13399.jpeg)

struct BrandAvatarView: View {
    var size: CGFloat = 44
    var showGoldRing: Bool = true

    var body: some View {
        Image("BrandAvatar")
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: showGoldRing
                                ? [CamIDTheme.champagneGold, CamIDTheme.champagneDark.opacity(0.6)]
                                : [Color.white.opacity(0.25), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: showGoldRing ? 1.4 : 0.8
                    )
            )
    }
}

// MARK: - Champagne Primary Button

struct ChampagnePrimaryButton: View {
    let title: String
    var icon: String? = nil
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(CamIDTheme.deepBlack)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .padding(.horizontal, 18)
            .background(
                LinearGradient(
                    colors: isDisabled
                        ? [CamIDTheme.surfaceGray, CamIDTheme.surfaceGray]
                        : [CamIDTheme.champagneGold, CamIDTheme.champagneDark],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.55 : 1.0)
    }
}

// MARK: - Parameter Slider Row

struct ParameterSliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var defaultValue: Double = 0.0
    var unitSuffix: String = ""
    var displayMultiplier: Double = 100.0
    var onEditingChanged: (() -> Void)? = nil

    private var formattedValue: String {
        let shown = value * displayMultiplier
        if abs(shown) < 0.5 { return "0\(unitSuffix)" }
        let sign = shown > 0 ? "+" : ""
        return "\(sign)\(Int(shown.rounded()))\(unitSuffix)"
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(CamIDTheme.pureWhite)
                Spacer()
                Button {
                    value = defaultValue
                    onEditingChanged?()
                } label: {
                    Text(formattedValue)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(abs(value - defaultValue) > 0.005 ? CamIDTheme.champagneGold : CamIDTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            Slider(value: $value, in: range) { editing in
                if !editing {
                    onEditingChanged?()
                }
            }
            .tint(CamIDTheme.champagneGold)
        }
    }
}

// MARK: - Interactive Before / After Drag Comparison View

struct BeforeAfterSplitView: View {
    let originalImage: UIImage
    let editedImage: UIImage
    @State private var splitRatio: CGFloat = 0.5

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let dividerX = w * splitRatio

            ZStack {
                Image(uiImage: editedImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geo.size.width, height: geo.size.height)

                Image(uiImage: originalImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .mask(
                        HStack(spacing: 0) {
                            Rectangle().frame(width: dividerX)
                            Spacer(minLength: 0)
                        }
                    )

                // Labels
                VStack {
                    HStack {
                        Text("Ảnh gốc")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CamIDTheme.pureWhite)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.65), in: Capsule())

                        Spacer()

                        Text("Đã chỉnh")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CamIDTheme.deepBlack)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(CamIDTheme.champagneGold, in: Capsule())
                    }
                    .padding(12)
                    Spacer()
                }

                // Vertical Divider + Handle
                ZStack {
                    Rectangle()
                        .fill(CamIDTheme.champagneGold)
                        .frame(width: 2)

                    Circle()
                        .fill(CamIDTheme.deepBlack)
                        .frame(width: 34, height: 34)
                        .overlay(Circle().strokeBorder(CamIDTheme.champagneGold, lineWidth: 2))
                        .overlay(
                            Image(systemName: "arrow.left.and.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(CamIDTheme.champagneGold)
                        )
                }
                .position(x: dividerX, y: geo.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        splitRatio = min(max(val.location.x / w, 0.04), 0.96)
                    }
            )
        }
    }
}

// MARK: - Zoomable Image Preview

struct ZoomableImageView: View {
    let image: UIImage
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .scaleEffect(scale)
            .offset(offset)
            .gesture(
                MagnificationGesture()
                    .onChanged { val in
                        scale = min(max(lastScale * val, 1.0), 4.5)
                    }
                    .onEnded { _ in
                        if scale <= 1.02 {
                            withAnimation(.spring(response: 0.28)) {
                                scale = 1.0
                                lastScale = 1.0
                                offset = .zero
                                lastOffset = .zero
                            }
                        } else {
                            lastScale = scale
                        }
                    }
            )
            .simultaneousGesture(
                DragGesture()
                    .onChanged { val in
                        guard scale > 1.05 else { return }
                        offset = CGSize(
                            width: lastOffset.width + val.translation.width,
                            height: lastOffset.height + val.translation.height
                        )
                    }
                    .onEnded { _ in
                        lastOffset = offset
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.spring(response: 0.3)) {
                    if scale > 1.2 {
                        scale = 1.0
                        lastScale = 1.0
                        offset = .zero
                        lastOffset = .zero
                    } else {
                        scale = 2.2
                        lastScale = 2.2
                    }
                }
            }
    }
}

// MARK: - Interactive 5-Point Tone Curve Canvas

struct InteractiveCurveCanvas: View {
    @Binding var curve: ToneCurvePoints
    let lineColor: Color
    var onCommit: (() -> Void)? = nil

    @State private var activePointIndex: Int? = nil
    private let xPositions: [CGFloat] = [0.0, 0.25, 0.50, 0.75, 1.0]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pts = curve.values.enumerated().map { idx, yVal in
                CGPoint(x: xPositions[idx] * w, y: (1.0 - CGFloat(yVal)) * h)
            }

            ZStack {
                // Grid 4x4
                Path { path in
                    for i in 1..<4 {
                        let gx = w * CGFloat(i) / 4.0
                        path.move(to: CGPoint(x: gx, y: 0))
                        path.addLine(to: CGPoint(x: gx, y: h))
                        let gy = h * CGFloat(i) / 4.0
                        path.move(to: CGPoint(x: 0, y: gy))
                        path.addLine(to: CGPoint(x: w, y: gy))
                    }
                }
                .stroke(Color.white.opacity(0.08), lineWidth: 0.8)

                // Identity diagonal reference
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h))
                    path.addLine(to: CGPoint(x: w, y: 0))
                }
                .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                // Smooth Curve Path
                Path { path in
                    guard let first = pts.first else { return }
                    path.move(to: first)
                    for i in 1..<pts.count {
                        let prev = pts[i - 1]
                        let curr = pts[i]
                        let midX = (prev.x + curr.x) / 2
                        path.addCurve(
                            to: curr,
                            control1: CGPoint(x: midX, y: prev.y),
                            control2: CGPoint(x: midX, y: curr.y)
                        )
                    }
                }
                .stroke(lineColor, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))

                // Draggable Control Nodes
                ForEach(0..<5, id: \.self) { idx in
                    Circle()
                        .fill(activePointIndex == idx ? lineColor : CamIDTheme.deepBlack)
                        .frame(width: activePointIndex == idx ? 18 : 14, height: activePointIndex == idx ? 18 : 14)
                        .overlay(Circle().strokeBorder(lineColor, lineWidth: 2))
                        .position(pts[idx])
                }
            }
            .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        if activePointIndex == nil {
                            // Select nearest X node
                            var best = 0
                            var bestDist = CGFloat.greatestFiniteMagnitude
                            for (idx, xp) in xPositions.enumerated() {
                                let d = abs(val.location.x - xp * w)
                                if d < bestDist {
                                    bestDist = d
                                    best = idx
                                }
                            }
                            activePointIndex = best
                        }
                        if let idx = activePointIndex {
                            let newY = Double(1.0 - min(max(val.location.y / h, 0.0), 1.0))
                            var vals = curve.values
                            vals[idx] = newY
                            curve.values = vals
                        }
                    }
                    .onEnded { _ in
                        activePointIndex = nil
                        onCommit?()
                    }
            )
        }
        .frame(height: 190)
    }
}

// MARK: - Real RGB Histogram View

struct RealHistogramView: View {
    let histogram: RGBHistogramData

    var body: some View {
        GeometryReader { geo in
            ZStack {
                histogramShape(bins: histogram.luminance, size: geo.size)
                    .fill(Color.white.opacity(0.18))
                histogramShape(bins: histogram.red, size: geo.size)
                    .fill(Color.red.opacity(0.35))
                histogramShape(bins: histogram.green, size: geo.size)
                    .fill(Color.green.opacity(0.32))
                histogramShape(bins: histogram.blue, size: geo.size)
                    .fill(Color.blue.opacity(0.35))
            }
        }
        .frame(height: 105)
        .padding(10)
        .background(CamIDTheme.deepBlack, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
    }

    private func histogramShape(bins: [Double], size: CGSize) -> Path {
        Path { path in
            guard bins.count > 1 else { return }
            let stepX = size.width / CGFloat(bins.count - 1)
            path.move(to: CGPoint(x: 0, y: size.height))
            for (i, val) in bins.enumerated() {
                let x = CGFloat(i) * stepX
                let y = size.height * (1.0 - CGFloat(min(max(val, 0), 1)))
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
        }
    }
}
