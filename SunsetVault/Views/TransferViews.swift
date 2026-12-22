import SwiftUI
import UniformTypeIdentifiers

enum Transfer: String, Identifiable {
    case importCSV, exportCSV, backup, restore
    var id: String { rawValue }
}

struct TransferSheet: View {
    @Environment(\.look) private var look
    let transfer: Transfer
    var body: some View {
        Group {
            switch transfer {
            case .importCSV:
                #if DEBUG
                ImportSheet(rows: DemoMode.demoRows)
                #else
                ImportSheet()
                #endif
            case .exportCSV: ExportSheet()
            case .backup: BackupSheet()
            case .restore: RestoreSheet()
            }
        }
        .padding(24).background(look.card).foregroundStyle(look.text)
    }
}

enum PasswordsApp {
    @MainActor static func open(_ store: AppStore) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Passwords") else {
            store.errorText = String(localized: "The Passwords app was not found on this Mac.")
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}

struct PasswordsAppCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(String(localized: "Apple's Passwords app"))
            Text("Sunset Vault does not sync with Passwords. You can move passwords between them with a CSV file.")
                .font(.system(size: 14)).foregroundStyle(look.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Import") { store.transfer = .importCSV }.buttonStyle(QuietButton()).accessibilityLabel("Import from Passwords")
                Button("Export") { store.transfer = .exportCSV }.buttonStyle(QuietButton()).accessibilityLabel("Export for Passwords")
                Spacer()
                Button("Open Passwords") { PasswordsApp.open(store) }.buttonStyle(QuietButton())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// The same plain warning before and after a file with readable passwords.
struct WarningBox: View {
    @Environment(\.look) private var look
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 14)).foregroundStyle(look.accentText).frame(height: 18)
            Text(text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(look.raised.opacity(0.6), in: .rect(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct ImportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State var rows: [ImportRow] = []
    @State private var file: URL?
    @State private var choosing = false
    @State private var problem: String?
    @State private var imported = false

    var body: some View {
        if imported { FileReminder(file: file, title: String(localized: "Imported"), text: String(localized: "The CSV file still holds readable passwords. Delete it now, then empty the Trash.")) }
        else if rows.isEmpty { start } else { preview }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Import from Passwords").font(.heading(24))
            Text("1. In Passwords, choose File > Export All Passwords to File.\n2. Save the CSV file somewhere you will find it.\n3. Choose it here. You see everything before it is saved.")
                .font(.system(size: 14)).foregroundStyle(look.secondary).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            WarningBox(String(localized: "The CSV file holds your passwords as readable text. Anyone who opens it can read them. Don't mail it or put it in a cloud folder, and delete it when you are done."))
            if let problem { Text(problem).font(.system(size: 14)).foregroundStyle(look.bad).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("Open Passwords") { PasswordsApp.open(store) }.buttonStyle(QuietButton())
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button("Choose file") { choosing = true }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 8)
        }
        .frame(width: 480)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.commaSeparatedText]) { result in
            do { try load(result.get()) } catch { problem = error.localizedDescription }
        }
    }

    private func load(_ url: URL) throws {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        // Checked before reading, so a huge file is never loaded.
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > PasswordCSV.maxBytes { throw CSVError.tooLarge }
        rows = ImportRow.plan(try PasswordCSV.read(Data(contentsOf: url)), accounts: store.data.accounts)
        file = url; problem = nil
    }

    private var preview: some View {
        let add = rows.filter { $0.action == .add }.count, update = rows.filter { $0.action == .update }.count
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Check before importing").font(.heading(24))
                Text("\(add) to add, \(update) to update, \(rows.count - add - update) to skip").font(.system(size: 14)).monospacedDigit().foregroundStyle(look.secondary)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach($rows) { $row in
                        ImportRowView(row: $row)
                        if row.id != rows.last?.id { Rectangle().fill(look.hairline).frame(height: 1) }
                    }
                }
            }
            .background(look.raised.opacity(0.35), in: .rect(cornerRadius: 9, style: .continuous))
            if rows.contains(where: \.entry.hasCodes) {
                Text("Two-factor codes stay in Passwords. Sunset Vault only notes that two-factor is on.").font(.system(size: 13)).foregroundStyle(look.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button("Import \(add + update)") { if store.importRows(rows) { rows = []; imported = true } }
                    .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(add + update == 0)
            }
        }
        .frame(width: 680, height: 520)
    }
}

