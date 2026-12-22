import Foundation

struct ScorePart: Identifiable {
    let id: String
    let name: String
    let points: Int
    let max: Int
    let explanation: String
}

struct Fix: Identifiable {
    enum Kind { case moveEmail, turnOnTwoFactor, reusedPassword, weakPassword, oldPassword }
    let account: Account
    let kind: Kind
    var stepsLeft = 0
    var stepsTotal = 0
    var id: String { "\(account.id)-\(kind)" }
    var title: String {
        switch kind {
        case .moveEmail: stepsLeft == 1 ? String(localized: "1 step left to move it") : String(localized: "\(stepsLeft) steps left to move it")
        case .turnOnTwoFactor: String(localized: "Turn on two-factor")
        case .reusedPassword: String(localized: "Stop reusing this password")
        case .weakPassword: String(localized: "Choose a stronger password")
        case .oldPassword: String(localized: "Change the password, it is older than the hack")
        }
    }
}

/// Everything the app works out from the saved data: move progress, score and what to fix.
struct Insights {
    let accounts: [Account]
    let emails: [UUID: EmailAddress]

    init(_ data: VaultData) {
        accounts = data.accounts.filter { !$0.isArchived }
        emails = Dictionary(uniqueKeysWithValues: data.emails.map { ($0.id, $0) })
    }

    func email(of account: Account) -> EmailAddress? { account.emailID.flatMap { emails[$0] } }
    func onUnsafeEmail(_ account: Account) -> Bool { email(of: account)?.label.needsMove ?? false }

    // MARK: Moving

    func steps(for account: Account) -> [MoveStep] {
        MoveStep.allCases.filter { $0 != .changePassword || account.signIn == .password }
    }
    func isDone(_ step: MoveStep, _ account: Account) -> Bool {
        switch step {
        case .changeEmail: account.emailID != nil && !onUnsafeEmail(account)
        case .twoFactor: account.twoFactor != .off
        default: account.moveSteps.contains(step)
        }
    }
    func isMoved(_ account: Account) -> Bool { steps(for: account).allSatisfy { isDone($0, account) } }

    /// Accounts on an old or compromised email, plus the ones already moved off it. Most important first.
    var moving: [Account] {
        accounts.filter { onUnsafeEmail($0) || $0.movingFrom != nil }
            .sorted { ($0.category.importance, $0.service.lowercased()) < ($1.category.importance, $1.service.lowercased()) }
    }
    var movedCount: Int { moving.filter(isMoved).count }
    /// Counts single steps, so progress moves with every box you tick.
    var moveProgress: Double {
        let list = moving
        guard !list.isEmpty else { return 0 }
        let all = list.reduce(0) { $0 + steps(for: $1).count }
        let done = list.reduce(0) { sum, a in sum + steps(for: a).filter { isDone($0, a) }.count }
        return Double(done) / Double(all)
    }

    // MARK: Score

    /// True when the password was last changed before the hack on the email it used.
    func isOlderThanHack(_ account: Account) -> Bool {
        guard account.signIn == .password,
              let hacked = (account.movingFrom ?? account.emailID).flatMap({ emails[$0]?.compromisedSince }) else { return false }
        return (account.passwordChanged ?? .distantPast) < hacked
    }

    var scoreParts: [ScorePart] {
        func part(_ id: String, _ name: String, _ max: Int, _ relevant: [Account], _ good: (Account) -> Bool, _ text: (Int, Int) -> String) -> ScorePart {
            let ok = relevant.filter(good).count
            let share = relevant.isEmpty ? 1 : Double(ok) / Double(relevant.count)
            return ScorePart(id: id, name: name, points: Int((share * Double(max)).rounded()), max: max,
                             explanation: relevant.isEmpty ? String(localized: "Nothing to check yet, so you get full points") : text(ok, relevant.count))
        }
        return [
            part("email", String(localized: "Safe email"), 35, accounts, { !onUnsafeEmail($0) }) {
                String(localized: "\($0) of \($1) accounts are off old or compromised emails") },
            part("twoFactor", String(localized: "Two-factor"), 30, accounts, { $0.twoFactor != .off }) {
                String(localized: "\($0) of \($1) accounts ask for a second proof") },
            part("passwords", String(localized: "Strong and unique passwords"), 20, accounts.filter(\.hasPassword),
                 { ($0.passwordStrength ?? 0) >= 3 && !$0.passwordReused }) {
                String(localized: "\($0) of \($1) saved passwords are strong and used once") },
            part("changed", String(localized: "Changed since the hack"), 15,
                 accounts.filter { a in a.signIn == .password && (a.movingFrom ?? a.emailID).flatMap { emails[$0]?.compromisedSince } != nil },
                 { !isOlderThanHack($0) }) {
                String(localized: "\($0) of \($1) passwords were changed after your email was hacked") },
        ]
    }
    /// Nil until there is something to score.
    var score: Int? { accounts.isEmpty ? nil : scoreParts.reduce(0) { $0 + $1.points } }

    // MARK: Fix first

    /// One entry per account, its most urgent problem, in the order worth doing them.
    var fixes: [Fix] {
        accounts.compactMap { a -> Fix? in
            if onUnsafeEmail(a) { return Fix(account: a, kind: .moveEmail, stepsLeft: steps(for: a).filter { !isDone($0, a) }.count, stepsTotal: steps(for: a).count) }
            if a.category.isImportant && a.twoFactor == .off { return Fix(account: a, kind: .turnOnTwoFactor) }
            if a.passwordReused { return Fix(account: a, kind: .reusedPassword) }
            if isOlderThanHack(a) { return Fix(account: a, kind: .oldPassword) }
            if a.hasPassword, (a.passwordStrength ?? 4) < 2 { return Fix(account: a, kind: .weakPassword) }
            return nil
        }
        .sorted { ($0.account.category.importance, order($0.kind), $0.account.service.lowercased())
                < ($1.account.category.importance, order($1.kind), $1.account.service.lowercased()) }
    }
    private func order(_ kind: Fix.Kind) -> Int {
        switch kind { case .moveEmail: 0; case .turnOnTwoFactor: 1; case .reusedPassword: 2; case .oldPassword: 3; case .weakPassword: 4 }
    }
}
