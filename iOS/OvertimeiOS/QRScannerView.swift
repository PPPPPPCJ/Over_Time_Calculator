import AVFoundation
import SwiftUI
import UIKit

struct QRScannerSheet: View {
    let onScanned: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var cameraError: String?

    var body: some View {
        NavigationStack {
            ZStack {
                #if targetEnvironment(simulator)
                VStack(spacing: 14) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 56))
                        .foregroundStyle(.blue)
                    Text("模拟器无摄像头")
                        .font(.headline)
                    Text("安装到真机 iPhone 后，即可直接扫描 Mac 版「设置 → iPhone 扫码配对」里的二维码。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
                #else
                if let err = cameraError {
                    VStack(spacing: 12) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 42))
                            .foregroundStyle(.orange)
                        Text(err)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                } else {
                    CameraQRScannerRepresentable(
                        onCodeScanned: { code in
                            onScanned(code)
                            dismiss()
                        },
                        onError: { msg in
                            cameraError = msg
                        }
                    )
                    .ignoresSafeArea()

                    VStack {
                        Spacer()
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.white, lineWidth: 3)
                            .frame(width: 240, height: 240)
                            .shadow(color: .black.opacity(0.4), radius: 8)
                        Text("对准 Mac 版「设置 → iPhone 扫码配对」二维码")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.black.opacity(0.65)))
                            .padding(.top, 20)
                        Spacer()
                    }
                }
                #endif
            }
            .navigationTitle("扫码一键配对")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

#if !targetEnvironment(simulator)
private final class CameraSessionBox: @unchecked Sendable {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label: "com.colinpeng.overtimebar.camera")

    func start() {
        queue.async { [session] in
            if !session.isRunning {
                session.startRunning()
            }
        }
    }

    func stop() {
        queue.async { [session] in
            if session.isRunning {
                session.stopRunning()
            }
        }
    }
}

private struct CameraQRScannerRepresentable: UIViewControllerRepresentable {
    let onCodeScanned: (String) -> Void
    let onError: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onCodeScanned = onCodeScanned
        vc.onError = onError
        return vc
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {}
}

@MainActor
private final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCodeScanned: ((String) -> Void)?
    var onError: ((String) -> Void)?

    private let sessionBox = CameraSessionBox()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didDeliverCode = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        checkAndConfigureCamera()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionBox.stop()
    }

    private func checkAndConfigureCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            Task { @MainActor [weak self] in
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if granted {
                    self?.configureSession()
                } else {
                    self?.onError?("未授予相机权限，请在系统设置中允许「安心记加班」使用相机，或改用「粘贴配对链接」。")
                }
            }
        default:
            onError?("未授予相机权限，请在系统设置中允许「安心记加班」使用相机，或改用「粘贴配对链接」。")
        }
    }

    private func configureSession() {
        let session = sessionBox.session
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else {
            onError?("无法初始化摄像头，请改用「粘贴配对链接」。")
            return
        }

        session.addInput(input)

        let metadataOutput = AVCaptureMetadataOutput()
        guard session.canAddOutput(metadataOutput) else {
            onError?("摄像头不支持二维码识别，请改用「粘贴配对链接」。")
            return
        }

        session.addOutput(metadataOutput)
        metadataOutput.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
        metadataOutput.metadataObjectTypes = [.qr]

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        self.previewLayer = preview

        sessionBox.start()
    }

    private func handleDetectedCode(_ code: String) {
        guard !didDeliverCode else { return }
        didDeliverCode = true
        sessionBox.stop()
        onCodeScanned?(code)
    }

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let readable = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let code = readable.stringValue,
              !code.isEmpty
        else {
            return
        }
        Task { @MainActor [weak self] in
            self?.handleDetectedCode(code)
        }
    }
}
#endif
