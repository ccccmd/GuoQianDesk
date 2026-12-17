#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
BUILD_NUM="$(echo "$VERSION" | awk -F. '{printf "%d%02d%02d", $1, $2, $3}')"

ICON_TMP=""
cleanup() {
  if [[ -n "$ICON_TMP" && -d "$ICON_TMP" ]]; then
    rm -rf "$ICON_TMP"
  fi
}
trap cleanup EXIT

echo "==> [1/4] Building GuoQianDesk v${VERSION} (Release arm64)..."
swift build -c release --arch arm64 --product GuoQianDesk
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

APP_DIR="$ROOT_DIR/dist/GuoQianDesk.app"
ZIP_PATH="$ROOT_DIR/dist/GuoQianDesk-macOS-arm64.zip"
SHA_PATH="$ROOT_DIR/dist/GuoQianDesk-macOS-arm64.zip.sha256"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR" "$ZIP_PATH" "$SHA_PATH"
mkdir -p "$MACOS_DIR" "$RES_DIR"

echo "==> [2/4] Generating Xuan-Paper Four-Fruit Skewer AppIcon.icns..."
ICON_TMP="$(mktemp -d)"
ICONSET_DIR="$ICON_TMP/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

cat > "$ICON_TMP/gen_icon.swift" <<'EOF'
import AppKit

let size = 1024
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

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let rect = NSRect(x: 84, y: 84, width: 856, height: 856)
let bgPath = NSBezierPath(roundedRect: rect, xRadius: 204, yRadius: 204)

// Warm Xuan-paper porcelain base gradient
let bgGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.985, green: 0.968, blue: 0.932, alpha: 1.0),
    NSColor(calibratedRed: 0.935, green: 0.898, blue: 0.835, alpha: 1.0)
])!
bgGrad.draw(in: bgPath, angle: -55)

// Vermilion seal inner border frame
let innerFrame = NSBezierPath(roundedRect: NSRect(x: 132, y: 132, width: 760, height: 760), xRadius: 162, yRadius: 162)
NSColor(calibratedRed: 0.76, green: 0.23, blue: 0.18, alpha: 0.18).setStroke()
innerFrame.lineWidth = 8
innerFrame.stroke()

// Outer warm rim
NSColor(calibratedRed: 0.78, green: 0.73, blue: 0.64, alpha: 0.9).setStroke()
bgPath.lineWidth = 10
bgPath.stroke()

// Diagonal bamboo skewer from bottom-left to top-right
let stick = NSBezierPath()
stick.lineCapStyle = .round
stick.move(to: NSPoint(x: 210, y: 210))
stick.line(to: NSPoint(x: 825, y: 825))
NSColor(calibratedRed: 0.79, green: 0.64, blue: 0.42, alpha: 1.0).setStroke()
stick.lineWidth = 34
stick.stroke()

let stickHi = NSBezierPath()
stickHi.lineCapStyle = .round
stickHi.move(to: NSPoint(x: 204, y: 218))
stickHi.line(to: NSPoint(x: 816, y: 830))
NSColor(calibratedRed: 0.91, green: 0.81, blue: 0.61, alpha: 0.9).setStroke()
stickHi.lineWidth = 10
stickHi.stroke()

// Four signature fruits pierced along the bamboo skewer: Lemon -> Bread -> Tennis -> Glazed Hawthorn
let fruits: [(cx: CGFloat, cy: CGFloat, r: CGFloat, fill: NSColor)] = [
    (315, 315, 82, NSColor(calibratedRed: 0.95, green: 0.76, blue: 0.31, alpha: 1.0)), // Lemon
    (452, 452, 84, NSColor(calibratedRed: 0.73, green: 0.54, blue: 0.29, alpha: 1.0)), // Bread
    (592, 592, 86, NSColor(calibratedRed: 0.74, green: 0.82, blue: 0.20, alpha: 1.0)), // Tennis
    (734, 734, 92, NSColor(calibratedRed: 0.78, green: 0.21, blue: 0.17, alpha: 1.0))  // Tanghulu Haw
]

let inkStroke = NSColor(calibratedRed: 0.15, green: 0.12, blue: 0.11, alpha: 1.0)
for f in fruits {
    let orbRect = NSRect(x: f.cx - f.r, y: f.cy - f.r, width: f.r * 2, height: f.r * 2)
    let orb = NSBezierPath(ovalIn: orbRect)
    f.fill.setFill()
    orb.fill()
    inkStroke.setStroke()
    orb.lineWidth = 14
    orb.stroke()

    // Sugar / surface gloss arc
    let gloss = NSBezierPath()
    gloss.appendArc(withCenter: NSPoint(x: f.cx, y: f.cy), radius: f.r * 0.64, startAngle: 115, endAngle: 165)
    NSColor(calibratedWhite: 1.0, alpha: 0.82).setStroke()
    gloss.lineWidth = 12
    gloss.lineCapStyle = .round
    gloss.stroke()
}

// Small vermilion square seal stamp at bottom-right corner
let sealRect = NSRect(x: 682, y: 184, width: 116, height: 116)
let sealPath = NSBezierPath(roundedRect: sealRect, xRadius: 22, yRadius: 22)
NSColor(calibratedRed: 0.76, green: 0.23, blue: 0.18, alpha: 1.0).setFill()
sealPath.fill()

let innerSeal = NSBezierPath(roundedRect: NSRect(x: 696, y: 198, width: 88, height: 88), xRadius: 14, yRadius: 14)
NSColor(calibratedWhite: 1.0, alpha: 0.88).setStroke()
innerSeal.lineWidth = 5
innerSeal.stroke()

let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.boldSystemFont(ofSize: 56),
    .foregroundColor: NSColor.white,
    .paragraphStyle: paragraph
]
NSString(string: "签").draw(in: NSRect(x: 682, y: 204, width: 116, height: 76), withAttributes: attrs)

NSGraphicsContext.restoreGraphicsState()

let pngData = rep.representation(using: .png, properties: [:])!
try! pngData.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
EOF

swift "$ICON_TMP/gen_icon.swift" "$ICON_TMP/base1024.png"

for sz in 16 32 128 256 512; do
  sips -z $sz $sz "$ICON_TMP/base1024.png" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null
  sz2=$((sz * 2))
  sips -z $sz2 $sz2 "$ICON_TMP/base1024.png" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$RES_DIR/AppIcon.icns"

echo "==> [3/4] Assembling dist/GuoQianDesk.app bundle..."
cp "$BIN_DIR/GuoQianDesk" "$MACOS_DIR/GuoQianDesk"
chmod +x "$MACOS_DIR/GuoQianDesk"

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>果签桌面端</string>
    <key>CFBundleExecutable</key>
    <string>GuoQianDesk</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.ccccmd.guoqiandesk</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>GuoQianDesk</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
</dict>
</plist>
EOF

echo "==> [4/4] Ad-hoc inside-out code signing & archiving GuoQianDesk.app..."
codesign --force --sign - "$MACOS_DIR/GuoQianDesk"
codesign --force --sign - "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"
shasum -a 256 "$ZIP_PATH" > "$SHA_PATH"

echo "==> Build succeeded: $APP_DIR"
du -sh "$APP_DIR" "$ZIP_PATH"
cat "$SHA_PATH"