struct ImportRowView: View {
    @Environment(\.look) private var look
    @Binding var row: ImportRow
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.service).font(.system(size: 14, weight: .medium))
                Text(row.entry.username.isEmpty ? String(localized: "No username") : row.entry.username).font(.system(size: 12)).foregroundStyle(look.muted)
            }
            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(row.entry.password.isEmpty ? String(localized: "No password") : "••••••••").font(.system(size: 13)).foregroundStyle(look.muted)
                .accessibilityLabel(row.entry.password.isEmpty ? String(localized: "No password") : String(localized: "Has a password"))
            Text(note).font(.system(size: 13)).foregroundStyle(row.note == .new || row.note == .fillsIn ? look.secondary : look.accentText).lineLimit(1).frame(width: 170, alignment: .leading)
            Picker("What to do with \(row.service)", selection: $row.action) {
                Text("Add").tag(ImportRow.Action.add)
                if row.match != nil { Text(row.note == .hasPassword ? "Replace password" : "Update").tag(ImportRow.Action.update) }
                Text("Skip").tag(ImportRow.Action.skip)
            }
            .labelsHidden().fixedSize().tint(look.text).frame(width: 160, alignment: .trailing)
        }
        .padding(.horizontal, 16).frame(height: 52)
    }
    private var note: String {
        switch row.note {
        case .new: String(localized: "New")
        case .fillsIn: String(localized: "Matches your account")
        case .hasPassword: String(localized: "Already has a password")
        case .twice: String(localized: "Twice in this file")
        }
    }
}

struct ExportSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var onlyNew = true
    @State private var file: URL?
    @State private var working = false

    var body: some View {
        let saved = store.data.accounts.filter { $0.hasPassword && !$0.isArchived && !$0.isDemo }
        let chosen = onlyNew ? saved.filter { $0.exported == nil } : saved
        if let file {
            FileReminder(file: file, title: String(localized: "Exported"), text: String(localized: "In Passwords, choose File > Import Passwords from File. Then delete the file and empty the Trash, because it holds readable passwords."), showsPasswords: true)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                Text("Export for Passwords").font(.heading(24))
                Picker("Which passwords", selection: $onlyNew) {
                    Text("New or changed since the last export").tag(true)
                    Text("All saved passwords").tag(false)
                }
                .pickerStyle(.radioGroup).labelsHidden().font(.system(size: 14))
                Text(chosen.isEmpty ? String(localized: "There is nothing to export. Demo passwords are never exported.") : chosen.count == 1 ? String(localized: "1 password will be exported.") : String(localized: "\(chosen.count) passwords will be exported."))
                    .font(.system(size: 14)).foregroundStyle(look.secondary)
                WarningBox(String(localized: "The file will hold these passwords as readable text. Delete it as soon as you have imported it. Passwords never replaces a password it already has, so change those by hand there."))
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                    Button("Choose where to save") { Task { await export(chosen.map(\.id)) } }
                        .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(chosen.isEmpty || working)
                }
                .padding(.top, 8)
            }
            .frame(width: 480)
        }
    }

    private func export(_ ids: [UUID]) async {
        working = true
        defer { working = false }
        guard let url = await SavePanel.ask(name: String(localized: "Delete after import"), type: .commaSeparatedText) else { return }
        if await store.exportCSV(ids, to: url) { file = url }
    }
}

enum SavePanel {
    /// Asks for the place first, so passwords are only unlocked once there is somewhere to put them.
    @MainActor static func ask(name: String, type: UTType) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        return await panel.begin() == .OK ? panel.url : nil
    }
}

struct FileReminder: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    let file: URL?
    let title: String
    let text: String
    var showsPasswords = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.heading(24))
            WarningBox(text)
            HStack {
                if let file { Button("Show file in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }.buttonStyle(QuietButton()) }
                if showsPasswords { Button("Open Passwords") { PasswordsApp.open(store) }.buttonStyle(QuietButton()) }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 8)
        }
        .frame(width: 480)
    }
}
