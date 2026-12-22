import XCTest
@testable import SunsetVault

@MainActor
final class PasswordTests: XCTestCase {
    func testEveryChosenKindIsAlwaysThere() {
        for length in [8, 20, 64] {
            for _ in 0..<200 {
                let p = PasswordRecipe(length: length).make()
                XCTAssertEqual(p.count, length)
                XCTAssertTrue(p.contains(where: \.isUppercase) && p.contains(where: \.isLowercase) && p.contains(where: \.isNumber) && p.contains { !$0.isLetter && !$0.isNumber })
            }
        }
        XCTAssertTrue(PasswordRecipe(length: 40, upper: false, lower: false, symbols: false).make().allSatisfy(\.isNumber))
        XCTAssertEqual(PasswordRecipe(length: 1).make().count, 8)
        XCTAssertEqual(PasswordRecipe(length: 9999).make().count, 64)
        XCTAssertEqual(PasswordRecipe(upper: false, lower: false, digits: false, symbols: false).make().count, 20)
    }
    func testLookAlikesAndNoRepeats() {
        XCTAssertFalse((0..<300).map { _ in PasswordRecipe(length: 64, easyToRead: true).make() }.joined().contains { "0O1lI|".contains($0) })
        XCTAssertEqual(Set((0..<2000).map { _ in PasswordRecipe().make() }).count, 2000)
    }
    /// With 14 symbols, 20,000 draws should land near the same count each. A biased generator would not.
    func testSpreadIsEven() {
        let text = (0..<400).map { _ in PasswordRecipe(length: 50, upper: false, lower: false, symbols: false).make() }.joined()
        for digit in "0123456789" { XCTAssertEqual(Double(text.filter { $0 == digit }.count), 2000, accuracy: 300) }
    }
    func testStrengthOrder() {
        for weak in ["", "aaaaaaaaaaaaaaaa", "12345678901234", "password", "Password123", "qwerty"] { XCTAssertLessThan(PasswordStrength(weak).level, 2, weak) }
        XCTAssertGreaterThanOrEqual(PasswordStrength(PasswordRecipe().make()).level, 3)
        XCTAssertEqual(PasswordStrength(PasswordRecipe(length: 32).make()).level, 4)
    }
    func testClipboardClearsOnlyItsOwnText() async throws {
        let board = NSPasteboard(name: .init("sunset-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let clip = Clipboard(board)
        clip.copySecret("fake", seconds: 0.1)
        XCTAssertEqual(board.string(forType: .string), "fake")
        try await Task.sleep(for: .seconds(0.4))
        XCTAssertNil(board.string(forType: .string))
        clip.copySecret("fake", seconds: 0.1)
        board.clearContents(); board.setString("something else", forType: .string)
        try await Task.sleep(for: .seconds(0.4))
        XCTAssertEqual(board.string(forType: .string), "something else")
    }
    func testChangeUndoAndReuse() async throws {
        Gate.skipForDemo = true
        let suite = "test-\(UUID().uuidString)"
        let store = AppStore(folder: FileManager.default.temporaryDirectory.appending(path: suite), storage: MemoryStorage(), keys: .test, defaults: UserDefaults(suiteName: suite)!)
        await store.finishSetup(emails: [], demo: true)
        let undo = UndoManager(); undo.groupsByEvent = false; store.undo = undo
        let bank = store.data.accounts[0], other = store.data.accounts[1]
        let first = try await store.revealPassword(for: bank, reason: "")
        undo.beginUndoGrouping(); XCTAssertTrue(store.setPassword("fake-new", for: bank)); undo.endUndoGrouping()
        var now = try await store.revealPassword(for: bank, reason: "")
        XCTAssertEqual(now, "fake-new")
        undo.undo()
        now = try await store.revealPassword(for: bank, reason: "")
        XCTAssertEqual(now, first)
        undo.redo()
        now = try await store.revealPassword(for: bank, reason: "")
        XCTAssertEqual(now, "fake-new")
        undo.beginUndoGrouping(); store.setPassword("fake-new", for: other); undo.endUndoGrouping()
        undo.beginUndoGrouping(); await store.checkReuse(); undo.endUndoGrouping()
        XCTAssertTrue(store.account(bank.id)!.passwordReused && store.account(other.id)!.passwordReused)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(store.data), as: UTF8.self).contains("fake-new"))
    }
}
