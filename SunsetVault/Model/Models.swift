import Foundation

/// Everything the app remembers, except passwords. Passwords live only in the Keychain.
struct VaultData: Codable, Equatable {
    static let currentFormat = 1
    var format = VaultData.currentFormat
    var emails: [EmailAddress] = []
    var accounts: [Account] = []
    var subscriptions: [Subscription] = []
    var hasDemoData = false

    /// Remembers which old email an account is leaving, so finished moves still show in the checklist.
    func trackMove(_ account: inout Account, from previous: UUID?) {
        func unsafe(_ id: UUID?) -> Bool { emails.first { $0.id == id }?.label.needsMove ?? false }
        guard account.emailID != previous else { return }
        account.lastChanged = .now
        if unsafe(previous), !unsafe(account.emailID) { account.movingFrom = previous }
        // Back on an unsafe email: the move starts over.
        if unsafe(account.emailID) { account.movingFrom = nil }
    }
}

/// An enum the user can pick from. Raw values are saved, so never rename them.
protocol Choice: RawRepresentable, CaseIterable, Codable, Hashable, Identifiable where RawValue == String, AllCases == [Self] {
    var label: String { get }
}
extension Choice { var id: String { rawValue } }

enum EmailLabel: String, Choice {
    case main, school, signups, old, compromised
    var label: String {
        switch self {
        case .main: String(localized: "Main")
        case .school: String(localized: "School")
        case .signups: String(localized: "Signups")
        case .old: String(localized: "Old")
        case .compromised: String(localized: "Compromised")
        }
    }
    var needsMove: Bool { self == .old || self == .compromised }
}

struct EmailAddress: Codable, Identifiable, Hashable {
    var id = UUID()
    var address: String
    var label: EmailLabel = .main
    /// When the owner noticed the hack. Passwords older than this lose score points.
    var compromisedSince: Date?
    var isDemo = false
}

enum SignInMethod: String, Choice {
    case password, google, apple, passkey
    var label: String {
        switch self {
        case .password: String(localized: "Password")
        case .google: String(localized: "Google")
        case .apple: String(localized: "Apple")
        case .passkey: String(localized: "Passkey")
        }
    }
}

enum TwoFactor: String, Choice {
    case off, app, sms, email, securityKey, prompt
    var label: String {
        switch self {
        case .off: String(localized: "Off")
        case .app: String(localized: "Authenticator app")
        case .sms: String(localized: "Text message")
        case .email: String(localized: "Email code")
        case .securityKey: String(localized: "Security key")
        case .prompt: String(localized: "Prompt on a device")
        }
    }
}

/// Listed in order of importance: the move checklist follows this order.
enum Category: String, Choice {
    case money, login, social, games, shopping, streaming, school, other
    var label: String {
        switch self {
        case .money: String(localized: "Money")
        case .login: String(localized: "Main logins")
        case .social: String(localized: "Social")
        case .games: String(localized: "Games")
        case .shopping: String(localized: "Shops")
        case .streaming: String(localized: "Streaming")
        case .school: String(localized: "School and work")
        case .other: String(localized: "Other")
        }
    }
    var symbol: String {
        switch self {
        case .money: "creditcard"
        case .login: "key"
        case .social: "bubble.left"
        case .games: "gamecontroller"
        case .shopping: "bag"
        case .streaming: "play.rectangle"
        case .school: "book"
        case .other: "square.grid.2x2"
        }
    }
    var importance: Int { Self.allCases.firstIndex(of: self)! }
    var isImportant: Bool { self == .money || self == .login }
}

enum Owner: String, Choice {
    case me, dad, brother
    var label: String {
        switch self {
        case .me: String(localized: "Me")
        case .dad: String(localized: "Dad")
        case .brother: String(localized: "Brother")
        }
    }
}

