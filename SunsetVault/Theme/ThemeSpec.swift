import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let sunsetTheme = UTType(exportedAs: "app.sunsetvault.theme")
    static let sunsetBackup = UTType(exportedAs: "app.sunsetvault.backup")
}

struct RGB: Equatable, Hashable, Codable {
    var r, g, b: Double
    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let v = Int(digits, radix: 16) else { return nil }
        self.init(r: Double(v >> 16) / 255, g: Double(v >> 8 & 255) / 255, b: Double(v & 255) / 255)
    }
    init(_ color: Color) {
        let c = NSColor(color).usingColorSpace(.sRGB) ?? .gray
        self.init(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
    }
    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let value = RGB(hex: text) else { throw ThemeError.badColor }
        self = value
    }
    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(hex)
    }
    var hex: String { String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded())) }
    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
    var luminance: Double {
        func f(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }
    func contrast(_ o: RGB) -> Double {
        let (a, b) = (luminance, o.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
    func mix(_ o: RGB, _ t: Double) -> RGB { RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
    /// Moves toward black or white until text in this color is readable on `surface`.
    func readable(on surface: RGB, ratio: Double = 4.5) -> RGB {
        let target = surface.luminance > 0.4 ? RGB(r: 0, g: 0, b: 0) : RGB(r: 1, g: 1, b: 1)
        var t = 0.0
        while t < 1, mix(target, t).contrast(surface) < ratio { t += 0.04 }
        return mix(target, min(t, 1))
    }
    var hue: (h: Double, s: Double) {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1).getHue(&h, saturation: &s, brightness: &v, alpha: nil)
        return (h, s)
    }
    static func hsb(_ h: Double, _ s: Double, _ b: Double) -> RGB {
        let c = NSColor(hue: h, saturation: s, brightness: b, alpha: 1).usingColorSpace(.sRGB)!
        // NSColor(hue:) is in device space; the numbers are what we want in sRGB.
        return RGB(r: c.redComponent, g: c.greenComponent, b: c.blueComponent)
    }
}

enum ThemeError: LocalizedError {
    case tooLarge, unreadable, badColor, badValue, badImage, newer
    var errorDescription: String? {
        switch self {
        case .tooLarge: String(localized: "This file is too large. A theme can be up to 12 MB.")
        case .unreadable: String(localized: "This is not a Sunset Vault theme, or the file is damaged.")
        case .badColor: String(localized: "This theme has a color that can't be read.")
        case .badValue: String(localized: "This theme has settings outside the allowed range.")
        case .badImage: String(localized: "The picture can't be used. Choose a JPEG, PNG or HEIC picture up to 40 MB.")
        case .newer: String(localized: "This theme was made with a newer version of Sunset Vault.")
        }
    }
}

/// Colors, numbers and one optional picture. There is no field that could hold code.
struct ThemeSpec: Codable, Identifiable, Equatable {
    var format = 1
    var id = UUID()
    var name: String
    /// Five colors from the top of the sky down to the horizon.
    var sky: [RGB]
    var sun: RGB
    var accent: RGB
    /// Gives the grey surfaces a hint of color.
    var tint: RGB
    var blur = 0.3
    var dimming = 0.35
    var glow = 0.35
    var image: Data?

    static let maxFileSize = 12_000_000

    static let miami = ThemeSpec(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Miami Sunset",
        sky: ["#3B146B", "#7B208F", "#C9349B", "#F36A78", "#FF9B55"].map { RGB(hex: $0)! },
        sun: RGB(hex: "#FFB458")!, accent: RGB(hex: "#F36A78")!, tint: RGB(hex: "#7B208F")!)
    static let midnight = ThemeSpec(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Midnight Neon",
        sky: ["#070B1F", "#101A45", "#1E2F7A", "#3B63D8", "#C9349B"].map { RGB(hex: $0)! },
        sun: RGB(hex: "#F6E7FF")!, accent: RGB(hex: "#6E93FF")!, tint: RGB(hex: "#3B63D8")!, glow: 0.7)
    static let clean = ThemeSpec(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "Clean",
        sky: ["#8FA3B5", "#A9B9C6", "#C5CFD6", "#DDDFDD", "#EFE6DA"].map { RGB(hex: $0)! },
        sun: RGB(hex: "#FFFFFF")!, accent: RGB(hex: "#3B63D8")!, tint: RGB(hex: "#808080")!, glow: 0)
    static let builtIn = [miami, midnight, clean]
    var isBuiltIn: Bool { Self.builtIn.contains { $0.id == id } }

    func validated() throws -> ThemeSpec {
        guard format == 1 else { throw ThemeError.newer }
        guard sky.count == 5, [blur, dimming, glow].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { throw ThemeError.badValue }
        var copy = self
        let clean = name.components(separatedBy: .controlCharacters).joined().trimmingCharacters(in: .whitespaces)
        copy.name = clean.isEmpty ? String(localized: "My theme") : String(clean.prefix(40))
        // Drawn again from pixels, so nothing hidden in the original file survives.
        if let image { copy.image = try Self.prepareImage(image) }
        return copy
    }

    static func load(_ url: URL) throws -> ThemeSpec {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max
        guard size <= maxFileSize else { throw ThemeError.tooLarge }
        return try decode(Data(contentsOf: url))
    }
    static func decode(_ data: Data) throws -> ThemeSpec {
        guard data.count <= maxFileSize else { throw ThemeError.tooLarge }
        do {
            var theme = try JSONDecoder().decode(ThemeSpec.self, from: data).validated()
            theme.id = UUID()
            return theme
        } catch let error as ThemeError { throw error } catch { throw ThemeError.unreadable }
    }
    func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }

    /// Shrinks to at most 2560 pixels while decoding, so a huge picture can't fill the memory.
    static func prepareImage(_ data: Data) throws -> Data {
        guard data.count <= 40_000_000, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 20_000, h <= 20_000, w * h <= 120_000_000,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2560] as CFDictionary) else { throw ThemeError.badImage }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { throw ThemeError.badImage }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ThemeError.badImage }
        return out as Data
    }
}

