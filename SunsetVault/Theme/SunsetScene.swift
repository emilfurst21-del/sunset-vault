import SwiftUI

/// The app's one picture, drawn in code. The sun sinks as accounts leave the old email,
/// and the city lights come on. At 1.0 the sun is gone and every window is lit.
struct SunsetScene: View, Animatable {
    var progress: Double
    var theme: ThemeSpec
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

    var body: some View {
        Canvas(rendersAsynchronously: false) { g, size in
            let w = size.width, h = size.height, p = min(max(progress, 0), 1)
            let horizon = h * 0.70
            let night = theme.sky[0].mix(RGB(r: 0.03, g: 0.02, b: 0.08), 0.55)
            // Dusk darkens the top of the sky first and leaves the horizon warm.
            let sky = theme.sky.enumerated().map { i, c in c.mix(night, p * (0.62 - Double(i) * 0.10)) }

            g.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon + 1)), with: .linearGradient(
                Gradient(stops: zip(sky, [0, 0.32, 0.62, 0.86, 1]).map { .init(color: $0.color, location: $1) }),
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
            let radius = min(h * 0.17, 74), sunX = w * 0.60
            let sunY = horizon - h * 0.30 + p * (h * 0.30 + radius * 1.05)
            let sunColor = theme.sun.mix(theme.sky[3], p * 0.45)
            g.drawLayer { sun in
                sun.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: horizon)))
                sun.fill(Path(ellipseIn: CGRect(x: sunX - radius, y: sunY - radius, width: radius * 2, height: radius * 2)), with: .color(sunColor.color))
            }

            clouds(g, w, horizon, sky, p)
            skyline(g, w, horizon, h * 0.15, seed: 5, color: sky[4].mix(sky[1], 0.55).mix(night, p * 0.4), lights: 0, from: 0.30, to: 1.02)
            skyline(g, w, horizon, h * 0.24, seed: 23, color: sky[1].mix(night, 0.55), lights: p, from: 0.42, to: 1.02)

            // Water, mirroring the sky
            let water = CGRect(x: 0, y: horizon, width: w, height: h - horizon)
            g.fill(Path(water), with: .linearGradient(Gradient(colors: [sky[3].mix(night, 0.38).color, sky[1].mix(night, 0.55).color]),
                                                      startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))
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

            let ink = night.mix(RGB(r: 0.02, g: 0.01, b: 0.05), 0.5).color
            palm(g, base: CGPoint(x: w * 0.955, y: h * 1.05), crown: CGPoint(x: w * 0.905, y: h * 0.27), size: h * 0.40, ink: ink, seed: 3)
            palm(g, base: CGPoint(x: w * 0.985, y: h * 1.05), crown: CGPoint(x: w * 1.0, y: h * 0.47), size: h * 0.31, ink: ink, seed: 9)
        }
        .accessibilityHidden(true)
    }

    private func clouds(_ g: GraphicsContext, _ w: Double, _ horizon: Double, _ sky: [RGB], _ p: Double) {
        // Each bank is a few flat, tapering streaks lit from below by the sun.
        for (cx, cy, len, seed) in [(0.56, 0.16, 0.24, 1.0), (0.80, 0.24, 0.30, 2.0), (0.62, 0.50, 0.30, 3.0), (0.16, 0.80, 0.26, 4.0), (0.88, 0.60, 0.24, 5.0)] {
            // The top left stays clear, because every screen has its headline there.
            var r = Seeded(state: UInt64(seed * 97))
            let light = sky[4].mix(theme.sun, 0.35), shade = sky[2].mix(sky[3], cy)
            for i in 0..<7 {
                let t = Double(i) / 6, l = len * w * (1 - abs(t - 0.45) * 1.25) * r.next(0.6...1)
                let x = cx * w + r.next(-0.07...0.07) * w, y = cy * horizon + (t - 0.5) * horizon * 0.075, thick = horizon * r.next(0.012...0.026)
                var streak = Path()
                streak.move(to: CGPoint(x: x - l / 2, y: y))
                streak.addQuadCurve(to: CGPoint(x: x + l / 2, y: y), control: CGPoint(x: x - l * 0.08, y: y - thick * 2))
                streak.addQuadCurve(to: CGPoint(x: x - l / 2, y: y), control: CGPoint(x: x + l * 0.1, y: y + thick))
                g.fill(streak, with: .color(shade.mix(light, t).color.opacity(0.50 - p * 0.24)))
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
        for angle in [-172.0, -150, -124, -98, -72, -44, -18, 8, 188] {
            let a = (angle + r.next(-7...7)) * .pi / 180, len = size * r.next(0.80...1.05)
            let droop = size * (0.22 + 0.34 * abs(cos(a)))
            let tip = CGPoint(x: crown.x + cos(a) * len, y: crown.y + sin(a) * len * 0.62 + droop)
            let mid = CGPoint(x: crown.x + cos(a) * len * 0.52, y: crown.y + sin(a) * len * 0.80 - size * 0.05)
            func at(_ t: Double) -> CGPoint {
                CGPoint(x: (1 - t) * (1 - t) * crown.x + 2 * t * (1 - t) * mid.x + t * t * tip.x,
                        y: (1 - t) * (1 - t) * crown.y + 2 * t * (1 - t) * mid.y + t * t * tip.y)
            }
            var spine = Path()
            spine.move(to: crown)
            spine.addQuadCurve(to: tip, control: mid)
            g.stroke(spine, with: .color(ink), style: .init(lineWidth: size * 0.014, lineCap: .round))
            for i in 2...30 {
                let t = Double(i) / 30, from = at(t), ahead = at(min(t + 0.02, 1.02))
                let dir = atan2(ahead.y - from.y, ahead.x - from.x), blade = size * 0.24 * pow(sin(.pi * min(t * 0.86 + 0.12, 1)), 0.7) * r.next(0.8...1.1)
                for side in [-1.0, 1] {
                    let lean = dir + side * (0.95 - t * 0.35)
                    // Leaves hang: gravity pulls every tip down a little.
                    let end = CGPoint(x: from.x + cos(lean) * blade, y: from.y + sin(lean) * blade + blade * 0.34)
                    var leaf = Path()
                    let half = size * 0.010
                    leaf.move(to: CGPoint(x: from.x - cos(dir) * half, y: from.y - sin(dir) * half))
                    leaf.addLine(to: end)
                    leaf.addLine(to: CGPoint(x: from.x + cos(dir) * half, y: from.y + sin(dir) * half))
                    g.fill(leaf, with: .color(ink))
                }
            }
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
