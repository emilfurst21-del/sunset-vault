import XCTest
@testable import SunsetVault

final class ReminderTests: XCTestCase {
    private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Stockholm")!; return c }()
    private func d(_ m: Int, _ day: Int, _ h: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: m, day: day, hour: h))! }

    func testTimingAndSwitches() {
        let subs = [Subscription(service: "Tune Box", price: 119, period: .yearly, renewal: d(6, 20)),
                    Subscription(service: "Arcade Plus", price: 99, period: .yearly, renewal: d(6, 10), trialEnds: d(6, 10))]
        func plan(_ r: Bool, _ t: Bool, now: Date) -> [PlannedReminder] {
            Reminders.plan(subs, renewals: r, trials: t, daysBefore: 3, hideNames: false, now: now, calendar: cal)
        }
        XCTAssertEqual(plan(true, true, now: d(6, 1)).map(\.date), [d(6, 7, 9), d(6, 17, 9)])
        XCTAssertEqual(plan(false, true, now: d(6, 1)).count, 1)
        XCTAssertTrue(plan(false, false, now: d(6, 1)).isEmpty)
        // Tune Box's 9 o'clock has just passed, so only next year's Arcade Plus renewal is left.
        let nextYear = cal.date(from: DateComponents(year: 2027, month: 6, day: 7, hour: 9))!
        XCTAssertEqual(plan(true, false, now: d(6, 17, 10)).map(\.date), [nextYear])
    }

    func testHiddenNamesAndLimit() {
        let subs = (0..<20).map { Subscription(service: "Secret \($0)", price: 77, period: .weekly, renewal: d(6, 2)) }
        let plan = Reminders.plan(subs, renewals: true, trials: true, daysBefore: 1, hideNames: true, now: d(6, 1), calendar: cal)
        XCTAssertLessThanOrEqual(plan.count, Reminders.limit)
        XCTAssertFalse(plan.isEmpty)
        XCTAssertFalse(plan.contains { ($0.title + $0.body).contains("Secret") || ($0.title + $0.body).contains("77") })
    }
}
