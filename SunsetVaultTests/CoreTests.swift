import CryptoKit
import LocalAuthentication
import XCTest
@testable import SunsetVault

/// All data here is made up.
final class SecureStoreTests: XCTestCase {
    private var folder: URL!
    private let storage = MemoryStorage()
    private var store: SecureStore!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        store = SecureStore(folder: folder, storage: storage, keys: .test)
        try store.create()
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func sample() -> VaultData { var d = VaultData(); DemoData.add(to: &d); return d }

    func testSaveLockUnlock() throws {
        let data = sample()
        try store.save(data)
        store.lock()
        XCTAssertThrowsError(try store.save(data))
        XCTAssertEqual(try store.unlock(LAContext()), data)
    }

    /// Setting up must never overwrite passwords that are already there.
    func testCreateRefusesToOverwrite() throws {
        let a = UUID(); try store.setPasswords([a: "fake-1"])
        let ring = storage.data
        try FileManager.default.removeItem(at: store.file)
        XCTAssertThrowsError(try SecureStore(folder: folder, storage: storage, keys: .test).create())
        XCTAssertEqual(storage.data, ring)
    }

    func testNothingReadableOnDiskOrInKeychainItem() throws {
        var data = sample()
        data.accounts[0].notes = "FINDME-NOTE"
        try store.save(data)
        try store.setPasswords([data.accounts[0].id: "FINDME-fake-password"])
        for raw in [try Data(contentsOf: store.file), storage.data!] {
            XCTAssertNil(raw.range(of: Data("FINDME".utf8)))
            XCTAssertNil(raw.range(of: Data("Fjord Bank".utf8)))
        }
    }

    func testVaultFileNeverHoldsAPassword() throws {
        // The saved model has no field for one: only facts about it.
        let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(Account(passwordStrength: 3))) as? [String: Any]).keys
        XCTAssertEqual(keys.filter { $0.lowercased().contains("password") }.sorted(), ["hasPassword", "passwordReused", "passwordStrength"])
    }

    func testPasswordRoundTripAndCleanup() throws {
        let a = UUID(), b = UUID()
        try store.setPasswords([a: "fake-å-🔑-1", b: "fake-2"])
        XCTAssertEqual(try store.passwords(for: [a, b], LAContext()), [a: "fake-å-🔑-1", b: "fake-2"])
        try store.keepOnly([b])
        XCTAssertEqual(try store.passwords(for: [a, b], LAContext()), [b: "fake-2"])
    }

    func testSwappedPasswordsAreRefused() throws {
        let a = UUID(), b = UUID()
        try store.setPasswords([a: "fake-1", b: "fake-2"])
        var ring = try PropertyListDecoder().decode(Keyring.self, from: storage.data!)
        ring.passwords[a] = ring.passwords[b]
        storage.data = try PropertyListEncoder().encode(ring)
        store.lock()
        _ = try store.unlock(LAContext())
        XCTAssertThrowsError(try store.passwords(for: [a], LAContext()))
    }

    func testDamagedFileIsReportedAndKept() throws {
        var raw = try Data(contentsOf: store.file)
        raw[raw.count - 1] ^= 1
        try raw.write(to: store.file)
        store.lock()
        XCTAssertThrowsError(try store.unlock(LAContext())) { XCTAssertEqual($0 as? VaultError, .damagedVault) }
        XCTAssertEqual(try Data(contentsOf: store.file), raw)
    }

    func testNewerFormatIsRefused() throws {
        var future = VaultData()
        future.format = VaultData.currentFormat + 1
        XCTAssertThrowsError(try SecureStore.decode(JSONEncoder().encode(future))) { XCTAssertEqual($0 as? VaultError, .newerFormat) }
    }

    /// The real Secure Enclave must refuse to open anything without the owner.
    func testEnclaveRefusesWithoutApproval() throws {
        try XCTSkipUnless(SecureEnclave.isAvailable)
        let key = try EnclaveKey.create()
        let sealed = try Sealing.seal(Data("fake".utf8), to: key.publicKey, bound: Data())
        let context = LAContext()
        context.interactionNotAllowed = true
        XCTAssertThrowsError(try key.open(sealed, bound: Data(), context: context))
    }

    func testRealKeychainItem() throws {
        let real = KeychainStorage(service: "Sunset Vault Tests \(UUID().uuidString)")
        defer { try? real.delete() }
        XCTAssertFalse(real.exists())
        try real.save(Data("one".utf8))
        try real.save(Data("two".utf8))
        XCTAssertEqual(try real.load(), Data("two".utf8))
        try real.delete()
        XCTAssertNil(try real.load())
    }
}

