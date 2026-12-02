import AppKit
import CoreImage.CIFilterBuiltins
import OvertimeCore
import SwiftUI

struct SyncQRPairingSheet: View {
    let config: GitHubSyncConfig
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var pairingURL: String {
        config.makePairingURL() ?? ""
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("iPhone 扫码一键配对")
                        .font(.system(size: 16, weight: .bold))
                    Text("打开 iPhone 版「安心记加班 → 设置 → 扫码同步配置」扫描下方二维码")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            if let qrImage = generateQRCode(from: pairingURL) {
                Image(nsImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 210, height: 210)
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white)
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                    )
            } else {
                Text("请先在设置中填完用户名、私有仓库名和 Token")
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .frame(height: 180)
            }

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.green)
                    Text("私有仓库：\(config.repositoryFullName)（\(config.branch) / \(config.filePath)）")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                }

                Text("安全提示：此二维码包含访问该私有仓库的 Token，仅用于你本人设备扫码配对，请勿截图发给他人。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 10) {
                Button(copied ? "已复制配对链接" : "复制配对链接（备用）") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(pairingURL, forType: .string)
                    copied = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(pairingURL.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 380)
    }

    private func generateQRCode(from string: String) -> NSImage? {
        guard !string.isEmpty else { return nil }
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }
        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: 240, height: 240))
    }
}
