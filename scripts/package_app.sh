#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="OvertimeBar"
DISPLAY_NAME="安心记加班"
BUNDLE_DIR="$PROJECT_DIR/build/${APP_NAME}.app"
CONTENTS_DIR="$BUNDLE_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$PROJECT_DIR"

echo "==> 1. 运行自动化测试门禁..."
swift run OvertimeCoreTestsRunner

echo "==> 2. 编译 Release 原生二进制..."
swift build -c release --product "$APP_NAME"
BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"

echo "==> 3. 组装 ${APP_NAME}.app Bundle..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# 生成原生 macOS 蓝色渐变日历时钟应用图标 (.icns)
ICONSET_DIR="$PROJECT_DIR/build/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import Foundation

let iconsetPath = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: s, height: s)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = s * 0.08
    let cardRect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: s * 0.22, yRadius: s * 0.22)

    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.14, green: 0.44, blue: 0.96, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.08, green: 0.26, blue: 0.72, alpha: 1.0)
    )!
    gradient.draw(in: bgPath, angle: -90)

    // 白色日历卡底
    let innerInset = s * 0.21
    let calRect = NSRect(x: innerInset, y: innerInset * 0.92, width: s - innerInset * 2, height: s * 0.56)
    NSColor.white.withAlphaComponent(0.95).setFill()
    NSBezierPath(roundedRect: calRect, xRadius: s * 0.09, yRadius: s * 0.09).fill()

    // 顶部两个日历挂环
    let ringW = s * 0.065
    let ringH = s * 0.12
    let ringY = calRect.maxY - ringH * 0.35
    NSColor.white.setFill()
    NSBezierPath(roundedRect: NSRect(x: s * 0.33, y: ringY, width: ringW, height: ringH), xRadius: ringW / 2, yRadius: ringW / 2).fill()
    NSBezierPath(roundedRect: NSRect(x: s * 0.605, y: ringY, width: ringW, height: ringH), xRadius: ringW / 2, yRadius: ringW / 2).fill()

    // 内部蓝色时钟圆与指针
    let clockR = s * 0.17
    let center = NSPoint(x: s * 0.5, y: calRect.midY)
    let clockCircle = NSBezierPath(ovalIn: NSRect(x: center.x - clockR, y: center.y - clockR, width: clockR * 2, height: clockR * 2))
    NSColor(calibratedRed: 0.14, green: 0.44, blue: 0.96, alpha: 1.0).setStroke()
    clockCircle.lineWidth = max(1.5, s * 0.036)
    clockCircle.stroke()

    let hands = NSBezierPath()
    hands.move(to: NSPoint(x: center.x, y: center.y + clockR * 0.58))
    hands.line(to: center)
    hands.line(to: NSPoint(x: center.x + clockR * 0.48, y: center.y - clockR * 0.12))
    hands.lineWidth = max(1.5, s * 0.038)
    hands.lineCapStyle = .round
    hands.lineJoinStyle = .round
    NSColor(calibratedRed: 0.95, green: 0.48, blue: 0.10, alpha: 1.0).setStroke()
    hands.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (px, filename) in sizes {
    if let data = renderIcon(size: px) {
        let outURL = URL(fileURLWithPath: iconsetPath).appendingPathComponent(filename)
        try? data.write(to: outURL)
    }
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.personal.overtimebar</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "==> 4. Ad-hoc 签名应用..."
codesign --force --deep --sign - "$BUNDLE_DIR"

echo "==> 完成！已生成原生应用：$BUNDLE_DIR"