final class BillingTests: XCTestCase {
    private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Stockholm")!; return c }()
    private func d(_ y: Int, _ m: Int, _ day: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: day))! }

    func testTotalsPerCurrency() {
        let subs = [Subscription(price: 129), Subscription(price: 1188, period: .yearly), Subscription(price: 10, currency: "EUR", period: .quarterly),
                    Subscription(price: 5, period: .weekly), Subscription(price: 999, status: .paused), Subscription(price: 999, status: .cancelled),
                    Subscription(price: 999, trialEnds: d(2027, 1, 10))]
        let totals = Billing.yearlyTotals(subs, now: d(2026, 12, 22), calendar: cal)
        XCTAssertEqual(totals.map(\.currency), ["SEK", "EUR"])
        let paid: Decimal = 2996 // 129 a month, 1188 a year, 5 a week
        XCTAssertEqual(totals[0].amount, paid)
        XCTAssertEqual(totals[1].amount, 40)
        XCTAssertEqual(Billing.yearlyTotals(subs, now: d(2027, 1, 11), calendar: cal)[0].amount, paid + 11988)
    }

    func testMonthEndDoesNotDrift() {
        let sub = Subscription(renewal: d(2026, 1, 31))
        XCTAssertEqual(Billing.nextRenewal(of: sub, from: d(2026, 2, 1), calendar: cal), d(2026, 2, 28))
        XCTAssertEqual(Billing.nextRenewal(of: sub, from: d(2026, 3, 1), calendar: cal), d(2026, 3, 31))
        XCTAssertEqual(Billing.nextRenewal(of: sub, from: d(2028, 2, 1), calendar: cal), d(2028, 2, 29))
    }

    func testRenewalDates() {
        XCTAssertEqual(Billing.nextRenewal(of: Subscription(renewal: d(2026, 12, 22)), from: d(2026, 12, 22), calendar: cal), d(2026, 12, 22))
        XCTAssertEqual(Billing.nextRenewal(of: Subscription(renewal: d(2027, 5, 1)), from: d(2026, 12, 22), calendar: cal), d(2027, 5, 1))
        XCTAssertEqual(Billing.nextRenewal(of: Subscription(period: .yearly, renewal: d(2024, 2, 29)), from: d(2026, 1, 1), calendar: cal), d(2026, 2, 28))
        XCTAssertEqual(Billing.nextRenewal(of: Subscription(period: .weekly, renewal: d(2001, 1, 1)), from: d(2026, 12, 22), calendar: cal), d(2026, 12, 28))
        XCTAssertEqual(Billing.nextRenewal(of: Subscription(period: .quarterly, renewal: d(2026, 1, 15)), from: d(2026, 4, 16), calendar: cal), d(2026, 7, 15))
        XCTAssertEqual(Billing.nextRenewal(of: Subscription(period: .halfYearly, renewal: d(2026, 1, 15)), from: d(2026, 1, 16), calendar: cal), d(2026, 7, 15))
    }

    func testEventsIncludeTrialsOnceAndRespectWindow() {
        let trial = Subscription(service: "T", renewal: d(2026, 12, 29), trialEnds: d(2026, 12, 29))
        let weekly = Subscription(service: "W", period: .weekly, renewal: d(2026, 12, 23))
        let edge = Subscription(service: "E", renewal: d(2027, 1, 21)), late = Subscription(service: "L", renewal: d(2027, 1, 22))
        let events = Billing.events([trial, weekly, edge, late, Subscription(service: "P", renewal: d(2026, 12, 23), status: .paused)],
                                    days: 30, from: d(2026, 12, 22), calendar: cal)
        XCTAssertEqual(events.filter { $0.subscription.service == "T" }.map(\.kind), [.trialEnd])
        XCTAssertEqual(events.filter { $0.subscription.service == "W" }.count, 5)
        XCTAssertEqual(Set(events.map(\.subscription.service)), ["T", "W", "E"])
        XCTAssertEqual(events.map(\.date), events.map(\.date).sorted())
    }
}

