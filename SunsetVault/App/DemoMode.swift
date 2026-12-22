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
        let defaults = UserDefaults(suiteName: "demo-\(getpid())")!
        defaults.removePersistentDomain(forName: "demo-\(getpid())")
        let store = AppStore(folder: folder, storage: MemoryStorage(), keys: .test, defaults: defaults)
        if !args.contains("-welcome"), !isTesting { Task { await store.finishSetup(emails: [], demo: true) } }
        return store
    }

    static func startSnapshotsIfAsked() {
        guard args.contains("-snapshots"), let store = AppDelegate.store else { return }
        setlinebuf(stdout)
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard let window = NSApp.windows.first(where: { $0.canBecomeMain }) else { return exit(1) }
            window.setContentSize(NSSize(width: 1180, height: 780))
            // Three tours, so they can run side by side.
            if args.contains("-pages") { for theme in [ThemeSpec.miami, .midnight, .clean] {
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
            }
            if args.contains("-sheets") { for appearance in [Appearance.dark, .light] {
                store.themes.appearance = appearance
                for (name, show) in extras(store) {
                    show()
                    try? await Task.sleep(for: .seconds(0.9))
                    save(window.attachedSheet ?? window, "Extra-\(appearance.rawValue)-\(name)")
                    store.transfer = nil; store.editingAccount = nil; store.editingSubscription = nil; store.editingPassword = nil
                    try? await Task.sleep(for: .seconds(0.5))
                }
            }
            }
            guard args.contains("-checks") else { return finish() }
            store.themes.appearance = .dark
            store.showPalette = true
            try? await Task.sleep(for: .seconds(0.8)); save(window, "Extra-dark-palette"); store.showPalette = false
            for section in AppSection.allCases { store.section = section; try? await Task.sleep(for: .seconds(0.5)); await nameCheck(section.rawValue) }
            await clickThrough(store, window)
            window.setContentSize(NSSize(width: 860, height: 560))
            for section in AppSection.allCases { store.section = section; try? await Task.sleep(for: .seconds(0.5)); save(window, "Small-\(section.rawValue)") }
            window.setContentSize(NSSize(width: 1180, height: 780))
            Gate.refuseForDemo = true
            store.lock(); try? await Task.sleep(for: .seconds(0.8)); save(window, "Extra-dark-lock")
            Gate.refuseForDemo = false
            try? Data("damaged".utf8).write(to: store.secure.file)
            await store.unlock(); store.errorText = nil
            try? await Task.sleep(for: .seconds(0.8)); save(window, "Extra-dark-rescue")
            await store.eraseEverything()
            for step in 0..<4 {
                try? await Task.sleep(for: .seconds(1.3)); save(window, "Extra-dark-welcome-\(step)")
                if step < 3, let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                       characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) { _ = window.performKeyEquivalent(with: key) }
            }
            finish()
        }
    }

    static func finish() -> Never {
        UserDefaults.standard.removePersistentDomain(forName: "demo-\(getpid())")
        exit(0)
    }

    /// Presses real buttons by name, as VoiceOver would, and checks what happened.
    static func clickThrough(_ store: AppStore, _ window: NSWindow) async {
        func press(_ name: String) async -> Bool {
            let button = { () -> AXUIElement? in
                func ask(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
                func find(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
                    if depth > 80 { return nil }
                    if ask(e, "AXRole") as? String == "AXButton", let text = [ask(e, "AXDescription"), ask(e, "AXTitle")].compactMap({ $0 as? String }).first(where: { !$0.isEmpty }), text.hasPrefix(name) { return e }
                    for c in ask(e, "AXChildren") as? [AXUIElement] ?? [] { if let f = find(c, depth + 1) { return f } }
                    return nil
                }
                for w in ask(AXUIElementCreateApplication(getpid()), "AXWindows") as? [AXUIElement] ?? [] {
                    if let b = find(w, 0) { return b }
                }
                return nil
            }()
            let ok = button.map { AXUIElementPerformAction($0, "AXPress" as CFString) == .success } ?? false
            try? await Task.sleep(for: .seconds(0.6))
            return ok
        }
        func check(_ what: String, _ name: String, _ works: () -> Bool) async { let found = await press(name); print("CLICK \(found && works() ? "ok  " : "FAIL") \(what)\(found ? "" : " (button not found)")") }
        func go(_ s: AppSection) async { store.section = s; try? await Task.sleep(for: .seconds(0.5)) }

        await go(.home)
        await check("score explanation opens", "Security score") { NSApp.windows.contains { $0.isVisible && $0 != window && String(describing: type(of: $0)).contains("Popover") } }
        if let pop = NSApp.windows.first(where: { String(describing: type(of: $0)).contains("Popover") }) { save(pop, "Extra-dark-score"); pop.close() }
        await check("fix first opens the checklist", "Krona Savings") { store.section == .move }
        let before = store.insights.moveProgress
        await check("ticking a step moves progress", "Mark Change the password as done") { store.insights.moveProgress > before }
        await go(.accounts)
        await check("add account opens the editor", "Add account") { store.editingAccount != nil }
        await check("cancel closes it", "Cancel") { store.editingAccount == nil }
        await go(.passwords)
        await check("copy password reaches the clipboard", "Copy password for Fjord Bank") { Clipboard.demo.string(forType: .string)?.count == 20 }
        Clipboard.shared.clearIfOurs()
        await check("show password", "Show password for Nordic Stream") { true }
        save(window, "Extra-dark-password-shown")
        await check("hide password", "Hide password") { true }
        await check("reuse check runs", "Check for reuse") { store.toast != nil }
        await go(.subscriptions)
        await check("subscription opens", "Tune Box") { store.selectedSubscription != nil }
        save(window, "Extra-dark-subscription-open")
        await check("pause a subscription", "Pause") { store.data.subscriptions.contains { $0.service == "Tune Box" && $0.status == .paused } }
        await check("next month", "Next month") { true }
        await go(.settings)
        await check("theme editor opens", "New theme") { store.themes.preview != nil }
        if let sheet = window.attachedSheet { save(sheet, "Extra-dark-theme-editor") }
        await check("theme saves", "Save theme") { store.themes.custom.count == 1 }
        store.themes.selectedID = ThemeSpec.miami.id
        await check("demo data can be removed", "Remove demo data") { store.data.accounts.isEmpty && store.data.subscriptions.isEmpty }
        for section in AppSection.allCases { await go(section); save(window, "Empty-\(section.rawValue)") }
        store.undo?.undo()
        print("CLICK \(store.data.accounts.count == 12 ? "ok  " : "FAIL") undo brings the demo data back")
        await check("quick search opens", "Quick search") { store.showPalette }
        store.showPalette = false
    }

    /// Asks the app the same questions VoiceOver does, and prints every control that has no name.
    static func nameCheck(_ screen: String) async {
        let result = { () -> String in
            func ask(_ e: AXUIElement, _ name: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil }
            let wanted: Set<String> = ["AXButton", "AXCheckBox", "AXPopUpButton", "AXMenuButton", "AXTextField", "AXSlider", "AXRadioButton", "AXLink"]
            var controls = 0, unnamed: [String] = [], menus: [String] = []
            func walk(_ e: AXUIElement, _ depth: Int) {
                guard depth < 80 else { return }
                let role = ask(e, "AXRole") as? String ?? "", sub = ask(e, "AXSubrole") as? String ?? ""
                // Window buttons and scroll bar arrows are named by macOS.
                if wanted.contains(role), !["Close", "FullScreen", "Minimize", "Increment", "Decrement"].contains(where: sub.contains) {
                    controls += 1
                    let titled = ask(e, "AXTitleUIElement").flatMap { ask($0 as! AXUIElement, "AXValue") as? String }
                    let name = [ask(e, "AXDescription") as? String, ask(e, "AXTitle") as? String, titled, ask(e, "AXPlaceholderValue") as? String].compactMap { $0 }.first { !$0.isEmpty }
                    if name == nil { unnamed.append(role) }
                    if role == "AXMenuButton" { menus.append(name ?? "-") }
                }
                for child in ask(e, "AXChildren") as? [AXUIElement] ?? [] { walk(child, depth + 1) }
            }
            for window in ask(AXUIElementCreateApplication(getpid()), "AXWindows") as? [AXUIElement] ?? [] { walk(window, 0) }
            return "\(controls) controls, \(unnamed.count) without a name \(unnamed), menus \(menus)"
        }()
        print("NAMES \(screen): \(result)")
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
