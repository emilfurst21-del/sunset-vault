import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var editing: ThemeSpec?
    @State private var importing = false
    @State private var exporting: ThemeSpec?
    @State private var deleting: ThemeSpec?
    @State private var erasing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: String(localized: "Settings")) {}
                themes
                security
                RemindersCard()
                EmailsCard()
                PasswordsAppCard()
                BackupCard()
                yourData
            }
            .padding(.horizontal, 24).padding(.top, 44).padding(.bottom, 24)
            .frame(maxWidth: 1000, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading).skyStrip()
        }
        .sheet(item: $editing) { ThemeEditor(draft: $0).environment(\.look, look) }
        .sheet(isPresented: $erasing) { EraseSheet().environment(\.look, look) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.sunsetTheme, .json]) { result in
            Task { await store.attempt {
                let url = try result.get()
                let open = url.startAccessingSecurityScopedResource()
                defer { if open { url.stopAccessingSecurityScopedResource() } }
                let theme = try ThemeSpec.load(url)
                try store.themes.save(theme)
                store.show(Toast(text: String(localized: "Imported \(theme.name)")))
            } }
        }
        .fileExporter(isPresented: .init(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                      item: exporting.flatMap { try? $0.encoded() }, contentTypes: [.sunsetTheme], defaultFilename: exporting?.name) { result in
            if case .failure(let error) = result { store.errorText = error.localizedDescription }
        }
        .confirmationDialog("Delete this theme?", isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { theme in
            Button("Delete \(theme.name)", role: .destructive) { store.themes.delete(theme) }
        } message: { _ in Text("You can't undo this. Export the theme first if you want to keep it.") }
    }

    private var themes: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                CardTitle(String(localized: "Theme"))
                Spacer()
                Button("Import") { importing = true }.buttonStyle(QuietButton())
                Button("New theme") {
                    var copy = store.themes.current
                    copy.id = UUID(); copy.name = String(localized: "My theme")
                    editing = copy
                }
                .buttonStyle(QuietButton())
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                ForEach(store.themes.all) { theme in
                    ThemeTile(theme: theme, edit: { editing = theme }, export: { exporting = theme }, delete: { deleting = theme })
                }
            }
            AppearancePicker()
        }
        .card()
    }

    private var security: some View {
        @Bindable var prefs = store.prefs
        return VStack(alignment: .leading, spacing: 12) {
            CardTitle(String(localized: "Security"))
            HStack {
                Text("Lock when not used for").font(.system(size: 14))
                Spacer()
                Picker("Lock when not used for", selection: $prefs.autoLockMinutes) {
                    Text("1 minute").tag(1)
                    ForEach([5, 10, 30], id: \.self) { Text("\($0) minutes").tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            Text("Sunset Vault also locks when your Mac sleeps, when the screen locks and when you quit.")
                .font(.system(size: 13)).foregroundStyle(look.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var yourData: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(String(localized: "Your data"))
            if store.data.hasDemoData {
                HStack {
                    Text("Demo data is mixed in with your own.").font(.system(size: 14))
                    Spacer()
                    Button("Remove demo data") { store.removeDemoData() }.buttonStyle(QuietButton())
                }
            }
            HStack {
                Text("Delete every account, password, subscription and theme in this app.").font(.system(size: 14))
                Spacer()
                Button("Delete all data") { erasing = true }.buttonStyle(QuietButton(danger: true))
            }
        }
        .card()
    }
}

struct ThemeTile: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    let theme: ThemeSpec
    let edit, export, delete: () -> Void
    var body: some View {
        let on = store.themes.selectedID == theme.id
        VStack(alignment: .leading, spacing: 8) {
            Button { store.themes.selectedID = theme.id } label: {
                Group {
                    if let data = theme.image, let image = NSImage(data: data) { Image(nsImage: image).resizable().scaledToFill() }
                    else { SunsetScene(progress: 0.2, theme: theme) }
                }
                .frame(height: 104).frame(maxWidth: .infinity).clipShape(.rect(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(on ? look.accent : look.hairline, lineWidth: on ? 2 : 1))
            }
            .buttonStyle(.plain).accessibilityLabel("Use \(theme.name)").accessibilityAddTraits(on ? .isSelected : [])
            HStack {
                Text(theme.name).font(.system(size: 14, weight: on ? .medium : .regular)).lineLimit(1)
                Spacer()
                Menu {
                    if !theme.isBuiltIn { Button("Edit", action: edit) }
                    Button("Export", action: export)
                    if !theme.isBuiltIn { Button("Delete", role: .destructive, action: delete) }
                } label: { Image(systemName: "ellipsis").accessibilityLabel("More for \(theme.name)") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(look.muted).fixedSize().accessibilityLabel("More for \(theme.name)")
            }
        }
    }
}

struct RemindersCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        @Bindable var prefs = store.prefs
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(String(localized: "Reminders and menu bar"))
            row("Remind me before renewals", $prefs.renewalReminders)
            row("Remind me before free trials end", $prefs.trialReminders)
            HStack {
                Text("How early").font(.system(size: 14))
                Spacer()
                Picker("How early", selection: $prefs.reminderDays) {
                    Text("1 day before").tag(1)
                    ForEach([2, 3, 7], id: \.self) { Text("\($0) days before").tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            row("Show the next renewal in the menu bar", $prefs.showInMenuBar)
            row("Hide names and prices in reminders and the menu bar", $prefs.hideNames)
            Text("Reminders come at 9 in the morning. They never contain passwords. Open the app now and then so new dates get planned.")
                .font(.system(size: 13)).foregroundStyle(look.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onChange(of: [prefs.renewalReminders, prefs.trialReminders]) { _, new in
            guard new.contains(true) else { return store.refreshReminders() }
            Task {
                if await Reminders.askPermission() { store.refreshReminders() } else {
                    prefs.renewalReminders = false; prefs.trialReminders = false
                    store.errorText = String(localized: "Notifications are off for Sunset Vault. Turn them on in System Settings, Notifications, then try again.")
                }
            }
        }
        .onChange(of: prefs.reminderDays) { store.refreshReminders() }
        .onChange(of: prefs.hideNames) { store.refreshReminders() }
    }
    private func row(_ label: LocalizedStringKey, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) { Text(label).font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).controlSize(.small)
    }
}

struct EmailsCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var draft: [EmailAddress]?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardTitle(String(localized: "Email addresses"))
                Spacer()
                if draft == nil { Button("Edit") { draft = store.data.emails }.buttonStyle(QuietButton()) }
            }
            if let current = draft {
                ForEach(current) { email in
                    EmailRow(email: .init(get: { draft?.first { $0.id == email.id } ?? email },
                                          set: { new in if let i = draft?.firstIndex(where: { $0.id == email.id }) { draft?[i] = new } })) { remove(email) }
                }
                if let problem { Text(problem).font(.system(size: 13)).foregroundStyle(look.bad) }
                HStack {
                    Button("Add email") { draft?.append(EmailAddress(address: "", label: .signups)) }.buttonStyle(QuietButton())
                    Spacer()
                    Button("Cancel") { draft = nil; problem = nil }.buttonStyle(QuietButton())
                    Button("Save") { save() }.buttonStyle(MainButton())
                }
            } else if store.data.emails.isEmpty {
                Text("Add the addresses you sign in with, so the app knows which accounts need to move.").font(.system(size: 14)).foregroundStyle(look.secondary)
            } else {
                ForEach(store.data.emails) { email in
                    HStack {
                        Text(email.address).font(.system(size: 14)).textSelection(.enabled)
                        Spacer()
                        Text(email.label.label).font(.system(size: 13)).foregroundStyle(email.label.needsMove ? look.accentText : look.secondary)
                    }
                    .frame(height: 28)
                }
            }
        }
        .card()
    }

    private func remove(_ email: EmailAddress) {
        let count = store.data.accounts.filter { $0.emailID == email.id || $0.movingFrom == email.id }.count
        if count > 0 { problem = String(localized: "\(email.address) is used by \(count) accounts. Change those first.") }
        else { draft?.removeAll { $0.id == email.id }; problem = nil }
    }
    private func save() {
        guard var new = draft else { return }
        for i in new.indices { new[i].address = new[i].address.trimmingCharacters(in: .whitespaces) }
        let used = Set(store.data.accounts.flatMap { [$0.emailID, $0.movingFrom].compactMap { $0 } })
        new.removeAll { $0.address.isEmpty && !used.contains($0.id) }
        guard new.allSatisfy({ EmailRules.isValid($0.address) }) else { problem = String(localized: "One of these is not a full email address."); return }
        guard Set(new.map { $0.address.lowercased() }).count == new.count else { problem = String(localized: "The same address is in the list twice."); return }
        if store.change(String(localized: "Email changes"), { $0.emails = new }) { draft = nil; problem = nil }
    }
}

struct EraseSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    private let word = String(localized: "DELETE")
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Delete all data?").font(.heading(24))
            Text("This deletes every account, password, subscription, email and theme in Sunset Vault on this Mac. It can't be undone. Backup files you saved yourself are not touched.")
                .font(.system(size: 14)).foregroundStyle(look.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Type \(word) to confirm").font(.system(size: 14))
            TextField(word, text: $typed).textFieldStyle(.roundedBorder).accessibilityLabel("Type \(word) to confirm")
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button("Delete all data") { dismiss(); Task { await store.eraseEverything() } }
                    .buttonStyle(QuietButton(danger: true)).disabled(typed != word)
            }
        }
        .padding(24).frame(width: 440).background(look.card).foregroundStyle(look.text)
    }
}
