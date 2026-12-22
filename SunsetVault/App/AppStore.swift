import LocalAuthentication
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case home, accounts, move, passwords, subscriptions, family, settings
    var id: String { rawValue }
    var label: String {
        switch self {
        case .home: String(localized: "Home")
        case .accounts: String(localized: "Accounts")
        case .move: String(localized: "Move checklist")
        case .passwords: String(localized: "Passwords")
        case .subscriptions: String(localized: "Subscriptions")
        case .family: String(localized: "Family")
        case .settings: String(localized: "Settings")
        }
    }
    var symbol: String {
        switch self {
        case .home: "sun.horizon"
        case .accounts: "person.crop.rectangle"
        case .move: "checklist"
        case .passwords: "key"
        case .subscriptions: "calendar"
        case .family: "person.2"
        case .settings: "gearshape"
        }
    }
}

/// Small choices that are not private, so they work before unlocking.
@MainActor @Observable
final class Preferences {
    @ObservationIgnored let defaults: UserDefaults
    var autoLockMinutes: Int { didSet { defaults.set(autoLockMinutes, forKey: "autoLockMinutes") } }

    var renewalReminders: Bool { didSet { defaults.set(renewalReminders, forKey: "renewalReminders") } }
    var trialReminders: Bool { didSet { defaults.set(trialReminders, forKey: "trialReminders") } }
    var reminderDays: Int { didSet { defaults.set(reminderDays, forKey: "reminderDays") } }
    /// Hides service names and prices in notifications and the menu bar.
    var hideNames: Bool { didSet { defaults.set(hideNames, forKey: "hideNames") } }
    var showInMenuBar: Bool { didSet { defaults.set(showInMenuBar, forKey: "showInMenuBar") } }
    var lastBackup: Date? { didSet { defaults.set(lastBackup, forKey: "lastBackup") } }

    init(_ defaults: UserDefaults) {
        self.defaults = defaults
        renewalReminders = defaults.bool(forKey: "renewalReminders")
        trialReminders = defaults.bool(forKey: "trialReminders")
        reminderDays = defaults.object(forKey: "reminderDays") as? Int ?? 3
        hideNames = defaults.bool(forKey: "hideNames")
        showInMenuBar = defaults.object(forKey: "showInMenuBar") as? Bool ?? true
        lastBackup = defaults.object(forKey: "lastBackup") as? Date
        autoLockMinutes = defaults.object(forKey: "autoLockMinutes") as? Int ?? 5
    }
    func eraseAll() {
        for key in defaults.dictionaryRepresentation().keys where !key.hasPrefix("NS") && !key.hasPrefix("Apple") { defaults.removeObject(forKey: key) }
        autoLockMinutes = 5; renewalReminders = false; trialReminders = false; reminderDays = 3; hideNames = false; showInMenuBar = true; lastBackup = nil
    }
}

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var canUndo = false
}

@MainActor @Observable
final class AppStore {
    enum Phase { case welcome, locked, unlocked }

    private(set) var phase: Phase
    private(set) var data = VaultData()
    var section: AppSection = .home
    var selectedAccount: UUID?
    /// The account being added or edited, if the editor is open.
    var editingAccount: Account?
    var editingSubscription: Subscription?
    var editingPassword: PasswordDraft?
    var transfer: Transfer?
    var selectedSubscription: UUID?
    var showPalette = false
    var hasOpenSheet: Bool { editingAccount != nil || editingSubscription != nil || editingPassword != nil || transfer != nil }
    /// Only the next renewal is remembered while locked, for the menu bar.
    private(set) var nextEvent: BillingEvent?
    var toast: Toast?
    var errorText: String?

    let themes: ThemeStore
    let prefs: Preferences
    @ObservationIgnored let secure: SecureStore
    @ObservationIgnored weak var undo: UndoManager?
    @ObservationIgnored private var lastActivity = Date.now
    @ObservationIgnored private var isUnlocking = false
    /// The saved data or its key can't be read, so the lock screen offers a restore.
    private(set) var needsRescue = false
    private(set) var canUndoRestore = false

