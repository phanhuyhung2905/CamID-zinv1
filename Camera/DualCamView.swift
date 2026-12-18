import SwiftUI
import AVFoundation
import CoreImage

private final class DualCamFrameBridge: @unchecked Sendable {
    let lock = NSLock()
    var backImage: UIImage? = nil
    var frontImage: UIImage? = nil
    var frameCounter: Int = 0
}

@MainActor
final class DualCamSessionController: NSObject, ObservableObject {
    @Published private(set) var isSupported: Bool = AVCaptureMultiCamSession.isMultiCamSupported
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var statusMessage: String? = nil
    @Published private(set) var backFrame: UIImage? = nil
    @Published private(set) var frontFrame: UIImage? = nil
    @Published var isSwapped: Bool = false

    private var multiSession: AVCaptureMultiCamSession?
    private let sessionQueue = DispatchQueue(label: "com.camid.dualcam.session")
    private let frameQueue = DispatchQueue(label: "com.camid.dualcam.frames", qos: .userInitiated)
    private let backOutput = AVCaptureVideoDataOutput()
    private let frontOutput = AVCaptureVideoDataOutput()
    private nonisolated let bridge = DualCamFrameBridge()

    func start() {
        guard isSupported else {
            statusMessage = "Thiết bị iPhone này không hỗ trợ mở đồng thời 2 camera (cần iPhone XS/11 trở lên)."
            return
        }
        let bOut = backOutput
        let fOut = frontOutput
        let fQueue = frameQueue

        sessionQueue.async { [weak self] in
            guard let self else { return }
            let session = AVCaptureMultiCamSession()
            session.beginConfiguration()

            guard let backDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let frontDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
                  let backInput = try? AVCaptureDeviceInput(device: backDevice),
                  let frontInput = try? AVCaptureDeviceInput(device: frontDevice),
                  session.canAddInput(backInput),
                  session.canAddInput(frontInput) else {
                session.commitConfiguration()
                Task { @MainActor [weak self] in
                    self?.statusMessage = "Không thể khởi động đồng thời camera trước và sau."
                }
                return
            }

            session.addInputWithNoConnections(backInput)
            session.addInputWithNoConnections(frontInput)

            bOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            bOut.alwaysDiscardsLateVideoFrames = true
            bOut.setSampleBufferDelegate(self, queue: fQueue)

            fOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            fOut.alwaysDiscardsLateVideoFrames = true
            fOut.setSampleBufferDelegate(self, queue: fQueue)

            if session.canAddOutput(bOut) { session.addOutputWithNoConnections(bOut) }
            if session.canAddOutput(fOut) { session.addOutputWithNoConnections(fOut) }

            if let backPort = backInput.ports(for: .video, sourceDeviceType: backDevice.deviceType, sourceDevicePosition: .back).first {
                let conn = AVCaptureConnection(inputPorts: [backPort], output: bOut)
                if session.canAddConnection(conn) { session.addConnection(conn) }
            }
            if let frontPort = frontInput.ports(for: .video, sourceDeviceType: frontDevice.deviceType, sourceDevicePosition: .front).first {
                let conn = AVCaptureConnection(inputPorts: [frontPort], output: fOut)
                if session.canAddConnection(conn) { session.addConnection(conn) }
            }

            session.commitConfiguration()
            session.startRunning()

            Task { @MainActor [weak self] in
                self?.multiSession = session
                self?.isRunning = session.isRunning
                self?.statusMessage = nil
            }
        }
    }

    func stop() {
        let sess = multiSession
        multiSession = nil
        isRunning = false
        sessionQueue.async {
            sess?.stopRunning()
        }
    }

    func captureCompositePhoto(pipNormalizedCenter: CGPoint, photoLibrary: PhotoLibraryService) {
        let mainImg = isSwapped ? frontFrame : backFrame
        let pipImg = isSwapped ? backFrame : frontFrame
        guard let mainImg, let pipImg else {
            statusMessage = "Đang chờ cả 2 camera ổn định khung hình..."
            return
        }

        let size = mainImg.size
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1.0
        fmt.opaque = true

        let merged = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            mainImg.draw(in: CGRect(origin: .zero, size: size))

            let pipW = size.width * 0.30
            let pipH = pipW * (4.0 / 3.0)
            let cx = max(pipW * 0.56, min(size.width - pipW * 0.56, pipNormalizedCenter.x * size.width))
            let cy = max(pipH * 0.56, min(size.height - pipH * 0.56, pipNormalizedCenter.y * size.height))
            let pipRect = CGRect(x: cx - pipW / 2, y: cy - pipH / 2, width: pipW, height: pipH)
            let corner = pipW * 0.16

            let cg = ctx.cgContext
            cg.saveGState()
            let clipPath = UIBezierPath(roundedRect: pipRect, cornerRadius: corner)
            clipPath.addClip()
            // Aspect fill PiP image inside rounded rect
            let sc = max(pipRect.width / max(1, pipImg.size.width), pipRect.height / max(1, pipImg.size.height))
            let dw = pipImg.size.width * sc
            let dh = pipImg.size.height * sc
            pipImg.draw(in: CGRect(x: pipRect.midX - dw / 2, y: pipRect.midY - dh / 2, width: dw, height: dh))
            cg.restoreGState()

            UIColor(red: 0.84, green: 0.72, blue: 0.47, alpha: 0.95).setStroke()
            clipPath.lineWidth = max(4, size.width * 0.005)
            clipPath.stroke()
        }

