import Foundation

enum CSVError: LocalizedError, Equatable {
    case tooLarge, notText, damaged, wrongColumns, empty
    var errorDescription: String? {
        switch self {
        case .tooLarge: String(localized: "This file is too large to be a password export. Nothing was imported.")
        case .notText: String(localized: "This file is not readable text. Choose the CSV file you exported from Passwords.")
        case .damaged: String(localized: "This CSV file is damaged. A quotation mark is missing. Nothing was imported.")
        case .wrongColumns: String(localized: "This file has no Username and Password columns, so it is not an export from Passwords.")
        case .empty: String(localized: "There are no passwords in this file.")
        }
    }
}

struct CSVEntry: Equatable {
    var title = "", url = "", username = "", password = "", notes = ""
    /// The code generator's secret is not kept, only that there is one.
    var hasCodes = false
}

/// The file format of Apple's Passwords app: Title, URL, Username, Password, Notes, OTPAuth.
enum PasswordCSV {
    static let maxBytes = 5_000_000
    static let maxRows = 10_000
    static let columns = ["Title", "URL", "Username", "Password", "Notes", "OTPAuth"]

    static func read(_ data: Data) throws -> [CSVEntry] {
        guard data.count <= maxBytes else { throw CSVError.tooLarge }
        guard var text = String(data: data, encoding: .utf8), !text.contains("\0") else { throw CSVError.notText }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let table = try rows(text)
        guard let header = table.first?.map({ $0.trimmingCharacters(in: .whitespaces).lowercased() }) else { throw CSVError.empty }
        func column(_ name: String) -> Int? { header.firstIndex(of: name) }
        guard let user = column("username"), let pass = column("password") else { throw CSVError.wrongColumns }
        let title = column("title"), url = column("url"), notes = column("notes"), codes = column("otpauth")
        let entries = table.dropFirst().compactMap { row -> CSVEntry? in
            func cell(_ i: Int?) -> String { i.flatMap { $0 < row.count ? row[$0] : nil } ?? "" }
            let entry = CSVEntry(title: cell(title).trimmingCharacters(in: .whitespacesAndNewlines), url: cell(url).trimmingCharacters(in: .whitespacesAndNewlines),
                                 username: cell(user).trimmingCharacters(in: .whitespacesAndNewlines), password: cell(pass), notes: cell(notes), hasCodes: !cell(codes).isEmpty)
            return entry.title.isEmpty && entry.url.isEmpty && entry.username.isEmpty ? nil : entry
        }
        guard !entries.isEmpty else { throw CSVError.empty }
        return entries
    }

    /// Works on single code points, because Swift treats a Windows line ending as one character.
    static func rows(_ text: String) throws -> [[String]] {
        var table: [[String]] = [], row: [String] = [], field = String.UnicodeScalarView(), quoted = false
        let all = Array(text.unicodeScalars)
        var i = 0
        func endRow() throws {
            row.append(String(field)); field = .init()
            if row != [""] { table.append(row) }
            row = []
            if table.count > maxRows + 1 { throw CSVError.tooLarge }
        }
        while i < all.count {
            let c = all[i]
            if quoted {
                if c != "\"" { field.append(c) }
                else if i + 1 < all.count, all[i + 1] == "\"" { field.append(c); i += 1 }
                else { quoted = false }
            } else if c == "\"", field.isEmpty { quoted = true }
            else if c == "," { row.append(String(field)); field = .init() }
            else if c == "\n" || c == "\r" {
                if c == "\r", i + 1 < all.count, all[i + 1] == "\n" { i += 1 }
                try endRow()
            } else { field.append(c) }
            i += 1
        }
        guard !quoted else { throw CSVError.damaged }
        if !field.isEmpty || !row.isEmpty { try endRow() }
        return table
    }

    static func write(_ entries: [CSVEntry]) -> Data {
        func cell(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let lines = [columns.joined(separator: ",")] + entries.map { e in
            [e.title, e.url, e.username, e.password, e.notes, ""].map(cell).joined(separator: ",")
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    /// Closes the file to other users of this Mac first, and only then writes the passwords.
    static func save(_ data: Data, to url: URL) throws {
        let files = FileManager.default, onlyMe: [FileAttributeKey: Any] = [.posixPermissions: 0o600]
        guard files.createFile(atPath: url.path, contents: nil, attributes: onlyMe) else { throw CocoaError(.fileWriteUnknown) }
        try? files.setAttributes(onlyMe, ofItemAtPath: url.path)
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        do { try file.write(contentsOf: data) } catch {
            try? files.removeItem(at: url)
            throw error
        }
    }
}

/// One line of the import preview. Nothing changes until the user confirms.
struct ImportRow: Identifiable {
    enum Action: Hashable { case add, update, skip }
    enum Note { case new, fillsIn, hasPassword, twice }
    let id = UUID()
    let entry: CSVEntry
    let service: String
    /// The account this belongs to, if there is one already.
    let match: UUID?
    let note: Note
    var action: Action

    static func plan(_ entries: [CSVEntry], accounts: [Account]) -> [ImportRow] {
        var seen: Set<String> = []
        // Sorted once by site and by name, so a very long file can't freeze the app.
        let known = accounts.enumerated().map { (index: $0, site: Account.site($1.website), name: $1.service.lowercased()) }
        let bySite = Dictionary(grouping: known, by: \.site), byName = Dictionary(grouping: known, by: \.name)
        return entries.map { e in
            let site = Account.site(e.url), service = name(e)
            let user = e.username.lowercased()
            let key = "\(site.isEmpty ? service.lowercased() : site)\n\(user)"
            let isTwice = !seen.insert(key).inserted

            let named = byName[service.lowercased()] ?? []
            let sameSite = (site.isEmpty ? named : (bySite[site] ?? []) + named.filter(\.site.isEmpty)).sorted { $0.index < $1.index }.map { accounts[$0.index] }
            // An account without a username still matches when it is the only one on that site.
            let match = sameSite.first { $0.username.lowercased() == user } ?? (sameSite.count == 1 && (sameSite[0].username.isEmpty || user.isEmpty) ? sameSite[0] : nil)

            let note: Note = isTwice ? .twice : match == nil ? .new : match!.hasPassword ? .hasPassword : .fillsIn
            // Never replace a saved password or add something twice unless the user picks it.
            let action: Action = note == .new ? .add : note == .fillsIn ? .update : .skip
            return ImportRow(entry: e, service: service, match: match?.id, note: note, action: action)
        }
    }

    /// Passwords names many entries "example.com (user)". The part in brackets is only the username again.
    static func name(_ e: CSVEntry) -> String {
        let suffix = " (\(e.username))"
        let title = !e.username.isEmpty && e.title.hasSuffix(suffix) ? String(e.title.dropLast(suffix.count)) : e.title
        return title.isEmpty ? (Account.site(e.url).isEmpty ? e.username : Account.site(e.url)) : title
    }
}
