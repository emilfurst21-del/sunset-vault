import AppKit
import Foundation

/// How to make a password. Uses the system's secure random numbers.
struct PasswordRecipe: Equatable {
    var length = 20
    var upper = true
    var lower = true
    var digits = true
    var symbols = true
    /// Leaves out characters that look alike, such as 0 and O.
    var easyToRead = false

    static let lengths = 8...64

    var sets: [[Character]] {
        let alike = Set("0O1lI|")
        return [(upper, "ABCDEFGHIJKLMNOPQRSTUVWXYZ"), (lower, "abcdefghijklmnopqrstuvwxyz"), (digits, "0123456789"), (symbols, "!#$%&*+-=?@_.:")]
            .filter(\.0).map { $1.filter { !easyToRead || !alike.contains($0) } }
    }

    func make() -> String {
        var random = SystemRandomNumberGenerator()
        let sets = sets.isEmpty ? [Array("abcdefghijklmnopqrstuvwxyz")] : sets, all = sets.flatMap { $0 }
        let count = min(max(length, Self.lengths.lowerBound), Self.lengths.upperBound)
        // One of each kind first, so no chosen kind is ever missing.
        var out = sets.map { $0.randomElement(using: &random)! }
        while out.count < count { out.append(all.randomElement(using: &random)!) }
        return String(out.shuffled(using: &random))
    }
}

/// A rough estimate of how long guessing would take, from 0 (very weak) to 4 (very strong).
struct PasswordStrength {
    let bits: Double
    let level: Int
    private static let common = ["password", "123456", "qwerty", "admin", "welcome", "letmein", "iloveyou", "summer", "winter", "sommar", "hejsan", "losenord", "lösenord", "abc123", "football", "dragon"]

    init(_ password: String) {
        let chars = Array(password), low = password.lowercased()
        var pool = 0.0
        if chars.contains(where: \.isLowercase) { pool += 26 }
        if chars.contains(where: \.isUppercase) { pool += 26 }
        if chars.contains(where: \.isNumber) { pool += 10 }
        if chars.contains(where: { !$0.isLetter && !$0.isNumber }) { pool += 20 }
        // Repeats and runs like "aaa" or "1234" add almost nothing.
        var counted = 0.0
        for i in chars.indices {
            guard i > 0, let a = chars[i - 1].unicodeScalars.first?.value, let b = chars[i].unicodeScalars.first?.value else { counted += 1; continue }
            counted += abs(Int(a) - Int(b)) <= 1 ? 0.25 : 1
        }
        counted = min(counted, Double(Set(chars).count) * 2)
        for word in Self.common where low.contains(word) { counted -= Double(word.count) - 1.5 }
        bits = pool > 0 ? max(0, counted) * log2(pool) : 0
        level = bits < 28 ? 0 : bits < 45 ? 1 : bits < 60 ? 2 : bits < 85 ? 3 : 4
    }
    static func label(_ level: Int) -> String {
        [String(localized: "Very weak"), String(localized: "Weak"), String(localized: "Fair"), String(localized: "Strong"), String(localized: "Very strong")][min(max(level, 0), 4)]
    }
}

/// Copies secrets so they stay on this Mac, are skipped by clipboard managers that follow the common
/// "concealed" marker, and disappear after 30 seconds.
@MainActor
final class Clipboard {
    #if DEBUG
    /// Demo runs must not touch what you have copied.
    static let demo = NSPasteboard(name: .init("sunset-vault-demo"))
    static let shared = Clipboard(DemoMode.args.contains("-demo") ? demo : .general)
    #else
    static let shared = Clipboard()
    #endif
    private let board: NSPasteboard
    private var mine: Int?
    private var timer: Task<Void, Never>?
    init(_ board: NSPasteboard = .general) { self.board = board }

    func copySecret(_ text: String, seconds: Double = 30) {
        board.prepareForNewContents(with: .currentHostOnly)
        board.setString(text, forType: .string)
        board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        mine = board.changeCount
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.clearIfOurs() }
        }
    }
    /// Leaves the clipboard alone if you have copied something else since.
    func clearIfOurs() {
        if let mine, board.changeCount == mine { board.clearContents() }
        mine = nil
    }
}
