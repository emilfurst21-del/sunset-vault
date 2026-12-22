import SwiftUI

extension Font {
    /// Condensed headings, in the system font so every language and size works.
    static func heading(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold).width(.condensed) }
    static let figure = Font.system(size: 30, weight: .medium).width(.condensed).monospacedDigit()
}

extension Animation {
    static let calm = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)
    static let quick = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.15)
}

struct CardStyle: ViewModifier {
    @Environment(\.look) private var look
    var padding: CGFloat
    /// Only cards with something behind them are see-through.
    var overPicture = false
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let clear = overPicture || look.hasImage
        content
            .padding(padding)
            .background {
                if clear { shape.fill(.ultraThinMaterial) }
                shape.fill(look.card.opacity(clear ? 0.80 : 1))
            }
            .overlay(shape.strokeBorder(look.hairline, lineWidth: 1))
    }
}
extension View {
    func card(padding: CGFloat = 20, overPicture: Bool = false) -> some View { modifier(CardStyle(padding: padding, overPicture: overPicture)) }
}

struct MainButton: ButtonStyle {
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium)).lineLimit(1).fixedSize()
            .foregroundStyle(look.onAccent)
            .padding(.horizontal, 16).frame(minHeight: 34)
            .background(look.accent, in: .rect(cornerRadius: 9, style: .continuous))
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.quick, value: configuration.isPressed)
            .contentShape(.rect(cornerRadius: 9))
    }
}

struct QuietButton: ButtonStyle {
    @Environment(\.look) private var look
    @Environment(\.isEnabled) private var enabled
    var danger = false
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14)).lineLimit(1)
            .foregroundStyle(danger ? look.bad : look.text)
            .padding(.horizontal, 12).frame(minHeight: 32)
            .background(hover || configuration.isPressed ? AnyShapeStyle(look.raised.mix(with: look.text, by: 0.08)) : AnyShapeStyle(look.raised), in: .rect(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(look.hairline, lineWidth: 1))
            .opacity(enabled ? 1 : 0.45)
            .onHover { hover = $0 }
            .animation(.quick, value: hover)
            .contentShape(.rect(cornerRadius: 9))
    }
}

struct IconButton: View {
    @Environment(\.look) private var look
    let label: String
    let symbol: String
    var tint: Color?
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(tint ?? (hover ? look.text : look.muted))
                .frame(width: 28, height: 28)
                .background(look.raised.opacity(hover ? 1 : 0), in: .rect(cornerRadius: 7))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct Keycap: View {
    @Environment(\.look) private var look
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(look.muted)
            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 18)
            .background(look.raised, in: .rect(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(look.hairline, lineWidth: 1))
    }
}

/// The signature detail: progress is a horizon line with a small sun travelling along it.
struct HorizonBar: View {
    @Environment(\.look) private var look
    var value: Double
    var label: String
    var body: some View {
        GeometryReader { geo in
            let x = 7 + (geo.size.width - 14) * min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(look.text.opacity(0.14)).frame(height: 2)
                Capsule().fill(look.accent).frame(width: x, height: 2)
                Circle().fill(look.theme.sun.readable(on: RGB(look.card), ratio: 1.8).color).frame(width: 14, height: 14).offset(x: x - 7)
            }
            .frame(height: 14)
        }
        .frame(height: 14)
        .animation(.calm, value: value)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }
}

struct EmptyState: View {
    @Environment(\.look) private var look
    let title: String
    let text: String
    var button: String?
    var action: () -> Void = {}
    var body: some View {
        VStack(spacing: 8) {
            SunsetScene(progress: 0, theme: look.theme).frame(width: 264, height: 132)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(look.hairline, lineWidth: 1))
                .padding(.bottom, 16)
            Text(title).font(.heading(20)).foregroundStyle(look.text)
            Text(text).font(.system(size: 14)).foregroundStyle(look.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
            if let button { Button(button, action: action).buttonStyle(MainButton()).padding(.top, 12) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

/// Title row shared by every screen except Home.
struct PageHeader<Trailing: View>: View {
    @Environment(\.look) private var look
    let title: String
    var detail: String?
    @ViewBuilder var trailing: Trailing
    var body: some View {
        // White on the strip of sky, unless the theme has its own background picture.
        let ink = look.hasImage ? look.text : SunsetScene.ink(look.theme, 0, strip: true, at: 0.75).color
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.heading(30)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(ink).accessibilityAddTraits(.isHeader)
                if let detail { Text(detail).font(.system(size: 14)).foregroundStyle(ink.opacity(0.9)).lineLimit(1).truncationMode(.tail) }
            }
            Spacer(minLength: 8)
            trailing
        }
        .frame(minHeight: 60).padding(.bottom, 20)
    }
}

extension View {
    /// The strip of sky behind a page title. The first card starts where the water does.
    func skyStrip() -> some View { background(alignment: .top) { SkyStrip() } }
}
struct SkyStrip: View {
    @Environment(\.look) private var look
    var body: some View {
        if !look.hasImage {
            SunsetScene(progress: 0, theme: look.theme, isStrip: true).frame(height: 180)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        }
    }
}

/// The picture in front of a row: what kind of account it is.
struct CategoryTile: View {
    @Environment(\.look) private var look
    let category: Category
    var body: some View {
        Image(systemName: category.symbol).font(.system(size: 13)).foregroundStyle(look.secondary)
            .frame(width: 30, height: 30)
            .background(look.raised.opacity(0.75), in: .rect(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(look.hairline, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// One small mark per step, filled when it is done.
struct StepMarks: View {
    @Environment(\.look) private var look
    let done: Int
    let total: Int
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<total, id: \.self) { i in
                Capsule().fill(i < done ? look.theme.sun.readable(on: RGB(look.card), ratio: 1.8).color : look.text.opacity(0.16)).frame(width: 12, height: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

struct SearchField: View {
    @Environment(\.look) private var look
    @Binding var text: String
    let label: String
    var focus: FocusState<Bool>.Binding
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(look.muted)
            TextField("Search", text: $text).textFieldStyle(.plain).font(.system(size: 14)).focused(focus).accessibilityLabel(label)
            if !text.isEmpty { IconButton(label: String(localized: "Clear search"), symbol: "xmark") { text = "" } }
        }
        .padding(.leading, 10).frame(height: 32)
        .background(look.raised, in: .rect(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(focus.wrappedValue ? look.accent : look.hairline, lineWidth: 1))
    }
}

struct CardTitle: View {
    @Environment(\.look) private var look
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.heading(17)).foregroundStyle(look.text).accessibilityAddTraits(.isHeader) }
}
