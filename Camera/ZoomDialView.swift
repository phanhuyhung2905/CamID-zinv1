import SwiftUI
import UIKit

/// Authentic iPhone Camera-style rotary arc zoom dial with logarithmic precision tick marks,
/// focal length equivalent (mm), and haptic detents at key optical stops.
struct ZoomDialView: View {
    let currentZoom: CGFloat
    let minZoom: CGFloat
    let maxZoom: CGFloat
    let quickStops: [CGFloat]
    let onZoomChanged: (CGFloat) -> Void

    @State private var isDialExpanded: Bool = false
    @State private var dragStartZoom: CGFloat? = nil
    @State private var lastHapticStop: Int = -1
    @State private var autoCollapseWorkItem: DispatchWorkItem? = nil

    private let selectionHaptic = UISelectionFeedbackGenerator()

    private var equivalentFocalLengthMM: Int {
        Int((24.0 * currentZoom).rounded())
    }

    private var formattedZoom: String {
        if currentZoom < 1.0 {
            return String(format: "%.1f×", currentZoom)
        } else if abs(currentZoom - currentZoom.rounded()) < 0.05 {
            return "\(Int(currentZoom.rounded()))×"
        } else {
            return String(format: "%.1f×", currentZoom)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            if isDialExpanded {
                rotaryArcWheel
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                compactLensStrip
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isDialExpanded)
    }

    // MARK: - Compact Lens Pills (Tap stop OR drag horizontally to open Rotary Wheel)

    private var compactLensStrip: some View {
        HStack(spacing: 6) {
            ForEach(quickStops, id: \.self) { stop in
                let isNear = isStopActive(stop)
                Button {
                    selectionHaptic.selectionChanged()
                    onZoomChanged(stop)
                } label: {
                    Text(isNear ? formattedZoom : formatStopLabel(stop))
                        .font(.system(size: isNear ? 12 : 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(isNear ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                        .frame(minWidth: isNear ? 42 : 34, minHeight: 32)
                        .background(isNear ? CamIDTheme.champagneGold : Color.black.opacity(0.60), in: Circle())
                        .overlay(
                            Circle()
                                .strokeBorder(isNear ? CamIDTheme.champagneGold : Color.white.opacity(0.22), lineWidth: 0.9)
                        )
                }
            }

            // Button to open the rotary zoom wheel explicitly
            Button {
                selectionHaptic.selectionChanged()
                isDialExpanded = true
                scheduleAutoCollapse()
            } label: {
                Image(systemName: "dial.low.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(CamIDTheme.champagneGold)
                    .frame(width: 32, height: 32)
                    .background(Color.black.opacity(0.65), in: Circle())
                    .overlay(Circle().strokeBorder(CamIDTheme.champagneGold.opacity(0.45), lineWidth: 0.9))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.42), in: Capsule())
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { val in
                    if !isDialExpanded {
                        isDialExpanded = true
                        dragStartZoom = currentZoom
                        selectionHaptic.selectionChanged()
                    }
                    applyHorizontalDrag(translationX: val.translation.width)
                }
                .onEnded { _ in
                    dragStartZoom = nil
                    scheduleAutoCollapse()
                }
        )
    }

    // MARK: - Expanded Curved Rotary Zoom Wheel

    private var rotaryArcWheel: some View {
        VStack(spacing: 4) {
            // Readout badge: exact zoom + mm equivalent + close button
            HStack(spacing: 10) {
                Text(formattedZoom)
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(CamIDTheme.champagneGold)
                Text("\(equivalentFocalLengthMM)mm")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(CamIDTheme.textSecondary)
                Button {
                    isDialExpanded = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.76), in: Capsule())

            // Curved Rotary Tick Dial
            GeometryReader { geo in
                let width = geo.size.width
                let height = geo.size.height
                let centerX = width / 2
                let radius: CGFloat = width * 0.95
                let arcCenterY = radius + 12

                // Logarithmic normalized position 0...1
                let normPos = normalizedLogPosition(for: currentZoom)
                let totalTicks = 48

                ZStack {
                    // Translucent curved dark glass base
                    Path { p in
                        p.addArc(
                            center: CGPoint(x: centerX, y: arcCenterY),
                            radius: radius + 8,
                            startAngle: .degrees(-120),
                            endAngle: .degrees(-60),
                            clockwise: false
                        )
                    }
                    .stroke(Color.black.opacity(0.72), style: StrokeStyle(lineWidth: 52, lineCap: .round))

                    // Rotating Tick Marks along the arc
                    ForEach(0...totalTicks, id: \.self) { i in
                        let tickNorm = CGFloat(i) / CGFloat(totalTicks)
                        let delta = tickNorm - normPos
                        let angleDeg = Double(delta * 84.0) // spread visible ticks along the curved arc
                        if abs(angleDeg) <= 32 {
                            let isMajor = (i % 6 == 0)
                            let tickZoom = zoomForNormalizedLogPosition(tickNorm)
                            let rad = (angleDeg - 90.0) * .pi / 180.0
                            let outerR = radius + (isMajor ? 11 : 6)
                            let innerR = radius - (isMajor ? 7 : 3)
                            let p1 = CGPoint(x: centerX + cos(rad) * innerR, y: arcCenterY + sin(rad) * innerR)
                            let p2 = CGPoint(x: centerX + cos(rad) * outerR, y: arcCenterY + sin(rad) * outerR)

                            Path { path in
                                path.move(to: p1)
                                path.addLine(to: p2)
                            }
                            .stroke(
                                isMajor ? CamIDTheme.pureWhite : Color.white.opacity(0.45),
                                lineWidth: isMajor ? 1.8 : 1.0
                            )

                            if isMajor && abs(angleDeg) <= 26 {
                                let labelR = radius - 18
                                let lp = CGPoint(x: centerX + cos(rad) * labelR, y: arcCenterY + sin(rad) * labelR)
                                Text(formatStopLabel(tickZoom))
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(abs(delta) < 0.03 ? CamIDTheme.champagneGold : CamIDTheme.textSecondary)
                                    .position(lp)
                            }
                        }
                    }

                    // Center Gold Fixed Indicator Needle
                    VStack(spacing: 0) {
                        Capsule()
                            .fill(CamIDTheme.champagneGold)
                            .frame(width: 2.5, height: 22)
                        Spacer()
                    }
                    .frame(height: height)
                    .padding(.top, 2)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            autoCollapseWorkItem?.cancel()
                            if dragStartZoom == nil {
                                dragStartZoom = currentZoom
                            }
                            applyHorizontalDrag(translationX: val.translation.width)
                        }
                        .onEnded { _ in
                            dragStartZoom = nil
                            scheduleAutoCollapse()
                        }
                )
            }
            .frame(height: 66)
        }
    }

    // MARK: - Logarithmic Zoom Mapping

    private func normalizedLogPosition(for zoom: CGFloat) -> CGFloat {
        let minL = log(max(0.5, minZoom))
        let maxL = log(max(minZoom + 0.1, maxZoom))
        let curL = log(max(minZoom, min(maxZoom, zoom)))
        return (curL - minL) / max(0.0001, (maxL - minL))
    }

    private func zoomForNormalizedLogPosition(_ norm: CGFloat) -> CGFloat {
        let clamped = max(0.0, min(1.0, norm))
        let minL = log(max(0.5, minZoom))
        let maxL = log(max(minZoom + 0.1, maxZoom))
        return exp(minL + clamped * (maxL - minL))
    }

    private func applyHorizontalDrag(translationX: CGFloat) {
        let start = dragStartZoom ?? currentZoom
        let startNorm = normalizedLogPosition(for: start)
        // Swiping left increases zoom (like turning a physical lens ring right-to-left on iPhone)
        let deltaNorm = -translationX / 260.0
        let newNorm = max(0.0, min(1.0, startNorm + deltaNorm))
        let newZoom = zoomForNormalizedLogPosition(newNorm)

        // Haptic tick on every ~10% zoom step or optical stop
        let bucket = Int((newNorm * 32.0).rounded())
        if bucket != lastHapticStop {
            lastHapticStop = bucket
            selectionHaptic.selectionChanged()
        }
        onZoomChanged(newZoom)
    }

    private func scheduleAutoCollapse() {
        autoCollapseWorkItem?.cancel()
        let item = DispatchWorkItem {
            isDialExpanded = false
        }
        autoCollapseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: item)
    }

    private func isStopActive(_ stop: CGFloat) -> Bool {
        // Find closest quickStop to currentZoom
        guard let closest = quickStops.min(by: { abs($0 - currentZoom) < abs($1 - currentZoom) }) else {
            return false
        }
        return closest == stop
    }

    private func formatStopLabel(_ val: CGFloat) -> String {
        if val < 0.95 {
            return String(format: ".%d", Int((val * 10).rounded()))
        } else if abs(val - val.rounded()) < 0.08 {
            return "\(Int(val.rounded()))×"
        } else {
            return String(format: "%.1f", val)
        }
    }
}
