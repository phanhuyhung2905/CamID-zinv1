import SwiftUI
import UIKit

/// Luxury precision lens-barrel zoom dial — strictly bounded frame, never overlaps surrounding HUD controls.
struct ZoomDialView: View {
    let currentZoom: CGFloat
    let minZoom: CGFloat
    let maxZoom: CGFloat
    let quickStops: [CGFloat]
    let onZoomChanged: (CGFloat) -> Void

    @State private var isDialExpanded: Bool = false
    @State private var dragStartZoom: CGFloat? = nil
    @State private var lastHapticBucket: Int = -1
    @State private var collapseWorkItem: DispatchWorkItem? = nil

    private let haptic = UISelectionFeedbackGenerator()

    private var equivalentFocalLengthMM: Int {
        Int((24.0 * currentZoom).rounded())
    }

    private var formattedZoom: String {
        if currentZoom < 0.96 {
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
                expandedPrecisionRuler
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            } else {
                compactLensPillBar
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: isDialExpanded)
    }

    // MARK: - Compact Lens Pill Bar (Tap stop OR drag horizontally to open ruler)

    private var compactLensPillBar: some View {
        HStack(spacing: 6) {
            ForEach(quickStops, id: \.self) { stop in
                let active = isStopActive(stop)
                Button {
                    haptic.selectionChanged()
                    onZoomChanged(stop)
                } label: {
                    Text(active ? formattedZoom : formatStopLabel(stop))
                        .font(.system(size: active ? 11.5 : 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(active ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                        .frame(width: active ? 40 : 32, height: 30)
                        .background(active ? CamIDTheme.champagneGold : Color.white.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            // Explicit toggle button for fine rotary ruler
            Button {
                haptic.selectionChanged()
                isDialExpanded = true
                scheduleCollapse()
            } label: {
                Image(systemName: "slider.horizontal.below.rectangle")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(CamIDTheme.champagneGold)
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.62), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { val in
                    if !isDialExpanded {
                        isDialExpanded = true
                        dragStartZoom = currentZoom
                        haptic.selectionChanged()
                    }
                    applyDrag(translationX: val.translation.width)
                }
                .onEnded { _ in
                    dragStartZoom = nil
                    scheduleCollapse()
                }
        )
    }

    // MARK: - Strictly Bounded Luxury Precision Zoom Ruler (Never overflows or overlaps!)

    private var expandedPrecisionRuler: some View {
        VStack(spacing: 5) {
            // Crisp readout bar above ruler
            HStack(spacing: 10) {
                Text(formattedZoom)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(CamIDTheme.champagneGold)

                Text("\(equivalentFocalLengthMM)mm")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(CamIDTheme.pureWhite.opacity(0.8))

                Button {
                    collapseWorkItem?.cancel()
                    isDialExpanded = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(CamIDTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.76), in: Capsule())
            .overlay(Capsule().strokeBorder(CamIDTheme.champagneGold.opacity(0.35), lineWidth: 0.8))

            // Bounded horizontal precision lens barrel ruler (height strictly 46pt)
            GeometryReader { geo in
                let w = geo.size.width
                let centerX = w / 2.0
                let normPos = normalizedLog(for: currentZoom)
                let totalTicks = 40
                let pixelSpan: CGFloat = w * 1.45

                ZStack {
                    // Sliding ticks
                    ForEach(0...totalTicks, id: \.self) { i in
                        let tNorm = CGFloat(i) / CGFloat(totalTicks)
                        let dx = (tNorm - normPos) * pixelSpan
                        let x = centerX + dx
                        if x >= 12 && x <= w - 12 {
                            let distFade = max(0.12, 1.0 - abs(dx) / (w * 0.5))
                            let isMajor = (i % 8 == 0)
                            let tickZoom = zoomFromLog(tNorm)

                            VStack(spacing: 3) {
                                Capsule()
                                    .fill(isMajor ? CamIDTheme.pureWhite : Color.white.opacity(0.55))
                                    .frame(width: isMajor ? 1.8 : 1.0, height: isMajor ? 16 : 9)

                                if isMajor {
                                    Text(formatStopLabel(tickZoom))
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(abs(dx) < 12 ? CamIDTheme.champagneGold : CamIDTheme.textSecondary)
                                } else {
                                    Color.clear.frame(height: 11)
                                }
                            }
                            .opacity(distFade)
                            .position(x: x, y: 26)
                        }
                    }

                    // Fixed Center Champagne Gold Pointer
                    VStack(spacing: 1) {
                        Image(systemName: "arrowtriangle.down.fill")
                            .font(.system(size: 7))
                            .foregroundStyle(CamIDTheme.champagneGold)
                        Capsule()
                            .fill(CamIDTheme.champagneGold)
                            .frame(width: 2.2, height: 22)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 2)
                    .position(x: centerX, y: 23)
                }
                .frame(width: w, height: 46)
                .background(Color.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(CamIDTheme.champagneGold.opacity(0.32), lineWidth: 0.9)
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            collapseWorkItem?.cancel()
                            if dragStartZoom == nil { dragStartZoom = currentZoom }
                            applyDrag(translationX: val.translation.width)
                        }
                        .onEnded { _ in
                            dragStartZoom = nil
                            scheduleCollapse()
                        }
                )
            }
            .frame(height: 46)
            .padding(.horizontal, 12)
        }
    }

    // MARK: - Logarithmic Zoom Math

    private func normalizedLog(for zoom: CGFloat) -> CGFloat {
        let minL = log(max(0.5, minZoom))
        let maxL = log(max(minZoom + 0.1, maxZoom))
        let curL = log(max(minZoom, min(maxZoom, zoom)))
        return (curL - minL) / max(0.0001, (maxL - minL))
    }

    private func zoomFromLog(_ norm: CGFloat) -> CGFloat {
        let c = max(0.0, min(1.0, norm))
        let minL = log(max(0.5, minZoom))
        let maxL = log(max(minZoom + 0.1, maxZoom))
        return exp(minL + c * (maxL - minL))
    }

    private func applyDrag(translationX: CGFloat) {
        let base = dragStartZoom ?? currentZoom
        let baseNorm = normalizedLog(for: base)
        let newNorm = max(0.0, min(1.0, baseNorm - translationX / 260.0))
        let newZoom = zoomFromLog(newNorm)

        let bucket = Int((newNorm * 30.0).rounded())
        if bucket != lastHapticBucket {
            lastHapticBucket = bucket
            haptic.selectionChanged()
        }
        onZoomChanged(newZoom)
    }

    private func scheduleCollapse() {
        collapseWorkItem?.cancel()
        let item = DispatchWorkItem { isDialExpanded = false }
        collapseWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: item)
    }

    private func isStopActive(_ stop: CGFloat) -> Bool {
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
