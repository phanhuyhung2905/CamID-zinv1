import Foundation
import AVFoundation
import MediaPlayer
import UIKit

/// Listens to hardware Volume Up / Volume Down button presses cleanly so the user can trigger the camera shutter one-handed (especially in landscape!).
@MainActor
final class VolumeShutterService: NSObject, ObservableObject {
    var onVolumeShutter: (() -> Void)?

    private var observation: NSKeyValueObservation?
    private var lastTriggerDate: Date = .distantPast
    private var isActive: Bool = false
    private var hiddenVolumeView: MPVolumeView?
    private var baselineVolume: Float = 0.5

    func start() {
        guard !isActive else { return }
        isActive = true

        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setActive(true)
        } catch {}

        baselineVolume = min(0.88, max(0.12, audioSession.outputVolume))
        installHiddenVolumeView()

        observation = audioSession.observe(\.outputVolume, options: [.new, .old]) { [weak self] _, change in
            guard let newVal = change.newValue, let oldVal = change.oldValue, abs(newVal - oldVal) > 0.005 else { return }
            Task { @MainActor [weak self] in
                guard let self, self.isActive else { return }
                let now = Date()
                if now.timeIntervalSince(self.lastTriggerDate) > 0.55 {
                    self.lastTriggerDate = now
                    self.onVolumeShutter?()
                    self.restoreVolumeQuietly()
                }
            }
        }
    }

    func stop() {
        isActive = false
        observation?.invalidate()
        observation = nil
        hiddenVolumeView?.removeFromSuperview()
        hiddenVolumeView = nil
    }

    private func installHiddenVolumeView() {
        guard hiddenVolumeView == nil,
              let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first else { return }
        let vol = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        vol.alpha = 0.01
        window.addSubview(vol)
        hiddenVolumeView = vol
    }

    private func restoreVolumeQuietly() {
        guard let slider = hiddenVolumeView?.subviews.compactMap({ $0 as? UISlider }).first else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            slider.value = self.baselineVolume
        }
    }
}