enum MoveStep: String, Choice {
    case changeEmail, changePassword, twoFactor, signOutDevices, removeRecovery
    var label: String {
        switch self {
        case .changeEmail: String(localized: "Change the email")
        case .changePassword: String(localized: "Change the password")
        case .twoFactor: String(localized: "Turn on two-factor")
        case .signOutDevices: String(localized: "Sign out other devices")
        case .removeRecovery: String(localized: "Remove old recovery info")
        }
    }
    var hint: String {
        switch self {
        case .changeEmail: String(localized: "Open the account settings on the website, enter your new email and confirm it there.")
        case .changePassword: String(localized: "Use a new password you have never used before. The Passwords screen can make one.")
        case .twoFactor: String(localized: "This asks for a second proof when someone signs in, so a stolen password is not enough.")
        case .signOutDevices: String(localized: "Look for Devices, Sessions or Security on the website. This removes anyone still signed in.")
        case .removeRecovery: String(localized: "Remove the old email and phone numbers, or a hacker could use them to get back in.")
        }
    }
}

enum HandoverStep: String, Choice {
    case agree, changeEmail, changePassword, moveTwoFactor, movePayment, confirmAccess, signOutMe
    var label: String {
        switch self {
        case .agree: String(localized: "Agree on who will own the account")
        case .changeEmail: String(localized: "Change the email to theirs")
        case .changePassword: String(localized: "Let them choose a new password")
        case .moveTwoFactor: String(localized: "Move two-factor to their phone")
        case .movePayment: String(localized: "Replace your payment method")
        case .confirmAccess: String(localized: "Watch them sign in on their own device")
        case .signOutMe: String(localized: "Sign out on your devices")
        }
    }
}

struct Account: Codable, Identifiable, Hashable {
    var id = UUID()
    var service = ""
    var website = ""
    var username = ""
    var emailID: UUID?
    var twoFactor: TwoFactor = .off
    var signIn: SignInMethod = .password
    var category: Category = .other
    var isFavorite = false
    var isArchived = false
    var notes = ""
    var lastChanged = Date.now
    var owner: Owner = .me
    var isDemo = false

    /// The email this account is leaving. Set once the move starts, kept so finished moves still count.
    var movingFrom: UUID?
    var moveSteps: Set<MoveStep> = []
    var handoverSteps: Set<HandoverStep> = []

    // Facts about the saved password. The password itself is never stored here.
    var hasPassword = false
    var passwordStrength: Int?
    var passwordReused = false
    var passwordChanged: Date?
    var exported: Date?

    var url: URL? { Self.webURL(website) }

    /// Accepts "example.com" as well as a full address. Only web links are allowed.
    static func webURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let full = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: full), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = url.host(), host.contains(".") else { return nil }
        return url
    }

    /// "https://www.Example.com/login" and "example.com" are the same site.
    static func site(_ website: String) -> String {
        guard let host = webURL(website)?.host()?.lowercased() else { return "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

enum BillingPeriod: String, Choice {
    case weekly, monthly, quarterly, halfYearly, yearly
    var label: String {
        switch self {
        case .weekly: String(localized: "Weekly")
        case .monthly: String(localized: "Monthly")
        case .quarterly: String(localized: "Every 3 months")
        case .halfYearly: String(localized: "Every 6 months")
        case .yearly: String(localized: "Yearly")
        }
    }
    var step: (unit: Calendar.Component, count: Int) {
        switch self {
        case .weekly: (.day, 7)
        case .monthly: (.month, 1)
        case .quarterly: (.month, 3)
        case .halfYearly: (.month, 6)
        case .yearly: (.month, 12)
        }
    }
    var paymentsPerYear: Decimal {
        switch self {
        case .weekly: 52
        case .monthly: 12
        case .quarterly: 4
        case .halfYearly: 2
        case .yearly: 1
        }
    }
}

enum SubscriptionStatus: String, Choice {
    case active, paused, cancelled
    var label: String {
        switch self {
        case .active: String(localized: "Active")
        case .paused: String(localized: "Paused")
        case .cancelled: String(localized: "Cancelled")
        }
    }
}

struct Subscription: Codable, Identifiable, Hashable {
    var id = UUID()
    var service = ""
    var price: Decimal = 0
    var currency = "SEK"
    var period: BillingPeriod = .monthly
    /// Any known renewal date. Later ones are worked out from it.
    var renewal = Date.now
    var trialEnds: Date?
    var paymentNickname = ""
    var accountID: UUID?
    var status: SubscriptionStatus = .active
    var howToCancel = ""
    var category: Category = .streaming
    var isDemo = false
}
