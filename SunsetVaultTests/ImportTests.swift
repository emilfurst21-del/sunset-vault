import LocalAuthentication
import XCTest
@testable import SunsetVault

/// Every password here is made up.
@MainActor
final class ImportTests: XCTestCase {
    private func read(_ text: String) throws -> [CSVEntry] { try PasswordCSV.read(Data(text.utf8)) }

    func testReadsQuotesLineBreaksAndWindowsFiles() throws {
        let text = "\u{FEFF}Title,URL,Username,Password,Notes,OTPAuth\r\n\"Shop, \"\"Best\"\"\",https://shop.example.com/,å@example.com,\"a,b\"\"c \",\"two\r\nlines\",otpauth://totp/x?secret=FAKE\r\n\r\nLast,,me,x,,"
        let rows = try read(text)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0], CSVEntry(title: "Shop, \"Best\"", url: "https://shop.example.com/", username: "å@example.com", password: "a,b\"c ", notes: "two\r\nlines", hasCodes: true))
        XCTAssertEqual(rows[1].password, "x")
    }

    func testBadFilesAreRefused() {
        func expect(_ data: Data, _ error: CSVError) { XCTAssertThrowsError(try PasswordCSV.read(data)) { XCTAssertEqual($0 as? CSVError, error) } }
        expect(Data(count: PasswordCSV.maxBytes + 1), .tooLarge)
        expect(Data([0xFF, 0xD8, 0x00, 0x10]), .notText)
        expect(Data("Title,Username,Password\nA,b,\"never closed".utf8), .damaged)
        expect(Data("Date,Amount\n1,2".utf8), .wrongColumns)
        expect(Data("Title,URL,Username,Password,Notes,OTPAuth\n".utf8), .empty)
        expect(Data(), .empty)
        expect(Data(("Title,Username,Password\n" + String(repeating: "a,b,c\n", count: PasswordCSV.maxRows + 5)).utf8), .tooLarge)
    }

    func testWhatWeWriteReadsBackTheSame() throws {
        let entries = [CSVEntry(title: "A \"quoted\", name", url: "https://a.example.com", username: "me", password: " =1+1,\"\n;' å🔑 ", notes: "x\ny"),
                       CSVEntry(title: "B", url: "", username: "", password: "p", notes: "")]
        XCTAssertEqual(try PasswordCSV.read(PasswordCSV.write(entries)), entries)
    }

    func testMatchingAndDuplicates() throws {
        let accounts = [Account(service: "Shop", website: "https://www.shop.example.com/login", username: "Me@example.com", hasPassword: true),
                        Account(service: "Bank", website: "bank.example.com"), Account(service: "Forum", username: "neo")]
        let rows = ImportRow.plan(try read("""
        Title,URL,Username,Password,Notes,OTPAuth
        shop.example.com (me@example.com),https://shop.example.com/,me@example.com,a,,
        Bank,https://bank.example.com/,me,b,,
        Forum,https://forum.example.com/,neo,c,,
        Fresh,https://fresh.example.com/,me,d,,
        Fresh,https://www.fresh.example.com/other,ME,e,,
        shop.example.com,https://shop.example.com/,someone else,f,,
        """), accounts: accounts)
        XCTAssertEqual(rows.map(\.action), [.skip, .update, .update, .add, .skip, .add])
        XCTAssertEqual(rows.map(\.match), [accounts[0].id, accounts[1].id, accounts[2].id, nil, nil, nil])
        XCTAssertEqual(rows[0].note, .hasPassword)
        XCTAssertEqual(rows[4].note, .twice)
        XCTAssertEqual(rows[0].service, "shop.example.com")
    }

    private func makeStore() async -> (AppStore, UndoManager) {
        Gate.skipForDemo = true
        let suite = "test-\(UUID().uuidString)"
        let store = AppStore(folder: FileManager.default.temporaryDirectory.appending(path: suite), storage: MemoryStorage(), keys: .test, defaults: UserDefaults(suiteName: suite)!)
        await store.finishSetup(emails: [EmailAddress(address: "old@example.com", label: .old)], demo: false)
        let undo = UndoManager(); undo.groupsByEvent = false; store.undo = undo
        return (store, undo)
    }

    func testImportSavesLinksAndUndoes() async throws {
        let (store, undo) = await makeStore()
        undo.beginUndoGrouping(); store.save(Account(service: "Bank", website: "bank.example.com", username: "keep")); undo.endUndoGrouping()
        undo.removeAllActions()
        let rows = ImportRow.plan(try read("Title,URL,Username,Password,Notes,OTPAuth\nBank,https://bank.example.com,keep,fake-1,,otpauth://x\nNew,https://new.example.com,Old@example.com,fake-2,hi,"), accounts: store.data.accounts)
        undo.beginUndoGrouping(); XCTAssertTrue(store.importRows(rows)); undo.endUndoGrouping()
        XCTAssertEqual(store.data.accounts.count, 2)
        XCTAssertEqual(store.data.accounts[0].twoFactor, .app)
        XCTAssertEqual(store.data.accounts[1].emailID, store.data.emails[0].id)
        XCTAssertEqual(store.insights.moving.count, 1)
        XCTAssertEqual(try store.secure.passwords(for: store.data.accounts.map(\.id), LAContext()).values.sorted(), ["fake-1", "fake-2"])
        let bank = store.data.accounts[0].id
        undo.undo()
        XCTAssertEqual(store.data.accounts.count, 1)
        XCTAssertFalse(store.data.accounts[0].hasPassword)
        XCTAssertTrue(try store.secure.passwords(for: [bank], LAContext()).isEmpty)
    }

    func testExportWritesAPrivateFileAndMarksAccounts() async throws {
        let (store, _) = await makeStore()
        let account = Account(service: "Bank", website: "bank.example.com", username: "me")
        store.save(account); store.setPassword("fake, \"pw\"", for: account)
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".csv")
        defer { try? FileManager.default.removeItem(at: url) }
        let ok = await store.exportCSV([account.id], to: url)
        XCTAssertTrue(ok)
        XCTAssertEqual(try PasswordCSV.read(Data(contentsOf: url)), [CSVEntry(title: "Bank", url: "https://bank.example.com", username: "me", password: "fake, \"pw\"")])
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertNotNil(store.account(account.id)?.exported)
        store.setPassword("fake-changed", for: store.account(account.id)!)
        XCTAssertNil(store.account(account.id)?.exported)
    }

    func testExportClosesAnExistingOpenFile() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".csv")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("a much longer old file that must be gone".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        try PasswordCSV.save(Data("new".utf8), to: url)
        XCTAssertEqual(try Data(contentsOf: url), Data("new".utf8))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int, 0o600)
    }

    func testLongFilesDoNotFreezeTheApp() {
        let accounts = (0..<8_000).map { Account(service: "S\($0)", website: "s\($0).example.com", username: "me") }
        let entries = (0..<8_000).map { CSVEntry(title: "S\($0)", url: "https://s\($0).example.com", username: "me", password: "x") }
        let start = Date.now
        XCTAssertEqual(ImportRow.plan(entries, accounts: accounts).filter { $0.note == .fillsIn }.count, 8_000)
        XCTAssertLessThan(Date.now.timeIntervalSince(start), 5)
    }
}