final class InsightsTests: XCTestCase {
    func testMoveProgressScoreAndFixOrder() {
        let old = EmailAddress(address: "old@example.com", label: .compromised, compromisedSince: Date(timeIntervalSince1970: 1_000_000))
        let new = EmailAddress(address: "new@example.com")
        var bank = Account(service: "Bank", emailID: old.id, category: .money)
        let shop = Account(service: "Shop", emailID: old.id, category: .shopping)
        var data = VaultData(emails: [old, new], accounts: [shop, bank])
        XCTAssertEqual(Insights(data).moving.map(\.service), ["Bank", "Shop"])
        XCTAssertEqual(Insights(data).moveProgress, 0)
        XCTAssertEqual(Insights(data).fixes.first?.account.service, "Bank")
        XCTAssertEqual(Insights(data).score, 20)

        bank.movingFrom = old.id; bank.emailID = new.id; bank.twoFactor = .app; bank.passwordChanged = .now
        bank.moveSteps = [.changePassword, .signOutDevices, .removeRecovery]
        data.accounts = [shop, bank]
        XCTAssertTrue(Insights(data).isMoved(bank))
        XCTAssertEqual(Insights(data).movedCount, 1)
        XCTAssertEqual(Insights(data).moveProgress, 0.5)
        XCTAssertEqual(Insights(data).score, 18 + 15 + 20 + 8)
        XCTAssertNil(Insights(VaultData()).score)
        XCTAssertEqual(Insights(data).scoreParts.reduce(0) { $0 + $1.max }, 100)
    }

    func testDemoDataRemovalKeepsRealData() {
        var data = VaultData()
        data.accounts = [Account(service: "Mine")]
        data.emails = [EmailAddress(address: "mine@example.com")]
        let before = data
        DemoData.add(to: &data)
        XCTAssertGreaterThan(data.accounts.count, 5)
        DemoData.remove(from: &data)
        XCTAssertEqual(data, before)
    }

    func testOnlyWebLinks() {
        XCTAssertEqual(Account.webURL("example.com")?.absoluteString, "https://example.com")
        for bad in ["file:///etc/passwd", "javascript:alert(1)", "", "nothing", "x-apple://a.b"] { XCTAssertNil(Account.webURL(bad), bad) }
        XCTAssertEqual(Account.site("https://www.Example.com/login"), "example.com")
    }
}

final class ThemeTests: XCTestCase {
    func testRoundTripAndRejection() throws {
        let data = try ThemeSpec.miami.encoded()
        let loaded = try ThemeSpec.decode(data)
        XCTAssertEqual(loaded.sky, ThemeSpec.miami.sky)
        XCTAssertNotEqual(loaded.id, ThemeSpec.miami.id)
        func broken(_ from: String, _ to: String) -> Data { Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: from, with: to).utf8) }
        XCTAssertThrowsError(try ThemeSpec.decode(Data("hello".utf8)))
        XCTAssertThrowsError(try ThemeSpec.decode(broken("#FFB458", "red; run()")))
        XCTAssertThrowsError(try ThemeSpec.decode(broken("\"glow\" : 0.35", "\"glow\" : 99")))
        XCTAssertThrowsError(try ThemeSpec.decode(Data(count: ThemeSpec.maxFileSize + 1)))
        var bad = ThemeSpec.miami; bad.image = Data("not a picture".utf8)
        XCTAssertThrowsError(try bad.validated())
        var few = ThemeSpec.miami; few.sky = []
        XCTAssertThrowsError(try few.validated())
    }

    func testTextIsReadableInEveryBuiltInTheme() {
        for theme in ThemeSpec.builtIn {
            for dark in [true, false] {
                let look = Look(theme, dark: dark)
                for surface in [look.page, look.card, look.raised, look.sidebar] {
                    for (name, text) in [("text", look.text), ("secondary", look.secondary), ("muted", look.muted), ("accent", look.accentText), ("bad", look.bad)] {
                        XCTAssertGreaterThanOrEqual(RGB(text).contrast(RGB(surface)), 4.3, "\(theme.name) dark:\(dark) \(name)")
                    }
                }
                XCTAssertGreaterThanOrEqual(RGB(look.onAccent).contrast(theme.accent), 4.5, theme.name)
            }
        }
    }

    func testTitlesAreReadableOnEverySky() {
        for theme in ThemeSpec.builtIn { for step in 0...10 { for strip in [true, false] {
            let p = strip ? 0 : Double(step) / 10, y = strip ? 0.75 : 0.45, sky = SunsetScene.sky(theme, p, strip: strip), ink = SunsetScene.ink(theme, p, strip: strip, at: y)
            let behind = strip ? sky[2].mix(sky[3], (0.75 - 0.62) / 0.24) : sky[1].mix(sky[2], (0.45 - 0.32) / 0.30)
            XCTAssertGreaterThanOrEqual(ink.contrast(behind), 4, "\(theme.name) \(p) \(strip)")
        } } }
    }
}
