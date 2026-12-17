#!/usr/bin/env python3
"""
生成果签桌面端 Windows 多分辨率图标 windows/GuoQianDesk.Windows/Assets/AppIcon.ico (16, 32, 48, 64, 128, 256)。
在 macOS 开发机上自动调用 Swift AppKit 绘制 1024x1024 宣纸四果竹签母图并打包为标准 PNG-compressed ICO。
"""
import struct
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
OUT_ICO = ROOT / "windows" / "GuoQianDesk.Windows" / "Assets" / "AppIcon.ico"
OUT_ICO.parent.mkdir(parents=True, exist_ok=True)

SWIFT_GEN = """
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

let rect = NSRect(x: 64, y: 64, width: 896, height: 896)
let bgPath = NSBezierPath(roundedRect: rect, xRadius: 208, yRadius: 208)

let bgGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.985, green: 0.968, blue: 0.932, alpha: 1.0),
    NSColor(calibratedRed: 0.935, green: 0.898, blue: 0.835, alpha: 1.0)
])!
bgGrad.draw(in: bgPath, angle: -55)

let innerFrame = NSBezierPath(roundedRect: NSRect(x: 116, y: 116, width: 792, height: 792), xRadius: 168, yRadius: 168)
NSColor(calibratedRed: 0.76, green: 0.23, blue: 0.18, alpha: 0.20).setStroke()
innerFrame.lineWidth = 8
innerFrame.stroke()

NSColor(calibratedRed: 0.78, green: 0.73, blue: 0.64, alpha: 0.95).setStroke()
bgPath.lineWidth = 12
bgPath.stroke()

let stick = NSBezierPath()
stick.lineCapStyle = .round
stick.move(to: NSPoint(x: 196, y: 196))
stick.line(to: NSPoint(x: 836, y: 836))
NSColor(calibratedRed: 0.79, green: 0.64, blue: 0.42, alpha: 1.0).setStroke()
stick.lineWidth = 36
stick.stroke()

let stickHi = NSBezierPath()
stickHi.lineCapStyle = .round
stickHi.move(to: NSPoint(x: 190, y: 204))
stickHi.line(to: NSPoint(x: 828, y: 842))
NSColor(calibratedRed: 0.91, green: 0.81, blue: 0.61, alpha: 0.92).setStroke()
stickHi.lineWidth = 11
stickHi.stroke()

let fruits: [(cx: CGFloat, cy: CGFloat, r: CGFloat, fill: NSColor)] = [
    (306, 306, 84, NSColor(calibratedRed: 0.95, green: 0.76, blue: 0.31, alpha: 1.0)),
    (448, 448, 86, NSColor(calibratedRed: 0.73, green: 0.54, blue: 0.29, alpha: 1.0)),
    (592, 592, 88, NSColor(calibratedRed: 0.74, green: 0.82, blue: 0.20, alpha: 1.0)),
    (738, 738, 94, NSColor(calibratedRed: 0.78, green: 0.21, blue: 0.17, alpha: 1.0))
]

let inkStroke = NSColor(calibratedRed: 0.15, green: 0.12, blue: 0.11, alpha: 1.0)
for f in fruits {
    let orbRect = NSRect(x: f.cx - f.r, y: f.cy - f.r, width: f.r * 2, height: f.r * 2)
    let orb = NSBezierPath(ovalIn: orbRect)
    f.fill.setFill()
    orb.fill()
    inkStroke.setStroke()
    orb.lineWidth = 15
    orb.stroke()

    let gloss = NSBezierPath()
    gloss.appendArc(withCenter: NSPoint(x: f.cx, y: f.cy), radius: f.r * 0.64, startAngle: 115, endAngle: 165)
    NSColor(calibratedWhite: 1.0, alpha: 0.82).setStroke()
    gloss.lineWidth = 12
    gloss.lineCapStyle = .round
    gloss.stroke()
}

let sealRect = NSRect(x: 684, y: 176, width: 120, height: 120)
let sealPath = NSBezierPath(roundedRect: sealRect, xRadius: 22, yRadius: 22)
NSColor(calibratedRed: 0.76, green: 0.23, blue: 0.18, alpha: 1.0).setFill()
sealPath.fill()

let innerSeal = NSBezierPath(roundedRect: NSRect(x: 698, y: 190, width: 92, height: 92), xRadius: 14, yRadius: 14)
NSColor(calibratedWhite: 1.0, alpha: 0.88).setStroke()
innerSeal.lineWidth = 5
innerSeal.stroke()

let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.boldSystemFont(ofSize: 58),
    .foregroundColor: NSColor.white,
    .paragraphStyle: paragraph
]
NSString(string: "签").draw(in: NSRect(x: 684, y: 198, width: 120, height: 78), withAttributes: attrs)

NSGraphicsContext.restoreGraphicsState()
let pngData = rep.representation(using: .png, properties: [:])!
try! pngData.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
"""

sizes = [16, 32, 48, 64, 128, 256]
with tempfile.TemporaryDirectory() as tmp:
    tmp_path = Path(tmp)
    swift_file = tmp_path / "gen.swift"
    base_png = tmp_path / "base1024.png"
    swift_file.write_text(SWIFT_GEN, encoding="utf-8")
    subprocess.check_call(["swift", str(swift_file), str(base_png)])

    png_blobs = []
    for sz in sizes:
        out_png = tmp_path / f"icon_{sz}.png"
        subprocess.check_call(
            ["sips", "-z", str(sz), str(sz), str(base_png), "--out", str(out_png)],
            stdout=subprocess.DEVNULL,
        )
        png_blobs.append((sz, out_png.read_bytes()))

    header = struct.pack("<HHH", 0, 1, len(png_blobs))
    offset = 6 + 16 * len(png_blobs)
    entries = []
    payloads = []
    for sz, data in png_blobs:
        dim_byte = 0 if sz >= 256 else sz
        entry = struct.pack("<BBBBHHII", dim_byte, dim_byte, 0, 0, 1, 32, len(data), offset)
        entries.append(entry)
        payloads.append(data)
        offset += len(data)

    OUT_ICO.write_bytes(header + b"".join(entries) + b"".join(payloads))
    print(f"Generated multi-resolution Windows icon: {OUT_ICO} ({OUT_ICO.stat().st_size} bytes)")
