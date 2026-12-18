import SwiftUI

struct CropTransformView: View {
    @ObservedObject var vm: PhotoEditorViewModel

    var body: some View {
        VStack(spacing: 14) {
            // Aspect Ratio Picker (1:1, 4:5, 3:4, 16:9, Tự do)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CropAspectRatio.allCases) { ratio in
                        let selected = (vm.recipe.transform.aspectRatio == ratio)
                        Button {
                            applyAspectRatio(ratio)
                        } label: {
                            Text(ratio.rawValue)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(selected ? CamIDTheme.deepBlack : CamIDTheme.pureWhite)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(selected ? CamIDTheme.champagneGold : CamIDTheme.surfaceGray, in: Capsule())
                        }
                    }
                }
                .padding(.horizontal, 14)
            }

            // Quick Rotate & Flip Actions
            HStack(spacing: 10) {
                transformButton(icon: "rotate.left", title: "Xoay trái") {
                    vm.pushUndoCheckpoint()
                    vm.recipe.transform.quarterTurns = (vm.recipe.transform.quarterTurns + 3) % 4
                    vm.commitCurrentState()
                    vm.scheduleRender(immediate: true)
                }

                transformButton(icon: "rotate.right", title: "Xoay phải") {
                    vm.pushUndoCheckpoint()
                    vm.recipe.transform.quarterTurns = (vm.recipe.transform.quarterTurns + 1) % 4
                    vm.commitCurrentState()
                    vm.scheduleRender(immediate: true)
                }

                transformButton(icon: "arrow.left.and.right.righttriangle.left.righttriangle.right", title: "Lật ngang") {
                    vm.pushUndoCheckpoint()
                    vm.recipe.transform.flipHorizontal.toggle()
                    vm.commitCurrentState()
                    vm.scheduleRender(immediate: true)
                }

                transformButton(icon: "arrow.up.and.down.righttriangle.up.righttriangle.down", title: "Lật dọc") {
                    vm.pushUndoCheckpoint()
                    vm.recipe.transform.flipVertical.toggle()
                    vm.commitCurrentState()
                    vm.scheduleRender(immediate: true)
                }
            }
            .padding(.horizontal, 14)

            // Straighten Slider & Crop Margin
            VStack(spacing: 10) {
                ParameterSliderRow(
                    title: "Căn thẳng góc nghiêng",
                    value: $vm.recipe.transform.straightenDegrees,
                    range: -25...25,
                    defaultValue: 0,
                    unitSuffix: "°",
                    displayMultiplier: 1.0
                ) {
                    vm.commitCurrentState()
                    vm.scheduleRender(immediate: true)
                }
                .onChange(of: vm.recipe.transform.straightenDegrees) { _, _ in
                    vm.scheduleRender()
                }

                if vm.recipe.transform.aspectRatio == .free {
                    ParameterSliderRow(
                        title: "Thu gọn khung cắt tự do",
                        value: Binding(
                            get: { 1.0 - vm.recipe.transform.normalizedRectW },
                            set: { inset in
                                let margin = max(0.0, min(0.42, inset / 2.0))
                                vm.recipe.transform.normalizedRect = CGRect(
                                    x: margin,
                                    y: margin,
                                    width: 1.0 - margin * 2.0,
                                    height: 1.0 - margin * 2.0
                                )
                                vm.scheduleRender()
                            }
                        ),
                        range: 0.0...0.6,
                        defaultValue: 0.0,
                        unitSuffix: "%",
                        displayMultiplier: 100.0
                    ) { vm.commitCurrentState() }
                }

                Button("Đặt lại cắt & xoay") {
                    vm.pushUndoCheckpoint()
                    vm.recipe.transform = .identity
                    vm.commitCurrentState()
                    vm.scheduleRender(immediate: true)
                }
                .font(.caption.bold())
                .foregroundStyle(CamIDTheme.champagneGold)
            }
            .padding(12)
            .camIDCard(cornerRadius: 14)
            .padding(.horizontal, 14)
        }
    }

    private func transformButton(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(CamIDTheme.pureWhite)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .camIDCard(cornerRadius: 12, fill: CamIDTheme.surfaceGray)
        }
    }

    private func applyAspectRatio(_ aspect: CropAspectRatio) {
        vm.pushUndoCheckpoint()
        vm.recipe.transform.aspectRatio = aspect

        guard let targetRatio = aspect.ratio,
              let src = vm.previewSourceImage else {
            vm.recipe.transform.normalizedRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            vm.commitCurrentState()
            vm.scheduleRender(immediate: true)
            return
        }

        let swapped = (vm.recipe.transform.quarterTurns % 2 != 0)
        let imgW = swapped ? src.size.height : src.size.width
        let imgH = swapped ? src.size.width : src.size.height
        let currentRatio = imgW / max(1, imgH)

        if currentRatio > targetRatio {
            let newNormW = targetRatio / currentRatio
            vm.recipe.transform.normalizedRect = CGRect(
                x: (1.0 - newNormW) / 2.0,
                y: 0,
                width: newNormW,
                height: 1.0
            )
        } else {
            let newNormH = currentRatio / targetRatio
            vm.recipe.transform.normalizedRect = CGRect(
                x: 0,
                y: (1.0 - newNormH) / 2.0,
                width: 1.0,
                height: newNormH
            )
        }

        vm.commitCurrentState()
        vm.scheduleRender(immediate: true)
    }
}
