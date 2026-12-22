import Foundation

enum AccountSort: String, Choice {
    case name, importance, lastChanged
    var label: String {
        switch self {
        case .name: String(localized: "Name")
        case .importance: String(localized: "Importance")
        case .lastChanged: String(localized: "Oldest change first")
        }
    }
}

/// Search, filters, sorting and grouping for the account list.
struct AccountQuery: Equatable {
    var text = ""
    var category: Category?
    var owner: Owner?
    var emailID: UUID?
    var withoutTwoFactor = false
    var favorites = false
    var archived = false
    var sort: AccountSort = .name
    var groupByEmail = false

    var hasFilters: Bool { category != nil || owner != nil || emailID != nil || withoutTwoFactor || favorites || archived }
    mutating func clearFilters() { category = nil; owner = nil; emailID = nil; withoutTwoFactor = false; favorites = false; archived = false }

    func run(_ data: VaultData) -> [Account] {
        let address = Dictionary(uniqueKeysWithValues: data.emails.map { ($0.id, $0.address) })
        let words = text.split(separator: " ").map(String.init)
        return data.accounts.filter { a in
            guard a.isArchived == archived, category == nil || a.category == category, owner == nil || a.owner == owner,
                  emailID == nil || a.emailID == emailID, !withoutTwoFactor || a.twoFactor == .off, !favorites || a.isFavorite else { return false }
            let haystack = [a.service, a.website, a.username, a.notes, a.category.label, a.emailID.flatMap { address[$0] } ?? ""].joined(separator: "\n")
            return words.allSatisfy { haystack.localizedStandardContains($0) }
        }
        .sorted { a, b in
            switch sort {
            case .importance where a.category != b.category: a.category.importance < b.category.importance
            case .lastChanged where a.lastChanged != b.lastChanged: a.lastChanged < b.lastChanged
            default: a.service.localizedStandardCompare(b.service) == .orderedAscending
            }
        }
    }

    /// One group per email in the order they were added, then accounts without one.
    func groups(_ data: VaultData) -> [(title: String?, email: EmailAddress?, accounts: [Account])] {
        let found = run(data)
        guard groupByEmail else { return [(nil, nil, found)] }
        var out: [(title: String?, email: EmailAddress?, accounts: [Account])] = data.emails.map { e in (e.address, e, found.filter { $0.emailID == e.id }) }
        out.append((String(localized: "No email set"), nil, found.filter { $0.emailID == nil }))
        return out.filter { !$0.accounts.isEmpty }
    }
}
