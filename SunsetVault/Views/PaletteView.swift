import SwiftUI

struct PaletteItem: Identifiable {
    let id: String
    let title: String
    var detail = ""
    let symbol: String
    let run: @MainActor (AppStore) -> Void
}

/// Everything Cmd+K can find: accounts, subscriptions and actions. It never contains a password.
@MainActor
enum Palette {
    static func results(_ text: String, _ store: AppStore) -> [PaletteItem] {
        let words = text.split(separator: " ").map(String.init)
        func hit(_ parts: String...) -> Bool { let all = parts.joined(separator: " "); return words.allSatisfy { all.localizedStandardContains($0) } }

        var out: [PaletteItem] = []
        if !words.isEmpty {
            let accounts = store.data.accounts.filter { hit($0.service, $0.username, Account.site($0.website)) }
                .sorted { rank($0.service, words[0]) < rank($1.service, words[0]) }
            out += accounts.prefix(6).map { a in
                PaletteItem(id: a.id.uuidString, title: a.service, detail: a.isArchived ? String(localized: "Archived") : a.username, symbol: a.category.symbol) { $0.open(a) }
            }
            if let first = accounts.first, first.hasPassword {
                out.append(PaletteItem(id: "copy", title: String(localized: "Copy password for \(first.service)"), symbol: "doc.on.doc") { s in Task { await s.copyPassword(for: first) } })
            }
            out += store.data.subscriptions.filter { hit($0.service) }.prefix(4).map { sub in
                PaletteItem(id: sub.id.uuidString, title: sub.service, detail: String(localized: "Subscription"), symbol: "calendar") { $0.open(sub) }
            }
        }
        return out + actions(store).filter { hit($0.title) }
    }

    /// Names that start with what you typed come first.
    private static func rank(_ name: String, _ word: String) -> String {
        (name.range(of: word, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil ? "0" : "1") + name.lowercased()
    }

    private static func actions(_ store: AppStore) -> [PaletteItem] {
        [
            PaletteItem(id: "new-account", title: String(localized: "Add account"), detail: "⌘N", symbol: "plus") { $0.editingAccount = Account() },
            PaletteItem(id: "new-sub", title: String(localized: "Add subscription"), detail: "⇧⌘N", symbol: "plus") { $0.editingSubscription = Subscription() },
        ] + AppSection.allCases.enumerated().map { i, section in
            PaletteItem(id: section.id, title: String(localized: "Go to \(section.label)"), detail: "⌘\(i + 1)", symbol: section.symbol) { $0.section = section }
        } + [
            PaletteItem(id: "backup", title: String(localized: "Make a backup"), detail: "⇧⌘B", symbol: "externaldrive") { $0.transfer = .backup },
            PaletteItem(id: "restore", title: String(localized: "Restore a backup"), symbol: "clock.arrow.circlepath") { $0.transfer = .restore },
            PaletteItem(id: "import", title: String(localized: "Import from Passwords"), symbol: "square.and.arrow.down") { $0.transfer = .importCSV },
            PaletteItem(id: "export", title: String(localized: "Export for Passwords"), symbol: "square.and.arrow.up") { $0.transfer = .exportCSV },
            PaletteItem(id: "passwords-app", title: String(localized: "Open Passwords"), symbol: "arrow.up.forward.app") { PasswordsApp.open($0) },
            PaletteItem(id: "reuse", title: String(localized: "Check for reused passwords"), symbol: "key") { s in Task { await s.checkReuse() } },
            PaletteItem(id: "lock", title: String(localized: "Lock Sunset Vault"), detail: "⇧⌘L", symbol: "lock") { $0.lock() },
        ]
    }
}

struct PaletteView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var text = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    var body: some View {
        let items = Palette.results(text, store)
        ZStack(alignment: .top) {
            Color.black.opacity(look.isDark ? 0.35 : 0.18).contentShape(.rect).onTapGesture { close() }.accessibilityHidden(true)
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(look.muted).accessibilityHidden(true)
                    TextField("Search accounts and actions", text: $text).textFieldStyle(.plain).font(.system(size: 17)).focused($focused)
                        .onSubmit { run(items) }
                        .onKeyPress(.downArrow) { move(1, items); return .handled }
                        .onKeyPress(.upArrow) { move(-1, items); return .handled }
                        .onKeyPress(.escape) { close(); return .handled }
                }
                .padding(.horizontal, 20).frame(height: 56)
                Rectangle().fill(look.hairline).frame(height: 1)
                if items.isEmpty {
                    Text("Nothing matches “\(text)”").font(.system(size: 14)).foregroundStyle(look.secondary).frame(maxWidth: .infinity).padding(28)
                } else {
                    ScrollViewReader { scroll in
                        ScrollView {
                            VStack(spacing: 2) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in row(item, on: i == index) { index = i; run(items) } }
                            }
                            .padding(8)
                        }
                        .frame(maxHeight: 340).fixedSize(horizontal: false, vertical: true)
                        .onChange(of: index) { if items.indices.contains(index) { scroll.scrollTo(items[index].id) } }
                    }
                }
            }
            .frame(width: 560)
            .background(look.card, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(look.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 30, y: 12)
            .padding(.top, 110)
            .accessibilityElement(children: .contain).accessibilityLabel("Quick search").accessibilityAddTraits(.isModal)
        }
        .onAppear { focused = true }
        .onChange(of: text) { index = 0 }
    }

    private func row(_ item: PaletteItem, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: item.symbol).font(.system(size: 14)).foregroundStyle(on ? look.accentText : look.muted).frame(width: 20)
                Text(item.title).font(.system(size: 14))
                Spacer()
                Text(item.detail).font(.system(size: 13)).foregroundStyle(look.muted)
            }
            .lineLimit(1).padding(.horizontal, 12).frame(height: 36)
            .background(on ? look.raised : .clear, in: .rect(cornerRadius: 9, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).id(item.id).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func move(_ by: Int, _ items: [PaletteItem]) {
        guard !items.isEmpty else { return }
        index = (index + by + items.count) % items.count
        AccessibilityNotification.Announcement(items[index].title).post()
    }
    private func run(_ items: [PaletteItem]) {
        guard items.indices.contains(index) else { return }
        close()
        items[index].run(store)
    }
    private func close() { store.showPalette = false }
}
