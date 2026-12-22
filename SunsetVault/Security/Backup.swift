import CommonCrypto
import CryptoKit
import Foundation

enum BackupError: LocalizedError, Equatable {
    case notABackup, newerFormat, wrongPassword, damaged, tooLarge, noRandomness
    var errorDescription: String? {
        switch self {
        case .notABackup: String(localized: "This is not a Sunset Vault backup. Nothing was changed.")
        case .newerFormat: String(localized: "This backup was made by a newer version of Sunset Vault. Update the app, then try again.")
        case .wrongPassword: String(localized: "That password doesn't open this backup. If you are sure it is right, the file is damaged. Nothing was changed.")
        case .damaged: String(localized: "The backup opened, but its contents don't make sense. Nothing was changed.")
        case .tooLarge: String(localized: "This file is too large to be a Sunset Vault backup.")
        case .noRandomness: String(localized: "macOS could not make a safe key. Try again.")
        }
    }
}

struct BackupContents: Codable, Equatable {
    var created = Date.now
    var vault: VaultData
    var passwords: [UUID: String]
    var themes: [ThemeSpec]
}

/// Encrypted backup file, made only of Apple's building blocks: PBKDF2-HMAC-SHA256 turns the backup
/// password into a key, AES-256-GCM encrypts and detects any change to the file.
/// Layout: "SVBK", version (1 byte), PBKDF2 rounds (4 bytes), salt (32 bytes), AES-GCM box.
enum Backup {
    static let magic = Data("SVBK".utf8)
    static let version: UInt8 = 1
    static let rounds: UInt32 = 1_000_000
    static let headerSize = 4 + 1 + 4 + 32
    static let maxBytes = 100_000_000
    static let minPassword = 10
    /// A stolen backup can be attacked for years, so weak passwords are refused.
    static func accepts(_ password: String) -> Bool { password.count >= minPassword && PasswordStrength(password).level >= 2 }

    static func seal(_ contents: BackupContents, password: String, rounds: UInt32 = rounds) throws -> Data {
        var salt = Data(count: 32)
        guard salt.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }) == errSecSuccess else { throw BackupError.noRandomness }
        let header = magic + [version] + withUnsafeBytes(of: rounds.bigEndian) { Data($0) } + salt
        let box = try AES.GCM.seal(JSONEncoder().encode(contents), using: key(password, salt, rounds), authenticating: header)
        let file = header + box.combined!
        guard file.count <= maxBytes else { throw BackupError.tooLarge }
        return file
    }

    static func open(_ file: Data, password: String) throws -> BackupContents {
        let file = Data(file)
        guard file.count <= maxBytes else { throw BackupError.tooLarge }
        guard file.starts(with: magic), file.count > headerSize + 28 else { throw BackupError.notABackup }
        guard file[4] == version else { throw file[4] > version ? BackupError.newerFormat : .notABackup }
        let rounds = file[5..<9].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        // The number comes from the file, so a bad one must not freeze the app or weaken the key.
        guard (100_000...10_000_000).contains(rounds) else { throw BackupError.notABackup }
        let header = file.prefix(headerSize), salt = Data(file[9..<headerSize])
        guard let box = try? AES.GCM.SealedBox(combined: file.dropFirst(headerSize)),
              let json = try? AES.GCM.open(box, using: key(password, salt, rounds), authenticating: header) else { throw BackupError.wrongPassword }
        return try check(json)
    }

    private static func key(_ password: String, _ salt: Data, _ rounds: UInt32) throws -> SymmetricKey {
        // The same letter can be typed in two ways, such as å. Both must open the backup.
        let typed = Array(password.precomposedStringWithCanonicalMapping.utf8)
        var out = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { salt in
            typed.withUnsafeBytes { typed in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), typed.baseAddress?.assumingMemoryBound(to: CChar.self), typed.count,
                                     salt.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &out, out.count)
            }
        }
        guard status == kCCSuccess else { throw BackupError.noRandomness }
        return SymmetricKey(data: out)
    }

    private static func check(_ json: Data) throws -> BackupContents {
        struct Header: Decodable { struct Vault: Decodable { let format: Int }; let vault: Vault }
        guard let header = try? JSONDecoder().decode(Header.self, from: json) else { throw BackupError.damaged }
        guard header.vault.format <= VaultData.currentFormat else { throw BackupError.newerFormat }
        guard var contents = try? JSONDecoder().decode(BackupContents.self, from: json) else { throw BackupError.damaged }
        let accounts = contents.vault.accounts.map(\.id), emails = contents.vault.emails.map(\.id), subs = contents.vault.subscriptions.map(\.id)
        guard Set(accounts).count == accounts.count, Set(emails).count == emails.count, Set(subs).count == subs.count else { throw BackupError.damaged }
        contents.passwords = contents.passwords.filter { accounts.contains($0.key) }
        for i in contents.vault.accounts.indices { contents.vault.accounts[i].hasPassword = contents.passwords[contents.vault.accounts[i].id] != nil }
        contents.themes = try contents.themes.map { do { return try $0.validated() } catch { throw BackupError.damaged } }
        return contents
    }
}