    init(folder: URL, storage: KeyringStorage, keys: DeviceKeys, defaults: UserDefaults) {
        secure = SecureStore(folder: folder, storage: storage, keys: keys)
        themes = ThemeStore(folder: folder, defaults: defaults)
        prefs = Preferences(defaults)
        phase = secure.exists ? .locked : .welcome
    }

    static func standard() -> AppStore {
        AppStore(folder: URL.applicationSupportDirectory.appending(path: "Sunset Vault"), storage: KeychainStorage(), keys: .enclave, defaults: .standard)
    }

    var insights: Insights { Insights(data) }

    // MARK: Locking

    /// Finishes the welcome. Nothing is written until Touch ID or the Mac password has worked once.
    func finishSetup(emails: [EmailAddress], demo: Bool) async {
        await attempt {
            _ = try await Gate.approve(String(localized: "protect your new vault"))
            var fresh = VaultData()
            fresh.emails = emails
            if demo { DemoData.add(to: &fresh) }
            var fake: [UUID: String] = [:]
            if demo {
                fake = DemoData.passwords(for: fresh)
                for i in fresh.accounts.indices {
                    guard let password = fake[fresh.accounts[i].id] else { continue }
                    fresh.accounts[i].hasPassword = true
                    fresh.accounts[i].passwordStrength = PasswordStrength(password).level
                    fresh.accounts[i].passwordReused = fake.values.filter { $0 == password }.count > 1
                }
            }
            try secure.create(with: fresh, passwords: fake)
            data = fresh
            unlocked()
        }
    }

    func unlock() async {
        guard phase == .locked, !isUnlocking else { return }
        isUnlocking = true
        defer { isUnlocking = false }
        await attempt {
            let approval = try await Gate.approve(String(localized: "open Sunset Vault"))
            do { data = try secure.unlock(approval) } catch let error as VaultError {
                needsRescue = error == .damagedVault || error == .keyMissing
                throw error
            }
            unlocked()
        }
    }

    private func unlocked() {
        lastActivity = .now
        phase = .unlocked
        needsRescue = false
        canUndoRestore = secure.canUndoRestore
        cleanUpPasswords()
        refreshReminders()
    }

    func lock() {
        guard phase == .unlocked else { return }
        cleanUpPasswords()
        Clipboard.shared.clearIfOurs()
        undo?.removeAllActions(withTarget: self)
        secure.lock()
        data = VaultData()
        toast = nil; errorText = nil; selectedAccount = nil; editingAccount = nil; editingSubscription = nil; editingPassword = nil; transfer = nil; selectedSubscription = nil; showPalette = false
        themes.preview = nil
        phase = .locked
    }

    /// Passwords of deleted accounts stay until here, so a delete can be undone.
    private func cleanUpPasswords() {
        do { try secure.keepOnly(Set(data.accounts.map(\.id))) } catch { errorText = error.localizedDescription }
    }

    func noteActivity() { lastActivity = .now }
    func lockIfIdle(now: Date = .now) {
        if prefs.autoLockMinutes > 0, now.timeIntervalSince(lastActivity) >= Double(prefs.autoLockMinutes) * 60 { lock() }
    }

    // MARK: Changing data

    /// The only way data changes: saved at once, and undoable from the Edit menu.
    @discardableResult
    func change(_ name: String, toast showToast: Bool = false, _ edit: (inout VaultData) -> Void) -> Bool {
        var new = data
        edit(&new)
        guard new != data else { return true }
        guard replace(with: new, undoName: name) else { return false }
        if showToast { show(Toast(text: name, canUndo: true)) }
        return true
    }

