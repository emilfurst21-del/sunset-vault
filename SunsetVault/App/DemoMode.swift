#if DEBUG
import SwiftUI

/// Fake data for README pictures and for checking the design. Not compiled into the released app.
@MainActor
enum DemoMode {
    static var args: [String] { ProcessInfo.processInfo.arguments }
    static var isTesting: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    static func store() -> AppStore? {
        guard args.contains("-demo") || isTesting else { return nil }
        Gate.skipForDemo = true
        let folder = FileManager.default.temporaryDirectory.appending(path: "demo-\(UUID().uuidString)")
        let defaults = UserDefaults(suiteName: "demo")!
        defaults.removePersistentDomain(forName: "demo")
        let store = AppStore(folder: folder, storage: MemoryStorage(), keys: .test, defaults: defaults)
        if !args.contains("-welcome"), !isTesting { Task { await store.finishSetup(emails: [], demo: true) } }
        return store
    }

    static func startSnapshotsIfAsked() {
        guard args.contains("-snapshots"), let store = AppDelegate.store else { return }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard let window = NSApp.windows.first(where: { $0.canBecomeMain }) else { return exit(1) }
            window.setContentSize(NSSize(width: 1180, height: 780))
            for theme in [ThemeSpec.miami, .midnight, .clean] {
                for appearance in [Appearance.dark, .light] {
                    store.themes.selectedID = theme.id
                    store.themes.appearance = appearance
                    // Every screen in the default theme, only Home in the others.
                    for section in theme == .miami ? AppSection.allCases : [.home] {
                        store.section = section
                        try? await Task.sleep(for: .seconds(0.7))
                        save(window, "\(theme.name.split(separator: " ")[0])-\(appearance.rawValue)-\(section.rawValue)")
                    }
                }
            }
            store.themes.selectedID = ThemeSpec.miami.id
            for appearance in [Appearance.dark, .light] {
                store.themes.appearance = appearance
                for (name, show) in extras(store) {
                    show()
                    try? await Task.sleep(for: .seconds(0.9))
                    save(window.attachedSheet ?? window, "Extra-\(appearance.rawValue)-\(name)")
                    store.transfer = nil; store.editingAccount = nil; store.editingSubscription = nil; store.editingPassword = nil
                    try? await Task.sleep(for: .seconds(0.5))
                }
            }
            exit(0)
        }
    }

    static func extras(_ store: AppStore) -> [(String, () -> Void)] {
        let account = store.data.accounts[1]
        return [
            ("account-detail", { store.open(account) }),
            ("account-editor", { store.editingAccount = account }),
            ("subscription-editor", { store.editingSubscription = store.data.subscriptions[0] }),
            ("password-editor", { store.editingPassword = PasswordDraft(account: account, suggested: "demo-only-1") }),
            ("import", { store.transfer = .importCSV }),
            ("import-preview", {
                let csv = "Title,URL,Username,Password,Notes,OTPAuth\nBook Barn,https://bookbarn.example.com,me@example.com,demo-1,,\n\(account.service),\(account.website),\(account.username),demo-2,,otpauth://demo\nBook Barn,https://bookbarn.example.com,me@example.com,demo-3,,\nTea House,https://teahouse.example.com,signups@example.com,demo-4,,"
                demoRows = ImportRow.plan((try? PasswordCSV.read(Data(csv.utf8))) ?? [], accounts: store.data.accounts)
                store.transfer = .importCSV
            }),
            ("export", { demoRows = []; store.transfer = .exportCSV }),
            ("backup", { store.transfer = .backup }),
            ("restore", { store.transfer = .restore }),
        ]
    }
    static var demoRows: [ImportRow] = []

    static func save(_ window: NSWindow, _ name: String) {
        guard let view = window.contentView?.superview ?? window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let folder = URL.documentsDirectory.appending(path: "snapshots")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
    }
}
#endif
