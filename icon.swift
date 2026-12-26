// 產生 App 圖示：swift icon.swift <輸出.iconset>
// 全部用自己畫的形狀。SF Symbols 的授權不允許用在 App 圖示上。
import AppKit
let out = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(_ px: CGFloat) {
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
        NSRect(x: x * px, y: y * px, width: w * px, height: h * px)
    }
    func rounded(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: r, xRadius: radius * px, yRadius: radius * px)
    }
    let top = NSColor(red: 0.20, green: 0.68, blue: 0.66, alpha: 1)
    let bottom = NSColor(red: 0.16, green: 0.42, blue: 0.62, alpha: 1)
    NSGradient(starting: bottom, ending: top)!.draw(in: rounded(rect(0.1, 0.1, 0.8, 0.8), 0.18), angle: 90)

    // 剪貼板
    NSColor.white.setFill()
    rounded(rect(0.29, 0.21, 0.42, 0.53), 0.05).fill()
    NSColor(red: 0.10, green: 0.27, blue: 0.42, alpha: 1).setFill()
    rounded(rect(0.40, 0.69, 0.20, 0.10), 0.03).fill()

    // 截圖取景框的四個角
    let corners = NSBezierPath()
    let l = 0.37 * px, r = 0.63 * px, b = 0.31 * px, t = 0.57 * px, len = 0.08 * px
    for (x, y, dx, dy) in [(l, b, len, len), (r, b, -len, len), (l, t, len, -len), (r, t, -len, -len)] {
        corners.move(to: NSPoint(x: x + dx, y: y))
        corners.line(to: NSPoint(x: x, y: y))
        corners.line(to: NSPoint(x: x, y: y + dy))
    }
    corners.lineWidth = 0.034 * px
    corners.lineCapStyle = .round
    corners.lineJoinStyle = .round
    bottom.setStroke()
    corners.stroke()
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        draw(CGFloat(px))
        let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
    }
}
