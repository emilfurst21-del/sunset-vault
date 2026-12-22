import LocalAuthentication
import XCTest
@testable import SunsetVault

/// Every password here is made up.
@MainActor
final class BackupTests: XCTestCase {
    private let password = "fake backup phrase å 1"
    private func sample() -> BackupContents {
        var vault = VaultData(); DemoData.add(to: &vault)
        for i in vault.accounts.indices { vault.accounts[i].hasPassword = i < 2 }
        return BackupContents(created: Date(timeIntervalSince1970: 1_800_000_000), vault: vault,
                              passwords: [vault.accounts[0].id: "FINDME-1", vault.accounts[1].id: "FINDME-å🔑"], themes: [])
    }
    private func makeStore(_ storage: MemoryStorage = MemoryStorage()) -> AppStore {
        Gate.skipForDemo = true
        let suite = "test-\(UUID().uuidString)"
        return AppStore(folder: FileManager.default.temporaryDirectory.appending(path: suite), storage: storage, keys: .test, defaults: UserDefaults(suiteName: suite)!)
    }
    private func all(_ store: AppStore) throws -> [UUID: String] { try store.secure.passwords(for: store.data.accounts.map(\.id), LAContext()) }

    func testRoundTripAndNothingReadable() throws {
        let c = sample(), file = try Backup.seal(c, password: password)
        XCTAssertEqual(try Backup.open(file, password: password), c)
        XCTAssertNil(file.range(of: Data("FINDME".utf8)))
        XCTAssertNil(file.range(of: Data("Fjord".utf8)))
        XCTAssertNotEqual(file, try Backup.seal(c, password: password), "Every backup needs its own salt")
        // The same å typed as two code points still opens it.
        XCTAssertEqual(try Backup.open(file, password: password.decomposedStringWithCanonicalMapping), c)
    }

    func testWrongPasswordAndDamage() throws {
        let file = try Backup.seal(sample(), password: password, rounds: 100_000)
        func expect(_ data: Data, _ p: String, _ e: BackupError, line: UInt = #line) {
            XCTAssertThrowsError(try Backup.open(data, password: p), line: line) { XCTAssertEqual($0 as? BackupError, e, line: line) }
        }
        expect(file, password + "x", .wrongPassword)
        expect(file, "", .wrongPassword)
        for i in [10, 45, file.count / 2, file.count - 1] { var bad = file; bad[i] ^= 1; expect(bad, password, .wrongPassword) }
        expect(file.dropLast(5), password, .wrongPassword)
        expect(file.prefix(30), password, .notABackup)
        expect(Data("hello".utf8), password, .notABackup)
        var newer = file; newer[4] = 9; expect(newer, password, .newerFormat)
        var slow = file; slow[5] = 0xFF; expect(slow, password, .notABackup)
        var weak = file; weak[5] = 0; weak[6] = 0; weak[7] = 0; weak[8] = 1; expect(weak, password, .notABackup)
    }

    func testStrangeContentsAreRefused() throws {
        var twice = sample(); twice.vault.accounts.append(twice.vault.accounts[0])
        XCTAssertThrowsError(try Backup.open(Backup.seal(twice, password: password, rounds: 100_000), password: password)) { XCTAssertEqual($0 as? BackupError, .damaged) }
        var future = sample(); future.vault.format = 99
        XCTAssertThrowsError(try Backup.open(Backup.seal(future, password: password, rounds: 100_000), password: password)) { XCTAssertEqual($0 as? BackupError, .newerFormat) }
        var stray = sample(); stray.passwords[UUID()] = "x"
        XCTAssertEqual(try Backup.open(Backup.seal(stray, password: password, rounds: 100_000), password: password).passwords.count, 2)
    }

    func testBackUpHereRestoreOnAnotherMac() async throws {
        let old = makeStore(); await old.finishSetup(emails: [], demo: true)
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".sunsetvault")
        defer { try? FileManager.default.removeItem(at: url) }
        let saved = await old.makeBackup(password: password, to: url)
        XCTAssertTrue(saved); XCTAssertNotNil(old.prefs.lastBackup)

