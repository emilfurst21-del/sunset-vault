import SwiftUI
import UniformTypeIdentifiers

struct BackupCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(String(localized: "Backup"))
            Text("Your data can only be opened on this Mac. A backup is the only way to get it back if the Mac breaks or you get a new one.")
                .font(.system(size: 14)).foregroundStyle(look.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Make a backup") { store.transfer = .backup }.buttonStyle(QuietButton())
                Button("Restore a backup") { store.transfer = .restore }.buttonStyle(QuietButton())
                if store.canUndoRestore { Button("Undo last restore") { Task { await store.undoRestore() } }.buttonStyle(QuietButton()) }
                Spacer()
                Text(store.prefs.lastBackup.map { String(localized: "Last backup \($0.formatted(date: .abbreviated, time: .omitted))") } ?? String(localized: "No backup yet"))
                    .font(.system(size: 13)).foregroundStyle(store.backupIsDue ? look.accentText : look.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct BackupSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var again = ""
    @State private var working = false
    @State private var file: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let file {
                Text("Backup saved and checked").font(.heading(24))
                Text("The app opened the file again and everything matched. Keep a copy outside this Mac, such as on a USB stick.")
                    .font(.system(size: 14)).foregroundStyle(look.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Show file in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }.buttonStyle(QuietButton())
                    Spacer()
                    Button("Done") { dismiss() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                }
                .padding(.top, 8)
            } else {
                Text("Make a backup").font(.heading(24))
                Text("Choose a password for this backup. Use one you don't use anywhere else, with at least \(Backup.minPassword) characters.")
                    .font(.system(size: 14)).foregroundStyle(look.secondary).fixedSize(horizontal: false, vertical: true)
                SecureField("Backup password", text: $password).textFieldStyle(.roundedBorder)
                StrengthMeter(password: password)
                if !password.isEmpty, !Backup.accepts(password) { Text("Make it longer. Someone with the file can guess as often as they like.").font(.system(size: 13)).foregroundStyle(look.secondary) }
                SecureField("Same password again", text: $again).textFieldStyle(.roundedBorder)
                if !again.isEmpty, again != password { Text("The two passwords are not the same.").font(.system(size: 13)).foregroundStyle(look.bad) }
                WarningBox(String(localized: "Write this password down and keep it somewhere safe. Nobody can open the backup without it, and it can't be reset."))
                HStack {
                    if working { ProgressView().controlSize(.small); Text("Encrypting and checking").font(.system(size: 13)).foregroundStyle(look.secondary) }
                    Spacer()
                    Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction).disabled(working)
                    Button("Choose where to save") { Task { await save() } }
                        .buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                        .disabled(!Backup.accepts(password) || again != password || working)
                }
                .padding(.top, 8)
            }
        }
        .frame(width: 480)
    }

    private func save() async {
        let day = Date.now.formatted(.iso8601.year().month().day())
        guard let url = await SavePanel.ask(name: "Sunset Vault \(day)", type: .sunsetBackup) else { return }
        working = true
        if await store.makeBackup(password: password, to: url) { password = ""; again = ""; file = url }
        working = false
    }
}

struct RestoreSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var choosing = false
    @State private var file: Data?
    @State private var name = ""
    @State private var password = ""
    @State private var problem: String?
    @State private var working = false
    @State private var contents: BackupContents?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Restore a backup").font(.heading(24))
            if let contents { preview(contents) } else { unlock }
        }
        .frame(width: 480)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.sunsetBackup]) { result in
            do { try load(result.get()) } catch { problem = error.localizedDescription }
        }
    }

    @ViewBuilder private var unlock: some View {
        if file == nil {
            Text("Choose a .sunsetvault file. You see what is inside before anything changes.").font(.system(size: 14)).foregroundStyle(look.secondary)
        } else {
            Text(name).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
            SecureField("Backup password", text: $password).textFieldStyle(.roundedBorder)
        }
        if let problem { Text(problem).font(.system(size: 14)).foregroundStyle(look.bad).fixedSize(horizontal: false, vertical: true) }
        HStack {
            if working { ProgressView().controlSize(.small) }
            Spacer()
            Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
            if file == nil { Button("Choose file") { choosing = true }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction) }
            else { Button("Open backup") { Task { await open() } }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(password.isEmpty || working) }
        }
        .padding(.top, 8)
    }

    @ViewBuilder private func preview(_ c: BackupContents) -> some View {
        VStack(spacing: 8) {
            row(String(localized: "Made"), c.created.formatted(date: .long, time: .shortened))
            row(String(localized: "Accounts"), "\(c.vault.accounts.count)")
            row(String(localized: "Passwords"), "\(c.passwords.count)")
            row(String(localized: "Subscriptions"), "\(c.vault.subscriptions.count)")
        }
        if store.phase == .unlocked {
            WarningBox(String(localized: "This replaces the \(store.data.accounts.count) accounts in the app now. You can bring them back with Undo last restore in Settings."))
        }
        HStack {
            Spacer()
            Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
            Button("Restore") {
                working = true
                Task { if await store.restore(c) { dismiss(); store.show(Toast(text: String(localized: "Backup restored"))) }; working = false }
            }
            .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(working)
        }
        .padding(.top, 8)
    }
    private func row(_ label: String, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(look.secondary); Spacer(); Text(value).monospacedDigit() }.font(.system(size: 14)).accessibilityElement(children: .combine)
    }

    private func load(_ url: URL) throws {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > Backup.maxBytes { throw BackupError.tooLarge }
        let data = try Data(contentsOf: url)
        guard data.starts(with: Backup.magic) else { throw BackupError.notABackup }
        file = data; name = url.lastPathComponent; problem = nil
    }
    private func open() async {
        guard let file else { return }
        working = true; problem = nil
        let typed = password
        do { contents = try await Task.detached { try Backup.open(file, password: typed) }.value; password = "" } catch { problem = error.localizedDescription }
        working = false
    }
}