        Task {
            if let data = merged.jpegData(compressionQuality: 0.94) {
                let res = await photoLibrary.saveNewPhotoData(data)
                if case .success = res {
                    statusMessage = "Đã lưu ảnh 2 Camera (Dual-Cam) vào Thư viện!"
                }
            }
        }
    }
}

extension DualCamSessionController: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let isFront = (output === frontOutput)
        bridge.lock.lock()
        bridge.frameCounter += 1
        let skip = (bridge.frameCounter % 2 != 0)
        bridge.lock.unlock()
        if skip { return }

        let ci = CIImage(cvPixelBuffer: pb).oriented(isFront ? .leftMirrored : .right)
        guard let cg = ImageProcessingEngine.shared.ciContext.createCGImage(ci, from: ci.extent) else { return }
        let ui = UIImage(cgImage: cg, scale: 1.0, orientation: .up)

        Task { @MainActor [weak self] in
            if isFront {
                self?.frontFrame = ui
            } else {
                self?.backFrame = ui
            }
        }
    }
}

struct DualCamSheetView: View {
    @ObservedObject var photoLibrary: PhotoLibraryService
    @Environment(\.dismiss) private var dismiss

    @StateObject private var dualCam = DualCamSessionController()
    @State private var pipCenter: CGPoint = CGPoint(x: 0.78, y: 0.22)

    var body: some View {
        NavigationStack {
            ZStack {
                CamIDTheme.deepBlack.ignoresSafeArea()

                VStack(spacing: 12) {
                    GeometryReader { geo in
                        let size = geo.size
                        ZStack {
                            if let mainImg = dualCam.isSwapped ? dualCam.frontFrame : dualCam.backFrame {
                                Image(uiImage: mainImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: size.width, height: size.height)
                                    .clipped()
                            } else {
                                VStack(spacing: 12) {
                                    if dualCam.isSupported {
                                        ProgressView().tint(CamIDTheme.champagneGold)
                                        Text("Đang khởi động đồng thời 2 Camera...")
                                            .font(.caption).foregroundStyle(CamIDTheme.textSecondary)
                                    } else {
                                        Image(systemName: "camera.on.rectangle")
                                            .font(.largeTitle).foregroundStyle(CamIDTheme.champagneGold)
                                        Text(dualCam.statusMessage ?? "Thiết bị không hỗ trợ 2 Camera cùng lúc.")
                                            .font(.subheadline).foregroundStyle(CamIDTheme.pureWhite)
                                            .multilineTextAlignment(.center).padding(.horizontal, 28)
                                    }
                                }
                            }

                            // Draggable PiP Camera Window
                            if let pipImg = dualCam.isSwapped ? dualCam.backFrame : dualCam.frontFrame {
                                let pipW = size.width * 0.30
                                let pipH = pipW * (4.0 / 3.0)
                                Image(uiImage: pipImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: pipW, height: pipH)
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(CamIDTheme.champagneGold, lineWidth: 2)
                                    )
                                    .shadow(color: .black.opacity(0.6), radius: 10)
                                    .position(x: pipCenter.x * size.width, y: pipCenter.y * size.height)
                                    .gesture(
                                        DragGesture()
                                            .onChanged { val in
                                                let nx = max(0.18, min(0.82, val.location.x / max(1, size.width)))
                                                let ny = max(0.16, min(0.84, val.location.y / max(1, size.height)))
                                                pipCenter = CGPoint(x: nx, y: ny)
                                            }
                                    )
                                    .onTapGesture {
                                        dualCam.isSwapped.toggle()
                                    }
                            }

                            if let msg = dualCam.statusMessage, dualCam.isSupported {
                                VStack {
                                    Spacer()
                                    Text(msg)
                                        .font(.caption.bold())
                                        .foregroundStyle(CamIDTheme.pureWhite)
                                        .padding(.horizontal, 14).padding(.vertical, 7)
                                        .background(Color.black.opacity(0.75), in: Capsule())
                                        .padding(.bottom, 14)
                                }
                            }
                        }
                        .frame(width: size.width, height: size.height)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .padding(.horizontal, 10)

                    Text("Kéo khung nhỏ đến bất kỳ góc nào · Chạm vào khung nhỏ để đổi vị trí trước/sau")
                        .font(.caption2)
                        .foregroundStyle(CamIDTheme.textSecondary)

                    HStack(spacing: 32) {
                        Button {
                            dualCam.isSwapped.toggle()
                        } label: {
                            Label("Đổi cam", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption.bold())
                                .foregroundStyle(CamIDTheme.pureWhite)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(CamIDTheme.surfaceElevated, in: Capsule())
                        }

                        Button {
                            dualCam.captureCompositePhoto(pipNormalizedCenter: pipCenter, photoLibrary: photoLibrary)
                        } label: {
                            ZStack {
                                Circle().strokeBorder(CamIDTheme.champagneGold, lineWidth: 3.5).frame(width: 70, height: 70)
                                Circle().fill(CamIDTheme.pureWhite).frame(width: 56, height: 56)
                            }
                        }
                        .disabled(!dualCam.isRunning)
                    }
                    .padding(.bottom, 14)
                }
            }
            .navigationTitle("Chụp 2 Camera (Dual-Cam)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(CamIDTheme.champagneGold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { dualCam.start() }
        .onDisappear { dualCam.stop() }
    }
}
