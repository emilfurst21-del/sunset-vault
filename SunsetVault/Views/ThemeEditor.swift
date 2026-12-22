import SwiftUI
import UniformTypeIdentifiers

struct ThemeEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ThemeSpec
    @State private var choosingImage = false
    @State private var problem: String?
    private let original: ThemeSpec

    init(draft: ThemeSpec) { _draft = State(initialValue: draft); original = draft }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Theme editor").font(.heading(24))
                Spacer()
                Button("Reset") { draft = original }.buttonStyle(QuietButton()).disabled(draft == original)
            }
            HStack(alignment: .top, spacing: 24) {
                controls.frame(width: 300)
                preview.frame(width: 360)
            }
            if let problem { Text(problem).font(.system(size: 13)).foregroundStyle(look.bad) }
            HStack {
                Text("The whole app behind this window changes as you edit.").font(.system(size: 13)).foregroundStyle(look.muted)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button("Save theme") {
                    do { try store.themes.save(draft); dismiss() } catch { problem = error.localizedDescription }
                }
                .buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).background(look.card).foregroundStyle(look.text)
        .onChange(of: draft, initial: true) { store.themes.preview = draft }
        .onDisappear { store.themes.preview = nil }
        .fileImporter(isPresented: $choosingImage, allowedContentTypes: [.jpeg, .png, .heic]) { result in
            do {
                let url = try result.get()
                let open = url.startAccessingSecurityScopedResource()
                defer { if open { url.stopAccessingSecurityScopedResource() } }
                guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max <= 40_000_000 else { throw ThemeError.badImage }
                draft.image = try ThemeSpec.prepareImage(Data(contentsOf: url))
                problem = nil
            } catch { problem = error.localizedDescription }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Name", text: $draft.name).textFieldStyle(.roundedBorder)
            color(String(localized: "Accent"), $draft.accent)
            color(String(localized: "Sun"), $draft.sun)
            color(String(localized: "Surface tint"), $draft.tint)
            VStack(alignment: .leading, spacing: 8) {
                Text("Sky, top to horizon").font(.system(size: 14))
                HStack {
                    ForEach(draft.sky.indices, id: \.self) { i in
                        ColorPicker("Sky color \(i + 1)", selection: bind($draft.sky[i]), supportsOpacity: false).labelsHidden()
                    }
                }
            }
            Rectangle().fill(look.hairline).frame(height: 1)
            HStack {
                Text("Background picture").font(.system(size: 14))
                Spacer()
                if draft.image != nil { Button("Remove") { draft.image = nil }.buttonStyle(QuietButton()) }
                Button("Choose") { choosingImage = true }.buttonStyle(QuietButton())
            }
            slider(String(localized: "Blur"), $draft.blur).disabled(draft.image == nil)
            slider(String(localized: "Dimming"), $draft.dimming).disabled(draft.image == nil)
            slider(String(localized: "Glow"), $draft.glow)
        }
    }

    private var preview: some View {
        let mine = Look(draft, dark: look.isDark)
        return VStack(alignment: .leading, spacing: 0) {
            SunsetScene(progress: 0.3, theme: draft).frame(height: 150)
            VStack(alignment: .leading, spacing: 12) {
                Text("Preview").font(.heading(20))
                Text("Body text stays readable on every theme.").font(.system(size: 14)).foregroundStyle(mine.secondary)
                HorizonBar(value: 0.6, label: String(localized: "Preview"))
                HStack { Button("Main button") {}.buttonStyle(MainButton()); Button("Quiet button") {}.buttonStyle(QuietButton()) }
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .padding(16)
        }
        .foregroundStyle(mine.text)
        .background(mine.card)
        .environment(\.look, mine)
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(look.hairline, lineWidth: 1))
    }

    private func bind(_ rgb: Binding<RGB>) -> Binding<Color> { .init(get: { rgb.wrappedValue.color }, set: { rgb.wrappedValue = RGB($0) }) }
    private func color(_ label: String, _ rgb: Binding<RGB>) -> some View {
        ColorPicker(selection: bind(rgb), supportsOpacity: false) { Text(label).font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading) }
    }
    private func slider(_ label: String, _ value: Binding<Double>) -> some View {
        HStack { Text(label).font(.system(size: 14)).frame(width: 80, alignment: .leading); Slider(value: value, in: 0...1).accessibilityLabel(label) }
    }
}
