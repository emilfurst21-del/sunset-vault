import LocalAuthentication
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case home, accounts, move, family, settings
    var id: String { rawValue }
    var label: String {
        switch self {
        case .home: String(localized: "Home")
        case .accounts: String(localized: "Accounts")
        case .move: String(localized: "Move checklist")
        case .family: String(localized: "Family")
        case .settings: String(localized: "Settings")
        }
    }
    var symbol: String {
        switch self {
        case .home: "sun.horizon"
        case .accounts: "person.crop.rectangle"
        case .move: "checklist"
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

    init(_ defaults: UserDefaults) {
        self.defaults = defaults
        autoLockMinutes = defaults.object(forKey: "autoLockMinutes") as? Int ?? 5
    }
    func eraseAll() {
        for key in defaults.dictionaryRepresentation().keys where !key.hasPrefix("NS") && !key.hasPrefix("Apple") { defaults.removeObject(forKey: key) }
        autoLockMinutes = 5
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
    var toast: Toast?
    var errorText: String?

    let themes: ThemeStore
    let prefs: Preferences
    @ObservationIgnored let secure: SecureStore
    @ObservationIgnored weak var undo: UndoManager?
    @ObservationIgnored private var lastActivity = Date.now
    @ObservationIgnored private var isUnlocking = false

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
            try secure.create(with: fresh)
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
            data = try secure.unlock(approval)
            unlocked()
        }
    }

    private func unlocked() {
        lastActivity = .now
        phase = .unlocked
        cleanUpPasswords()
    }

    func lock() {
        guard phase == .unlocked else { return }
        cleanUpPasswords()
        undo?.removeAllActions(withTarget: self)
        secure.lock()
        data = VaultData()
        toast = nil; errorText = nil; selectedAccount = nil; editingAccount = nil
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

    func removeDemoData() {
        change(String(localized: "Demo data removed"), toast: true) { DemoData.remove(from: &$0) }
    }

    func eraseEverything() async {
        await attempt {
            _ = try await Gate.approve(String(localized: "delete all your data"))
            try secure.eraseEverything()
            undo?.removeAllActions(withTarget: self)
            data = VaultData()
            themes.eraseAll()
            prefs.eraseAll()
            section = .home
            phase = .welcome
        }
    }
}
