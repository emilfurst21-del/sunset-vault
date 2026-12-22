import XCTest
@testable import SunsetVault

@MainActor
final class PaletteTests: XCTestCase {
    func testFindsAccountsAndActions() async {
        Gate.skipForDemo = true
        let suite = "test-\(UUID().uuidString)"
        let store = AppStore(folder: FileManager.default.temporaryDirectory.appending(path: suite), storage: MemoryStorage(), keys: .test, defaults: UserDefaults(suiteName: suite)!)
        await store.finishSetup(emails: [], demo: true)
        XCTAssertEqual(Set(Palette.results("", store).map(\.id)).count, Palette.results("", store).count)
        XCTAssertFalse(Palette.results("", store).contains { $0.title == "Fjord Bank" })
        let found = Palette.results("fjord", store)
        XCTAssertEqual(found.first?.title, "Fjord Bank")
        found[0].run(store)
        XCTAssertEqual(store.section, .accounts); XCTAssertEqual(store.account(store.selectedAccount)?.service, "Fjord Bank")
        XCTAssertEqual(Palette.results("back make", store).first?.id, "backup")
        XCTAssertTrue(Palette.results("zzzz", store).isEmpty)
        Palette.results("lock sunset", store)[0].run(store)
        XCTAssertEqual(store.phase, .locked)
    }
}
