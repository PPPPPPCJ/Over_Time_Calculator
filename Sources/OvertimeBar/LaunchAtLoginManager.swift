import Foundation
import OvertimeCore

/// 管理当前用户的 macOS LaunchAgent（~/Library/LaunchAgents/com.personal.overtimebar.plist）
@MainActor
final class LaunchAtLoginManager {
    static let standardApplicationsBundlePath = "/Applications/安心记加班.app"
    static let standardApplicationsExecutablePath = "/Applications/安心记加班.app/Contents/MacOS/OvertimeBar"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("LaunchAgents", isDirectory: true)
            .appendingPathComponent(LaunchAgentConfig.plistFileName)
    }

    static var isInstalledInApplications: Bool {
        FileManager.default.fileExists(atPath: standardApplicationsExecutablePath)
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static var preferredExecutablePath: String {
        if FileManager.default.fileExists(atPath: standardApplicationsExecutablePath) {
            return standardApplicationsExecutablePath
        }
        return Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments.first ?? standardApplicationsExecutablePath
    }

    static func setEnabled(_ enabled: Bool) throws {
        let fm = FileManager.default
        let url = plistURL

        if enabled {
            let dir = url.deletingLastPathComponent()
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            let plistContent = LaunchAgentConfig.renderPlist(executablePath: preferredExecutablePath)
            guard let data = plistContent.data(using: .utf8) else {
                throw NSError(domain: "OvertimeBar.LaunchAtLogin", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "无法编码开机启动配置文件"
                ])
            }
            try data.write(to: url, options: [.atomic])
        } else {
            if fm.fileExists(atPath: url.path) {
                try fm.removeItem(at: url)
            }
        }
    }
}
