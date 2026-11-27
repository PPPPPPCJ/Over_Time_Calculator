import Foundation

/// 生成 macOS LaunchAgent plist 配置，用于「开机自动静默启动」后台常驻桌面小组件与菜单栏
public enum LaunchAgentConfig {
    public static let label = "com.personal.overtimebar"
    public static let plistFileName = "com.personal.overtimebar.plist"
    public static let backgroundArgument = "--background"

    public static func renderPlist(executablePath: String) -> String {
        let escapedPath = xmlEscape(executablePath)
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(label)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(escapedPath)</string>
                <string>\(backgroundArgument)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <false/>
            <key>ProcessType</key>
            <string>Interactive</string>
        </dict>
        </plist>
        """
    }

    public static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
