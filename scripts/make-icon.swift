// Draws the app icon. Run: swift scripts/make-icon.swift SunsetVault/Resources/Assets.xcassets/AppIcon.appiconset
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
func rgb(_ h: Int) -> CGColor { CGColor(srgbRed: Double(h >> 16) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: 1) }
func draw(_ px: Int) -> Data {
    let g = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = Double(px) / 1024
    g.scaleBy(x: k, y: k); g.translateBy(x: 0, y: 1024); g.scaleBy(x: 1, y: -1)
    g.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)); g.clip()
    func fill(_ colors: [Int], _ stops: [CGFloat], _ y0: Double, _ y1: Double) {
        let gr = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors.map(rgb) as CFArray, locations: stops)!
        g.saveGState(); g.clip(to: CGRect(x: 100, y: y0, width: 824, height: y1 - y0))
        g.drawLinearGradient(gr, start: CGPoint(x: 0, y: y0), end: CGPoint(x: 0, y: y1), options: []); g.restoreGState()
    }
    fill([0x3B146B, 0x7B208F, 0xC9349B, 0xF36A78, 0xFF9B55], [0, 0.3, 0.6, 0.85, 1], 100, 596)
    fill([0x5A1A7A, 0x2A0E50], [0, 1], 596, 924)
    g.setFillColor(rgb(0xFFD08A))
    g.fillEllipse(in: CGRect(x: 352, y: 262, width: 320, height: 320))
    for (i, half) in [92.0, 122, 152, 182].enumerated() where px >= 64 || i % 2 == 0 {
        g.addPath(CGPath(roundedRect: CGRect(x: 512 - half, y: 622 + Double(i) * 62, width: half * 2, height: 34), cornerWidth: 17, cornerHeight: 17, transform: nil)); g.fillPath()
    }
    return NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
}
var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    let name = "icon-\(size)@\(scale)x.png"
    try draw(size * scale).write(to: out.appending(path: name))
    images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
} }
try JSONSerialization.data(withJSONObject: ["images": images, "info": ["author": "xcode", "version": 1]], options: [.prettyPrinted, .sortedKeys]).write(to: out.appending(path: "Contents.json"))
