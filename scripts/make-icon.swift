// 앱 아이콘(Resources/AppIcon.icns)을 생성한다.
// 사용법: swift scripts/make-icon.swift   (저장소 루트에서 실행)
// 세 개의 사용량 막대(Claude/Codex/OpenCode 강조색)를 어두운 squircle 위에 그린다.
import AppKit

func render(size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let k = s / 1024  // 1024 기준 좌표를 스케일

    // macOS 아이콘 그리드: 1024 캔버스 안의 824x824 둥근 사각형
    let body = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
    let path = CGPath(roundedRect: body, cornerWidth: 185 * k, cornerHeight: 185 * k, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(path)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                        colors: [NSColor(srgbRed: 0.20, green: 0.21, blue: 0.27, alpha: 1).cgColor,
                                 NSColor(srgbRed: 0.08, green: 0.08, blue: 0.11, alpha: 1).cgColor] as CFArray,
                        locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])

    // 사용량 막대: 트랙(반투명) + 채워진 부분
    let bars: [(NSColor, CGFloat)] = [
        (NSColor(srgbRed: 0.85, green: 0.47, blue: 0.34, alpha: 1), 0.55),  // Claude
        (NSColor(srgbRed: 0.06, green: 0.64, blue: 0.50, alpha: 1), 0.80),  // Codex
        (NSColor(srgbRed: 0.27, green: 0.52, blue: 0.96, alpha: 1), 0.38),  // OpenCode
    ]
    let barW: CGFloat = 150 * k, gap: CGFloat = 70 * k
    let trackH: CGFloat = 560 * k, bottom: CGFloat = 232 * k
    var x = body.midX - (barW * 3 + gap * 2) / 2
    for (color, fill) in bars {
        let track = CGRect(x: x, y: bottom, width: barW, height: trackH)
        ctx.addPath(CGPath(roundedRect: track, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil))
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.09).cgColor)
        ctx.fillPath()
        let filled = CGRect(x: x, y: bottom, width: barW, height: max(barW, trackH * fill))
        ctx.addPath(CGPath(roundedRect: filled, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil))
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
        x += barW + gap
    }
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! proc.run()
proc.waitUntilExit()
precondition(proc.terminationStatus == 0, "iconutil failed")
print("Wrote Resources/AppIcon.icns")
