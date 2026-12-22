import SwiftUI

/// The app's one picture, drawn in code. The sun sinks as accounts leave the old email,
/// and the city lights come on. At 1.0 the sun is gone and every window is lit.
struct SunsetScene: View, Animatable {
    var progress: Double
    var theme: ThemeSpec
    /// The calm strip behind page titles: darker, no palms, and the city keeps to the right.
    var isStrip = false
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// Same "random" numbers every time, so the picture never jumps.
    private struct Seeded {
        var state: UInt64
        mutating func next(_ range: ClosedRange<Double>) -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return range.lowerBound + Double(state >> 33) / Double(UInt64(1) << 31) * (range.upperBound - range.lowerBound)
        }
    }

    private static func night(_ theme: ThemeSpec) -> RGB { theme.sky[0].mix(RGB(r: 0.03, g: 0.02, b: 0.08), 0.55) }

    /// Dusk darkens the top of the sky first and leaves the horizon warm.
    static func sky(_ theme: ThemeSpec, _ p: Double, strip: Bool) -> [RGB] {
        theme.sky.enumerated().map { i, c in c.mix(night(theme), max(p * (0.62 - Double(i) * 0.10), strip ? 0.42 : 0)) }
    }
    private static let stops = [0, 0.32, 0.62, 0.86, 1]

    /// White or dark text, whichever reads best on the sky at this height (0 is the top, 1 the horizon).
    static func ink(_ theme: ThemeSpec, _ progress: Double, strip: Bool = false, at y: Double) -> RGB {
        let sky = sky(theme, min(max(progress, 0), 1), strip: strip), i = max(1, stops.firstIndex { $0 >= y } ?? 4)
        let behind = sky[i - 1].mix(sky[i], (y - stops[i - 1]) / (stops[i] - stops[i - 1]))
        let white = RGB(r: 1, g: 1, b: 1), dark = RGB(r: 0.10, g: 0.09, b: 0.14)
        return behind.contrast(white) >= 4 || behind.contrast(white) >= behind.contrast(dark) ? white : dark
    }

    var body: some View {
        Canvas(rendersAsynchronously: false) { g, size in
            let w = size.width, h = size.height, p = min(max(progress, 0), 1)
            let horizon = h * 0.70
            let night = Self.night(theme), sky = Self.sky(theme, p, strip: isStrip)

            g.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon + 1)), with: .linearGradient(
                Gradient(stops: zip(sky, Self.stops).map { .init(color: $0.color, location: $1) }),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))

            // Stars
            if p > 0.35 {
                var r = Seeded(state: 11)
                for _ in 0..<60 {
                    let x = r.next(0...1) * w, y = pow(r.next(0...1), 1.6) * horizon * 0.6, d = r.next(0.7...1.7)
                    g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)), with: .color(.white.opacity((p - 0.35) * r.next(0.4...1.1))))
                }
            }

            // Sun
            let radius = min(h * 0.17, 74), sunX = w * (isStrip ? 0.67 : 0.60)
            let sunY = horizon - h * 0.30 + p * (h * 0.30 + radius * 1.05)
            let sunColor = theme.sun.mix(theme.sky[3], p * 0.45).mix(night, isStrip ? 0.18 : 0)
            g.drawLayer { sun in
                sun.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: horizon)))
                // Warm air around the sun
                let air = radius * 3.6
                sun.fill(Path(ellipseIn: CGRect(x: sunX - air, y: sunY - air, width: air * 2, height: air * 2)), with: .radialGradient(
                    Gradient(colors: [sunColor.color.opacity(0.50), sunColor.color.opacity(0.14), sunColor.color.opacity(0)]),
                    center: CGPoint(x: sunX, y: sunY), startRadius: radius * 0.9, endRadius: air))
                sun.fill(Path(ellipseIn: CGRect(x: sunX - radius, y: sunY - radius, width: radius * 2, height: radius * 2)), with: .color(sunColor.color))
            }

            clouds(g, w, horizon, sky, p)
            let start = isStrip ? 0.56 : 0.42, city = sky[1].mix(night, 0.55)
            skyline(g, w, horizon, h * 0.15, seed: 5, color: sky[4].mix(sky[1], 0.55).mix(night, p * 0.4), lights: 0, from: start - 0.12, to: 1.02)
            skyline(g, w, horizon, h * 0.24, seed: 23, color: city, lights: p, from: start, to: 1.02)

            // Water, mirroring the sky
            let water = CGRect(x: 0, y: horizon, width: w, height: h - horizon)
            g.fill(Path(water), with: .linearGradient(Gradient(colors: [sky[4].mix(sky[2], 0.45).mix(night, 0.12).color, sky[2].mix(night, 0.40).color, sky[1].mix(night, 0.60).color]),
                                                      startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))
            // The city standing on its head in the water
            g.drawLayer { mirror in
                mirror.clip(to: Path(water))
                mirror.addFilter(.blur(radius: 1.5))
                mirror.opacity = 0.42
                mirror.translateBy(x: 0, y: horizon * 1.55)
                mirror.scaleBy(x: 1, y: -0.55)
                skyline(mirror, w, horizon, h * 0.24, seed: 23, color: city, lights: 0, from: start, to: 1.02)
            }
            var r = Seeded(state: 77)
            for i in 0..<46 {
                let depth = pow(Double(i) / 46, 1.25), y = horizon + 3 + depth * (h - horizon)
                let reach = radius * (0.55 + depth * 1.5), x = sunX + r.next(-1...1) * reach * 0.55
                let len = reach * r.next(0.18...0.75), thick = 1 + depth * 2.2
                g.fill(Path(roundedRect: CGRect(x: x - len / 2, y: y, width: len, height: thick), cornerRadius: thick / 2),
                       with: .color(sunColor.color.opacity((0.62 - depth * 0.4) * (1 - p * 0.75))))
            }
            for _ in 0..<40 {
                let depth = r.next(0...1), y = horizon + 4 + depth * (h - horizon), len = r.next(14...60) * (0.5 + depth)
                g.fill(Path(CGRect(x: r.next(-0.05...1) * w, y: y, width: len, height: 1)), with: .color(sky[4].color.opacity(0.16)))
            }

            if isStrip { return }
            let ink = night.mix(RGB(r: 0.02, g: 0.01, b: 0.05), 0.5).color
            palm(g, base: CGPoint(x: w * 0.955, y: h * 1.05), crown: CGPoint(x: w * 0.905, y: h * 0.27), size: h * 0.40, ink: ink, seed: 3)
            palm(g, base: CGPoint(x: w * 0.985, y: h * 1.05), crown: CGPoint(x: w * 1.0, y: h * 0.47), size: h * 0.31, ink: ink, seed: 9)
        }
        .accessibilityHidden(true)
    }

    private func clouds(_ g: GraphicsContext, _ w: Double, _ horizon: Double, _ sky: [RGB], _ p: Double) {
        // Each bank is one soft shape with a flat base, lit from below by the sun.
        for (cx, cy, len, seed) in [(0.57, 0.17, 0.26, 1.0), (0.84, 0.30, 0.30, 2.0), (0.40, 0.70, 0.20, 3.0), (0.13, 0.80, 0.24, 4.0), (0.74, 0.55, 0.22, 5.0)] where !isStrip || cx > 0.5 {
            // The top left stays clear, because every screen has its headline there.
            var r = Seeded(state: UInt64(seed * 97))
            let x = cx * w, base = cy * horizon, wide = len * w, tall = min(horizon * 0.085, wide * 0.16)
            let light = sky[4].mix(theme.sun, 0.30), shade = sky[1].mix(sky[3], 0.35 + cy * 0.5)
            var bank = Path(ellipseIn: CGRect(x: x - wide / 2, y: base - tall * 0.24, width: wide, height: tall * 0.40))
            for i in 0..<9 {
                let t = Double(i) / 4 - 1, hump = wide * r.next(0.13...0.24), up = tall * (1 - t * t * 0.75) * r.next(0.55...1)
                bank.addEllipse(in: CGRect(x: x + t * wide * 0.34 - hump / 2, y: base - up, width: hump, height: up * 1.12))
            }
            for side in [-1.0, 1] {
                let long = wide * r.next(0.24...0.40)
                bank.addEllipse(in: CGRect(x: x + side * wide * 0.36 - long / 2, y: base + tall * r.next(0.16...0.42), width: long, height: tall * 0.10))
            }
            g.drawLayer { cloud in
                cloud.addFilter(.blur(radius: max(0.6, tall * 0.055)))
                cloud.fill(bank, with: .linearGradient(Gradient(colors: [shade.color.opacity(0.30), shade.mix(light, 0.45).color.opacity(0.70), light.color.opacity(0.78)]),
                                                       startPoint: CGPoint(x: 0, y: base - tall), endPoint: CGPoint(x: 0, y: base + tall * 0.25)))
            }
        }
    }

    private func skyline(_ g: GraphicsContext, _ w: Double, _ ground: Double, _ tall: Double, seed: UInt64, color: RGB, lights: Double, from: Double, to: Double) {
        var r = Seeded(state: seed)
        var x = from * w
        while x < to * w {
            let bw = r.next(0.016...0.042) * w, edge = min(1, (x / w - from) * 5)
            let bh = tall * r.next(0.30...1) * (0.35 + 0.65 * edge)
            var b = Path(CGRect(x: x, y: ground - bh, width: bw, height: bh + 1))
            // Stepped tops and masts, like the hotels on Ocean Drive.
            switch Int(r.next(0...3.99)) {
            case 0:
                b.addRect(CGRect(x: x + bw * 0.22, y: ground - bh - tall * 0.05, width: bw * 0.56, height: tall * 0.05 + 1))
                b.addRect(CGRect(x: x + bw * 0.40, y: ground - bh - tall * 0.10, width: bw * 0.20, height: tall * 0.10))
            case 1:
                b.addRect(CGRect(x: x + bw * 0.48, y: ground - bh - tall * 0.17, width: 1.2, height: tall * 0.17))
            case 2:
                b.addPath(Path(roundedRect: CGRect(x: x, y: ground - bh - bw * 0.16, width: bw, height: bw * 0.5), cornerRadius: bw * 0.16))
            default: break
            }
            g.fill(b, with: .color(color.color))
            let columns = max(2, Int(bw / 7)), rows = max(1, Int(bh / 9))
            for row in 0..<rows {
                for col in 0..<columns {
                    let pick = r.next(0...1)
                    guard lights > 0, pick < lights * 0.72 else { continue }
                    let cell = (bw - 4) / Double(columns)
                    g.fill(Path(CGRect(x: x + 3 + Double(col) * cell, y: ground - bh + 5 + Double(row) * 9, width: min(cell - 2, 3), height: 3)),
                           with: .color(theme.sun.mix(RGB(r: 1, g: 1, b: 1), 0.25).color.opacity(0.85)))
                }
            }
            x += bw + r.next(-0.004...0.010) * w
        }
    }

    private func palm(_ g: GraphicsContext, base: CGPoint, crown: CGPoint, size: Double, ink: Color, seed: UInt64) {
        var trunk = Path()
        let bend = CGPoint(x: base.x + (base.x - crown.x) * 0.35 + 6, y: (base.y + crown.y) / 2)
        let thick = size * 0.045
        trunk.move(to: CGPoint(x: base.x - thick, y: base.y))
        trunk.addQuadCurve(to: CGPoint(x: crown.x - thick * 0.4, y: crown.y), control: CGPoint(x: bend.x - thick * 0.7, y: bend.y))
        trunk.addLine(to: CGPoint(x: crown.x + thick * 0.4, y: crown.y))
        trunk.addQuadCurve(to: CGPoint(x: base.x + thick, y: base.y), control: CGPoint(x: bend.x + thick * 0.7, y: bend.y))
        g.fill(trunk, with: .color(ink))

        var r = Seeded(state: seed)
        for angle in [-176.0, -153, -128, -54, -29, -6, 18, 162] {
            let a = (angle + r.next(-5...5)) * .pi / 180, flat = abs(cos(a))
            let len = size * (0.62 + 0.42 * flat) * r.next(0.92...1.06)
            // Fronds rise from the crown and bend over under their own weight.
            let tip = CGPoint(x: crown.x + cos(a) * len, y: crown.y + sin(a) * len * 0.45 + size * (0.16 + 0.34 * flat))
            let mid = CGPoint(x: crown.x + cos(a) * len * 0.50, y: crown.y + sin(a) * len * 0.85 - size * 0.12)
            func at(_ t: Double) -> CGPoint {
                CGPoint(x: (1 - t) * (1 - t) * crown.x + 2 * t * (1 - t) * mid.x + t * t * tip.x,
                        y: (1 - t) * (1 - t) * crown.y + 2 * t * (1 - t) * mid.y + t * t * tip.y)
            }
            var spine = Path()
            spine.move(to: crown)
            spine.addQuadCurve(to: tip, control: mid)
            g.stroke(spine, with: .color(ink), style: .init(lineWidth: max(1, size * 0.016), lineCap: .round))
            var leaves = Path()
            for i in 3...44 {
                let t = Double(i) / 44, from = at(t), ahead = at(t + 0.02)
                let dir = atan2(ahead.y - from.y, ahead.x - from.x)
                let blade = size * 0.21 * pow(sin(.pi * min(t * 0.80 + 0.16, 1)), 0.8) * r.next(0.93...1.05)
                for side in [-1.0, 1] {
                    // Leaves point along the frond and hang down at the ends.
                    let lean = dir + side * (0.80 - t * 0.40), half = size * 0.009
                    let bend = CGPoint(x: from.x + cos(lean) * blade * 0.60, y: from.y + sin(lean) * blade * 0.60)
                    let end = CGPoint(x: from.x + cos(lean) * blade * 0.92, y: from.y + sin(lean) * blade * 0.80 + blade * 0.42)
                    let back = CGPoint(x: from.x - cos(dir) * half, y: from.y - sin(dir) * half), front = CGPoint(x: from.x + cos(dir) * half, y: from.y + sin(dir) * half)
                    leaves.move(to: back)
                    leaves.addQuadCurve(to: end, control: CGPoint(x: bend.x - cos(dir) * half, y: bend.y - sin(dir) * half))
                    leaves.addQuadCurve(to: front, control: CGPoint(x: bend.x + cos(dir) * half, y: bend.y + sin(dir) * half))
                    leaves.closeSubpath()
                }
            }
            g.fill(leaves, with: .color(ink))
        }
    }
}

/// The logo: a sun standing on its own reflection, which together make a keyhole.
struct KeyholeMark: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height), x = rect.midX, top = rect.midY - s / 2
        let r = s * 0.29
        var p = Path(ellipseIn: CGRect(x: x - r, y: top, width: r * 2, height: r * 2))
        for (i, half) in [0.150, 0.190, 0.230, 0.270].enumerated() {
            let y = top + s * (0.60 + Double(i) * 0.105)
            p.addRoundedRect(in: CGRect(x: x - s * half, y: y, width: s * half * 2, height: s * 0.062), cornerSize: CGSize(width: s * 0.031, height: s * 0.031))
        }
        return p
    }
}
