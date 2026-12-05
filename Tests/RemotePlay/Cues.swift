import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO

let dest = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("frames")
try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
let color = CGColorSpaceCreateDeviceRGB()
let outline = NSColor.black
let font = NSFont.systemFont(ofSize: 43, weight: .semibold)
let bilingual: [(String, String, Int, NSColor)] = [
    ("Andrea", "We should leave now.", 5, .cyan),
    ("Монти", "М-м-м...", 5, .cyan),
    ("Lucia", "Come on, hurry up!", 5, .green)
]
let scenes: [(String, String, Int, NSColor)] = (CommandLine.arguments.contains("--bilingual") ? bilingual : []) + [
    ("Джейсон", "Э-э-э... Чего?", 4, .cyan), ("«Братья Гуардиа»", "[По-испански] Давай.", 4, .yellow),
    ("Джейсон", "Беги!", 4, .cyan), ("Лусия", "Беги!", 4, .green), ("", "", 2, .white),
    ("Лусия", "Беги!", 4, .green), ("", "", 7, .white), ("Лусия", "Беги!", 4, .green)]
var index = 0
for (name, body, repeats, hue) in scenes {
    for _ in 0..<repeats {
        let w = 1400, h = 190
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
                            space: color, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(NSColor(white: 0.13, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        if !body.isEmpty {
            let text = NSMutableAttributedString(string: name + ": " + body, attributes: [
                .font: font, .foregroundColor: NSColor.white, .strokeColor: outline, .strokeWidth: -2
            ])
            text.addAttribute(.foregroundColor, value: hue, range: NSRange(location: 0, length: (name as NSString).length))
            let line = CTLineCreateWithAttributedString(text)
            let width = CTLineGetTypographicBounds(line, nil, nil, nil)
            ctx.textPosition = CGPoint(x: (Double(w) - width) / 2, y: 65)
            CTLineDraw(line, ctx)
        }
        let url = dest.appendingPathComponent(String(format: "%04d.png", index))
        let file = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(file, ctx.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(file))
        index += 1
    }
}
