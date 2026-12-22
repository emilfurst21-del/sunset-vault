import Foundation

/// Made-up services and addresses, removable with one button.
enum DemoData {
    static func add(to data: inout VaultData, now: Date = .now) {
        let cal = Calendar.current
        func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: cal.startOfDay(for: now))! }
        let old = EmailAddress(address: "old.inbox@example.com", label: .compromised, compromisedSince: day(-60), isDemo: true)
        let main = EmailAddress(address: "me@example.com", label: .main, isDemo: true)
        let signups = EmailAddress(address: "signups@example.com", label: .signups, isDemo: true)
        data.emails += [main, signups, old]

        func add(_ service: String, _ site: String, _ category: Category, email: EmailAddress, twoFactor: TwoFactor = .off,
                 signIn: SignInMethod = .password, from: EmailAddress? = nil, steps: Set<MoveStep> = [], changed: Int = -400,
                 favorite: Bool = false, owner: Owner = .me) -> UUID {
            let a = Account(service: service, website: site, username: email.address, emailID: email.id, twoFactor: twoFactor,
                            signIn: signIn, category: category, isFavorite: favorite, lastChanged: day(changed), owner: owner,
                            isDemo: true, movingFrom: from?.id, moveSteps: steps, passwordChanged: signIn == .password ? day(changed) : nil)
            data.accounts.append(a)
            return a.id
        }
        let all: Set<MoveStep> = [.changePassword, .signOutDevices, .removeRecovery]
        _ = add("Fjord Bank", "fjordbank.example.com", .money, email: main, twoFactor: .app, from: old, steps: all, changed: -12, favorite: true)
        _ = add("Krona Savings", "kronasavings.example.com", .money, email: old, twoFactor: .sms)
        _ = add("Post Harbor", "postharbor.example.com", .login, email: main, twoFactor: .app, from: old, steps: all, changed: -20, favorite: true)
        let cloud = add("Cloud Locker", "cloudlocker.example.com", .login, email: old, twoFactor: .off)
        _ = add("Chatterbox", "chatterbox.example.com", .social, email: main, twoFactor: .app, from: old, steps: [.changePassword], changed: -5)
        _ = add("Photogram", "photogram.example.com", .social, email: old, signIn: .google)
        let arcade = add("Arcade Plus", "arcadeplus.example.com", .games, email: old, twoFactor: .email)
        _ = add("Blockworld", "blockworld.example.com", .games, email: signups, twoFactor: .app, changed: -30, owner: .brother)
        _ = add("Parcel Shop", "parcelshop.example.com", .shopping, email: old)
        let stream = add("Nordic Stream", "nordicstream.example.com", .streaming, email: signups, changed: -90, owner: .dad)
        let tune = add("Tune Box", "tunebox.example.com", .streaming, email: main, twoFactor: .prompt, signIn: .apple)
        _ = add("Campus Portal", "campus.example.com", .school, email: main, twoFactor: .app, changed: -120)

        data.subscriptions += [
            Subscription(service: "Nordic Stream", price: 129, renewal: day(23), paymentNickname: "Blue card", accountID: stream,
                         howToCancel: "Account, Plan, Cancel plan", category: .streaming, isDemo: true),
            Subscription(service: "Tune Box", price: 119, renewal: day(5), paymentNickname: "Blue card", accountID: tune,
                         howToCancel: "System Settings, your name, Subscriptions", category: .streaming, isDemo: true),
            Subscription(service: "Cloud Locker", price: 39, renewal: day(12), paymentNickname: "Travel card", accountID: cloud,
                         howToCancel: "Settings, Storage, Change plan", category: .login, isDemo: true),
            Subscription(service: "Arcade Plus", price: 99, renewal: day(7), trialEnds: day(7), paymentNickname: "Blue card", accountID: arcade,
                         howToCancel: "Profile, Membership, End trial", category: .games, isDemo: true),
            Subscription(service: "Photo Studio", price: 1188, period: .yearly, renewal: day(140), paymentNickname: "Travel card",
                         howToCancel: "Account page on the website", category: .school, isDemo: true),
            Subscription(service: "Morning Paper", price: 89, renewal: day(16), paymentNickname: "Blue card", status: .paused,
                         howToCancel: "Call customer service", category: .other, isDemo: true),
        ]
        data.hasDemoData = true
    }

    /// Fake passwords for the demo accounts, made on the spot. Two of them are shared on purpose.
    static func passwords(for data: VaultData) -> [UUID: String] {
        var out: [UUID: String] = [:]
        for a in data.accounts where a.isDemo && a.signIn == .password {
            switch a.service {
            case "Parcel Shop", "Arcade Plus": out[a.id] = "demo-summer-12"
            case "Nordic Stream": out[a.id] = "demo1234"
            default: out[a.id] = PasswordRecipe().make()
            }
        }
        return out
    }

    static func remove(from data: inout VaultData) {
        data.accounts.removeAll(where: \.isDemo)
        data.subscriptions.removeAll(where: \.isDemo)
        // Keep a demo email if a real account was put on it.
        let used = Set(data.accounts.flatMap { [$0.emailID, $0.movingFrom].compactMap { $0 } })
        data.emails.removeAll { $0.isDemo && !used.contains($0.id) }
        let left = Set(data.accounts.map(\.id))
        for i in data.subscriptions.indices where data.subscriptions[i].accountID.map({ !left.contains($0) }) ?? false {
            data.subscriptions[i].accountID = nil
        }
        data.hasDemoData = false
    }
}