        let new = makeStore()
        XCTAssertEqual(new.phase, .welcome)
        let restored = await new.restore(try Backup.open(Data(contentsOf: url), password: password))
        XCTAssertTrue(restored)
        XCTAssertEqual(new.data, old.data)
        XCTAssertEqual(try all(new), try all(old))
        XCTAssertFalse(try all(new).isEmpty)
        new.lock(); await new.unlock()
        XCTAssertEqual(new.data, old.data)
        XCTAssertEqual(try all(new), try all(old))
    }

    func testRestoreOverDataAndUndo() async throws {
        let store = makeStore(); await store.finishSetup(emails: [], demo: true)
        let before = store.data, passwords = try all(store), c = sample()
        let ok = await store.restore(c)
        XCTAssertTrue(ok); XCTAssertEqual(store.data, c.vault); XCTAssertEqual(try all(store), c.passwords); XCTAssertTrue(store.canUndoRestore)
        store.lock(); await store.unlock()
        XCTAssertTrue(store.canUndoRestore)
        await store.undoRestore()
        XCTAssertEqual(store.data, before); XCTAssertEqual(try all(store), passwords); XCTAssertFalse(store.canUndoRestore)
    }

    func testFailedRestoreChangesNothing() async throws {
        let storage = MemoryStorage(), store = makeStore(storage); await store.finishSetup(emails: [], demo: true)
        let before = store.data, passwords = try all(store)
        storage.failNextSave = true
        let ok = await store.restore(sample())
        XCTAssertFalse(ok); XCTAssertNotNil(store.errorText)
        XCTAssertEqual(store.data, before); XCTAssertEqual(try all(store), passwords)
        store.lock(); await store.unlock()
        XCTAssertEqual(store.data, before); XCTAssertEqual(try all(store), passwords)
    }

    func testLockingDuringTheRestorePromptChangesNothing() async throws {
        let store = makeStore(); await store.finishSetup(emails: [], demo: true)
        let before = store.data, passwords = try all(store)
        Gate.whileAsking = { store.lock() }
        let ok = await store.restore(sample())
        Gate.whileAsking = nil
        XCTAssertFalse(ok); XCTAssertEqual(store.phase, .locked)
        await store.unlock()
        XCTAssertEqual(store.data, before); XCTAssertEqual(try all(store), passwords)
        store.lock()
        let locked = await store.restore(sample())
        XCTAssertFalse(locked, "A healthy locked vault can't be replaced")
    }

    func testFailedSecondRestoreKeepsTheFirstUndo() async throws {
        let storage = MemoryStorage(), store = makeStore(storage); await store.finishSetup(emails: [], demo: true)
        let before = store.data, passwords = try all(store)
        _ = await store.restore(sample())
        storage.failNextSave = true
        let ok = await store.restore(sample())
        XCTAssertFalse(ok)
        await store.undoRestore()
        XCTAssertEqual(store.data, before); XCTAssertEqual(try all(store), passwords)
    }

    func testFailedRescueKeepsTheOldFileAndKey() async throws {
        let storage = MemoryStorage(), store = makeStore(storage); await store.finishSetup(emails: [], demo: true)
        store.lock()
        let bad = Data("SVLT1garbage".utf8), ring = storage.data
        try bad.write(to: store.secure.file)
        await store.unlock()
        storage.failNextSave = true
        let ok = await store.restore(sample())
        XCTAssertFalse(ok); XCTAssertEqual(storage.data, ring); XCTAssertEqual(try Data(contentsOf: store.secure.file), bad)
        XCTAssertEqual(store.phase, .locked)
    }

    func testWeakBackupPasswordsAreRefused() {
        for weak in ["", "short1!", "password123", "aaaaaaaaaaaaaaaa", "1234567890"] { XCTAssertFalse(Backup.accepts(weak), weak) }
        XCTAssertTrue(Backup.accepts("violet harbor 27 lamps"))
    }

    func testDamagedVaultCanBeRescued() async throws {
        let store = makeStore(); await store.finishSetup(emails: [], demo: true)
        store.lock()
        try Data("SVLT1garbage".utf8).write(to: store.secure.file)
        await store.unlock()
        XCTAssertEqual(store.phase, .locked); XCTAssertTrue(store.needsRescue)
        let ok = await store.restore(sample())
        XCTAssertTrue(ok); XCTAssertEqual(store.phase, .unlocked); XCTAssertFalse(store.needsRescue)
        let kept = try FileManager.default.contentsOfDirectory(atPath: store.secure.folder.path).filter { $0.hasPrefix("vault-unreadable") }
        XCTAssertEqual(kept.count, 1)
        await store.eraseEverything()
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: store.secure.folder.path).filter { $0.hasPrefix("vault") }.isEmpty)
    }
}