    private func replace(with new: VaultData, undoName: String) -> Bool {
        let old = data
        do { try secure.save(new) } catch {
            errorText = String(localized: "Your change could not be saved. \(error.localizedDescription)")
            return false
        }
        data = new
        undo?.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated { _ = store.replace(with: old, undoName: undoName) }
        }
        undo?.setActionName(undoName)
        refreshReminders()
        return true
    }

    func show(_ new: Toast) {
        toast = new
        let id = new.id
        Task {
            try? await Task.sleep(for: .seconds(new.canUndo ? 7 : 4))
            if toast?.id == id { toast = nil }
        }
        AccessibilityNotification.Announcement(new.text).post()
    }

    /// Runs something that can fail and shows a clear message. Cancelling Touch ID is not an error.
    func attempt(_ work: () async throws -> Void) async {
        do { try await work() } catch {
            if !Gate.wasCancelled(error) { errorText = error.localizedDescription }
        }
    }

    // MARK: Accounts

    func account(_ id: UUID?) -> Account? { data.accounts.first { $0.id == id } }
    func open(_ account: Account) { selectedAccount = account.id; section = .accounts }
    func open(_ sub: Subscription) { selectedSubscription = sub.id; section = .subscriptions }

    @discardableResult
    func save(_ account: Account) -> Bool {
        let isNew = self.account(account.id) == nil
        let name = isNew ? String(localized: "Added \(account.service)") : String(localized: "Changed \(account.service)")
        return change(name) { data in
            var new = account
            if let i = data.accounts.firstIndex(where: { $0.id == account.id }) {
                data.trackMove(&new, from: data.accounts[i].emailID)
                data.accounts[i] = new
            } else { data.accounts.append(new) }
        }
    }
    func setArchived(_ account: Account, _ archived: Bool) {
        change(archived ? String(localized: "Archived \(account.service)") : String(localized: "Restored \(account.service)"), toast: true) { data in
            if let i = data.accounts.firstIndex(where: { $0.id == account.id }) { data.accounts[i].isArchived = archived }
        }
    }
    func delete(_ account: Account) {
        change(String(localized: "Deleted \(account.service)"), toast: true) { data in
            data.accounts.removeAll { $0.id == account.id }
            for i in data.subscriptions.indices where data.subscriptions[i].accountID == account.id { data.subscriptions[i].accountID = nil }
        }
        if selectedAccount == account.id { selectedAccount = nil }
    }

    // MARK: Passwords

    /// Saves a password in the Keychain and only facts about it in the vault. Undo brings the old one back.
    @discardableResult
    func setPassword(_ password: String?, for account: Account) -> Bool {
        let old = secure.sealedPasswords([account.id])
        do {
            if let password { try secure.setPasswords([account.id: password]) } else { try secure.setSealed([account.id: nil]) }
        } catch {
            errorText = String(localized: "The password could not be saved. \(error.localizedDescription)")
            return false
        }
        let name = password == nil ? String(localized: "Removed the password for \(account.service)") : String(localized: "Saved the password for \(account.service)")
        let saved = change(name, toast: true) { data in
            guard let i = data.accounts.firstIndex(where: { $0.id == account.id }) else { return }
            data.accounts[i].hasPassword = password != nil
            data.accounts[i].passwordStrength = password.map { PasswordStrength($0).level }
            data.accounts[i].passwordReused = false
            data.accounts[i].passwordChanged = .now
            data.accounts[i].exported = nil
            data.accounts[i].lastChanged = .now
        }
        guard saved else { try? secure.setSealed(old); return false }
        registerSealedUndo(old)
        return true
    }
    private func registerSealedUndo(_ sealed: [UUID: Data?]) {
        undo?.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated {
                let now = store.secure.sealedPasswords(Array(sealed.keys))
                do { try store.secure.setSealed(sealed) } catch { store.errorText = error.localizedDescription }
                store.registerSealedUndo(now)
            }
        }
    }

    /// Always asks for Touch ID or the Mac password first.
    func revealPassword(for account: Account, reason: String) async throws -> String {
        let approval = try await Gate.approve(reason)
        guard let password = try secure.passwords(for: [account.id], approval)[account.id] else { throw VaultError.noPassword }
        return password
    }

    func copyPassword(for account: Account) async {
        await attempt {
            Clipboard.shared.copySecret(try await revealPassword(for: account, reason: String(localized: "copy the password for \(account.service)")))
            show(Toast(text: String(localized: "Copied. The clipboard is cleared in 30 seconds")))
        }
    }

    /// Compares every saved password once, and remembers only which accounts share one.
    func checkReuse() async {
        await attempt {
            let approval = try await Gate.approve(String(localized: "check for reused passwords"))
            let all = try secure.passwords(for: data.accounts.map(\.id), approval)
            let shared = Set(Dictionary(grouping: all.keys, by: { all[$0]! }).values.filter { $0.count > 1 }.flatMap { $0 })
            change(String(localized: "Checked for reused passwords")) { data in
                for i in data.accounts.indices { data.accounts[i].passwordReused = shared.contains(data.accounts[i].id) }
            }
            show(Toast(text: shared.isEmpty ? String(localized: "No passwords are used twice") : String(localized: "\(shared.count) accounts share a password")))
        }
    }

    // MARK: Import and export

    /// Adds or updates the chosen rows in one step, so one undo takes all of it back.
    func importRows(_ rows: [ImportRow]) -> Bool {
        let chosen = rows.filter { $0.action != .skip }
        guard !chosen.isEmpty else { return true }
        var new = data, passwords: [UUID: String] = [:]
        let emails = Dictionary(data.emails.map { ($0.address.lowercased(), $0.id) }, uniquingKeysWith: { a, _ in a })
        for row in chosen {
            let e = row.entry
            var account = row.action == .update ? new.accounts.first { $0.id == row.match } ?? Account() : Account()
            let isNew = !new.accounts.contains { $0.id == account.id }
            if isNew { account.service = row.service }
            if account.website.isEmpty { account.website = Account.webURL(e.url) == nil ? "" : e.url }
            if account.username.isEmpty { account.username = e.username }
            if account.emailID == nil { account.emailID = emails[e.username.lowercased()] }
            if account.notes.isEmpty { account.notes = e.notes }
            if e.hasCodes, account.twoFactor == .off { account.twoFactor = .app }
            if !e.password.isEmpty {
                passwords[account.id] = e.password
                account.hasPassword = true
                account.passwordStrength = PasswordStrength(e.password).level
                account.passwordReused = false
                // The file does not say when it was changed, so the score treats it as old.
                account.passwordChanged = nil
                account.exported = .now
            }
            account.lastChanged = .now
            if let i = new.accounts.firstIndex(where: { $0.id == account.id }) { new.accounts[i] = account } else { new.accounts.append(account) }
        }
        let old = secure.sealedPasswords(Array(passwords.keys))
        do { try secure.setPasswords(passwords) } catch {
            errorText = String(localized: "Nothing was imported. \(error.localizedDescription)")
            return false
        }
        guard change(String(localized: "Imported \(chosen.count) accounts"), toast: true, { $0 = new }) else { try? secure.setSealed(old); return false }
        registerSealedUndo(old)
        return true
    }

    /// Writes readable passwords to a file the user picked, after Touch ID or the Mac password.
    func exportCSV(_ ids: [UUID], to url: URL) async -> Bool {
        var done = false
        await attempt {
            let approval = try await Gate.approve(String(localized: "export \(ids.count) passwords to a readable file"))
            let passwords = try secure.passwords(for: ids, approval)
            let entries = data.accounts.filter { passwords[$0.id] != nil }.map { a in
                CSVEntry(title: a.service, url: Account.webURL(a.website)?.absoluteString ?? "", username: a.username, password: passwords[a.id]!, notes: a.notes)
            }
            try PasswordCSV.save(PasswordCSV.write(entries), to: url)
            change(String(localized: "Exported passwords")) { data in
                for i in data.accounts.indices where passwords[data.accounts[i].id] != nil { data.accounts[i].exported = .now }
            }
            done = true
        }
        return done
    }

    // MARK: Backup

    /// Your own data is worth reminding about, demo data is not.
    var backupIsDue: Bool {
        data.accounts.contains { !$0.isDemo } && (prefs.lastBackup ?? .distantPast) < .now.addingTimeInterval(-30 * 86_400)
    }

    /// Writes the backup, then opens it again from disk to prove that it can be restored.
    func makeBackup(password: String, to url: URL) async -> Bool {
        var done = false
        await attempt {
            let approval = try await Gate.approve(String(localized: "back up your passwords"))
            let contents = BackupContents(vault: data, passwords: try secure.passwords(for: data.accounts.map(\.id), approval), themes: themes.custom)
            try await Task.detached {
                try Backup.seal(contents, password: password).write(to: url)
                guard try Backup.open(Data(contentsOf: url), password: password) == contents else { throw BackupError.damaged }
            }.value
            prefs.lastBackup = contents.created
            done = true
        }
        return done
    }

    /// Replaces everything with the backup. The old data is kept so it can be brought back.
    func restore(_ contents: BackupContents) async -> Bool {
        var done = false
        let asked = phase
        await attempt {
            guard asked != .locked || needsRescue else { throw VaultError.locked }
            _ = try await Gate.approve(String(localized: "restore a backup"))
            // The app may have locked itself behind the prompt. Going on would replace data without a way back.
            guard phase == asked else { throw VaultError.locked }
            if phase == .unlocked { try secure.replaceAll(with: contents.vault, passwords: contents.passwords) }
            else { try secure.create(with: contents.vault, passwords: contents.passwords, replacing: true) }
            undo?.removeAllActions(withTarget: self)
            data = contents.vault
            // Themes you already have stay as they are.
            let selected = themes.selectedID
            for theme in contents.themes where !themes.all.contains(where: { $0.id == theme.id }) { try? themes.save(theme) }
            themes.selectedID = selected
            selectedAccount = nil
            unlocked()
            done = true
        }
        return done
    }

    func undoRestore() async {
        await attempt {
            _ = try await Gate.approve(String(localized: "bring back your data from before the restore"))
            data = try secure.undoRestore()
            undo?.removeAllActions(withTarget: self)
            selectedAccount = nil
            unlocked()
            show(Toast(text: String(localized: "Your data from before the restore is back")))
        }
    }

    // MARK: Subscriptions

    func save(_ sub: Subscription) -> Bool {
        change(String(localized: "Saved \(sub.service)")) { data in
            if let i = data.subscriptions.firstIndex(where: { $0.id == sub.id }) { data.subscriptions[i] = sub } else { data.subscriptions.append(sub) }
        }
    }
    func delete(_ sub: Subscription) {
        change(String(localized: "Deleted \(sub.service)"), toast: true) { $0.subscriptions.removeAll { $0.id == sub.id } }
    }

    /// Plans notifications again and updates the menu bar. Called after every change.
    func refreshReminders() {
        guard phase == .unlocked else { return }
        nextEvent = Billing.events(data.subscriptions, days: 366).first
        Reminders.schedule(Reminders.plan(data.subscriptions, renewals: prefs.renewalReminders, trials: prefs.trialReminders,
                                          daysBefore: prefs.reminderDays, hideNames: prefs.hideNames))
    }

    func removeDemoData() {
        change(String(localized: "Demo data removed"), toast: true) { DemoData.remove(from: &$0) }
    }

    func eraseEverything() async {
        await attempt {
            _ = try await Gate.approve(String(localized: "delete all your data"))
            try secure.eraseEverything()
            undo?.removeAllActions(withTarget: self)
            data = VaultData()
            nextEvent = nil
            Reminders.removeAll()
            Clipboard.shared.clearIfOurs()
            themes.eraseAll()
            prefs.eraseAll()
            section = .home
            needsRescue = false; canUndoRestore = false; transfer = nil
            phase = .welcome
        }
    }
}