/// A theme turned into the exact colors for light or dark.
struct Look: Equatable {
    let theme: ThemeSpec
    let isDark: Bool
    private let deep, pageRGB, cardRGB, raisedRGB, textRGB: RGB
    let secondary, muted: Color

    init(_ theme: ThemeSpec, dark: Bool) {
        self.theme = theme
        isDark = dark
        let (h, s) = theme.tint.hue
        func c(_ sat: Double, _ b: Double) -> RGB { .hsb(h, sat * min(1, s * 1.4), b) }
        if dark {
            deep = c(0.36, 0.075); pageRGB = c(0.34, 0.105); cardRGB = c(0.31, 0.15); raisedRGB = c(0.29, 0.21)
            textRGB = c(0.035, 0.95); secondary = c(0.10, 0.76).color; muted = c(0.12, 0.63).color
        } else {
            deep = c(0.035, 0.955); pageRGB = c(0.018, 0.985); cardRGB = c(0, 1); raisedRGB = c(0.05, 0.94)
            textRGB = c(0.45, 0.14); secondary = c(0.30, 0.34).color; muted = c(0.22, 0.43).color
        }
    }
    var sidebar: Color { deep.color }
    var page: Color { pageRGB.color }
    var card: Color { cardRGB.color }
    var raised: Color { raisedRGB.color }
    var text: Color { textRGB.color }
    var hairline: Color { textRGB.color.opacity(isDark ? 0.09 : 0.10) }
    var accent: Color { theme.accent.color }
    /// The accent, shifted until it can be read as text on a card.
    var accentText: Color { theme.accent.readable(on: raisedRGB).color }
    /// Text that sits on top of the accent.
    var onAccent: Color {
        let dark = RGB(r: 0.10, g: 0.05, b: 0.12), light = RGB(r: 1, g: 1, b: 1)
        return (theme.accent.contrast(dark) >= theme.accent.contrast(light) ? dark : light).color
    }
    var good: Color { RGB(hex: isDark ? "#4CC38A" : "#13793A")!.color }
    var bad: Color { RGB(hex: isDark ? "#FF7A7F" : "#C22327")!.color }
    var hasImage: Bool { theme.image != nil }

    /// Muted chart steps from the theme's own sky, darkest for the biggest share.
    func series(_ i: Int) -> Color {
        let picks = [theme.accent, theme.sun, theme.sky[2], theme.sky[1], RGB(hex: "#3B63D8")!, theme.sky[4]]
        return picks[i % picks.count].readable(on: cardRGB, ratio: 3).color
    }
}

extension EnvironmentValues { @Entry var look = Look(.miami, dark: true) }
