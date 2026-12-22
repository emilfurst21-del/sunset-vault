import CryptoKit
import Foundation
import LocalAuthentication
import Security

enum VaultError: LocalizedError, Equatable {
    case keychain(OSStatus), damagedVault, newerFormat, keyMissing, locked, noPassword
    var errorDescription: String? {
        switch self {
        case .keychain(errSecAuthFailed), .keychain(errSecUserCanceled), .keychain(errSecInteractionNotAllowed):
            String(localized: "macOS did not give access to the Keychain. Try again, and choose Always Allow when macOS asks.")
        case .keychain(let code): String(localized: "The Keychain reported a problem (code \(Int(code))). Nothing was changed.")
        case .damagedVault: String(localized: "Your saved data could not be read. Nothing was deleted. You can restore a backup.")
        case .newerFormat: String(localized: "Your data was saved by a newer version of Sunset Vault. Open it with that version. Nothing was changed.")
        case .keyMissing: String(localized: "The key for your data is missing from this Mac's Keychain. Restore a backup to get your data back.")
        case .locked: String(localized: "Sunset Vault is locked. Unlock it and try again.")
        case .noPassword: String(localized: "There is no saved password for this account.")
        }
    }
}

// MARK: - Device key

/// The private key that opens everything. In the real app it never leaves the Secure Enclave,
/// and the chip itself asks for Touch ID or the Mac password before using it.
protocol DeviceKey {
    var publicKey: P256.KeyAgreement.PublicKey { get }
    /// What to save so the key can be found again. Useless on any other Mac.
    var reference: Data { get }
    func open(_ sealed: Data, bound: Data, context: LAContext) throws -> Data
}

/// Apple's HPKE: anyone with the public key can lock data, only the private key can open it.
enum Sealing {
    static let suite = HPKE.Ciphersuite.P256_SHA256_AES_GCM_256
    static let info = Data("app.sunsetvault.v1".utf8)
    static let keyLength = 65

    static func seal(_ data: Data, to key: P256.KeyAgreement.PublicKey, bound: Data) throws -> Data {
        var sender = try HPKE.Sender(recipientKey: key, ciphersuite: suite, info: info)
        let sealed = try sender.seal(data, authenticating: bound)
        return sender.encapsulatedKey + sealed
    }
    static func open<K: HPKEDiffieHellmanPrivateKey>(_ sealed: Data, with key: K, bound: Data) throws -> Data {
        guard sealed.count > keyLength else { throw VaultError.damagedVault }
        var recipient = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: info, encapsulatedKey: Data(sealed.prefix(keyLength)))
        return try recipient.open(Data(sealed.dropFirst(keyLength)), authenticating: bound)
    }
}

struct EnclaveKey: DeviceKey {
    let reference: Data
    let publicKey: P256.KeyAgreement.PublicKey

    static func accessControl() throws -> SecAccessControl {
        guard let control = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .userPresence], nil)
        else { throw VaultError.keyMissing }
        return control
    }
    static func create() throws -> EnclaveKey {
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: accessControl())
        return EnclaveKey(reference: key.dataRepresentation, publicKey: key.publicKey)
    }
    static func load(_ reference: Data) throws -> EnclaveKey {
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: reference)
        return EnclaveKey(reference: reference, publicKey: key.publicKey)
    }
    func open(_ sealed: Data, bound: Data, context: LAContext) throws -> Data {
        let key = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: reference, authenticationContext: context)
        return try Sealing.open(sealed, with: key, bound: bound)
    }
}

#if DEBUG
/// For tests and fake-data screenshots only. Not compiled into the released app.
struct TestKey: DeviceKey {
    let key: P256.KeyAgreement.PrivateKey
    var publicKey: P256.KeyAgreement.PublicKey { key.publicKey }
    var reference: Data { key.rawRepresentation }
    func open(_ sealed: Data, bound: Data, context: LAContext) throws -> Data { try Sealing.open(sealed, with: key, bound: bound) }
}
#endif

struct DeviceKeys {
    var create: () throws -> DeviceKey
    var load: (Data) throws -> DeviceKey
    static let enclave = DeviceKeys(create: { try EnclaveKey.create() }, load: { try EnclaveKey.load($0) })
    #if DEBUG
    static let test = DeviceKeys(create: { TestKey(key: .init()) }, load: { TestKey(key: try .init(rawRepresentation: $0)) })
    #endif
}

// MARK: - Keychain

/// Everything secret, in one Keychain item. macOS asks for permission once per item after each app
/// update (the app has no paid Apple certificate), so one item means one question instead of hundreds.
struct Keyring: Codable, Equatable {
    var deviceKey: Data
    var vaultKey: Data
    /// Each password is sealed to the device key on its own.
    var passwords: [UUID: Data] = [:]
    /// Kept after a restore so it can be undone.
    var beforeRestore: [UUID: Data]?
}

protocol KeyringStorage {
    func exists() -> Bool
    func load() throws -> Data?
    func save(_ data: Data) throws
    func delete() throws
}

struct KeychainStorage: KeyringStorage {
    var service = "Sunset Vault"
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "keyring"]
    }
    /// Only a clear "not found" counts as missing. If macOS refuses to answer, there may be passwords that must not be overwritten.
    func exists() -> Bool { SecItemCopyMatching(query as CFDictionary, nil) != errSecItemNotFound }
    func load() throws -> Data? {
        var q = query, out: CFTypeRef?
        q[kSecReturnData as String] = true
        switch SecItemCopyMatching(q as CFDictionary, &out) {
        case errSecSuccess: return out as? Data
        case errSecItemNotFound: return nil
        case let status: throw VaultError.keychain(status)
        }
    }
    func save(_ data: Data) throws {
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query
            q[kSecValueData as String] = data
            q[kSecAttrLabel as String] = "Sunset Vault"
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw VaultError.keychain(status) }
    }
    func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw VaultError.keychain(status) }
    }
}

final class MemoryStorage: KeyringStorage {
    var data: Data?
    var failNextSave = false
    func exists() -> Bool { data != nil }
    func load() throws -> Data? { data }
    func save(_ new: Data) throws {
        if failNextSave { failNextSave = false; throw VaultError.keychain(errSecIO) }
        data = new
    }
    func delete() throws { data = nil }
}

// MARK: - Store

/// Reads and writes the encrypted vault file and the Keychain item.
final class SecureStore {
    let folder: URL
    private let storage: KeyringStorage
    private let keys: DeviceKeys
    private var keyring: Keyring?
    private var vaultKey: SymmetricKey?

    init(folder: URL, storage: KeyringStorage, keys: DeviceKeys) {
        self.folder = folder; self.storage = storage; self.keys = keys
    }

    static let magic = Data("SVLT1".utf8)
    private static let keyBound = Data("vault-key".utf8)
    var file: URL { folder.appending(path: "vault.data") }
    var fileBeforeRestore: URL { folder.appending(path: "vault-before-restore.data") }

    var exists: Bool { FileManager.default.fileExists(atPath: file.path) || storage.exists() }
    var isUnlocked: Bool { vaultKey != nil }

    /// Makes a new vault. Existing data is only replaced when the caller says so, and stays as it was if anything fails.
    /// A replaced vault file is put aside, not deleted.
    func create(with data: VaultData = VaultData(), passwords: [UUID: String] = [:], replacing: Bool = false) throws {
        guard replacing || !exists else { throw VaultError.keychain(errSecDuplicateItem) }
        let device = try keys.create()
        let key = SymmetricKey(size: .bits256)
        var ring = Keyring(deviceKey: device.reference,
                           vaultKey: try Sealing.seal(key.withUnsafeBytes { Data($0) }, to: device.publicKey, bound: Self.keyBound))
        for (id, password) in passwords { ring.passwords[id] = try seal(password, id, ring) }
        let hadFile = FileManager.default.fileExists(atPath: file.path)
        let aside = folder.appending(path: "vault-unreadable-\(Int(Date.now.timeIntervalSince1970)).data")
        if hadFile { try FileManager.default.moveItem(at: file, to: aside) }
        do {
            vaultKey = key
            try save(data)
            try write(ring)
        } catch {
            lock()
            try? FileManager.default.removeItem(at: file)
            if hadFile { try? FileManager.default.moveItem(at: aside, to: file) }
            throw error
        }
    }

    func unlock(_ context: LAContext) throws -> VaultData {
        guard let saved = try storage.load() else { throw VaultError.keyMissing }
        guard let ring = try? PropertyListDecoder().decode(Keyring.self, from: saved) else { throw VaultError.damagedVault }
        let key = SymmetricKey(data: try keys.load(ring.deviceKey).open(ring.vaultKey, bound: Self.keyBound, context: context))
        let data = try read(file, key)
        keyring = ring; vaultKey = key
        return data
    }

    func lock() { keyring = nil; vaultKey = nil }

    func save(_ data: VaultData) throws {
        guard let vaultKey else { throw VaultError.locked }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sealed = try AES.GCM.seal(JSONEncoder().encode(data), using: vaultKey, authenticating: Self.magic)
        try (Self.magic + sealed.combined!).write(to: file, options: .atomic)
    }

    private func read(_ url: URL, _ key: SymmetricKey) throws -> VaultData {
        guard let raw = try? Data(contentsOf: url), raw.starts(with: Self.magic),
              let box = try? AES.GCM.SealedBox(combined: raw.dropFirst(Self.magic.count)),
              let json = try? AES.GCM.open(box, using: key, authenticating: Self.magic) else { throw VaultError.damagedVault }
        return try Self.decode(json)
    }

    /// Refuses data from a newer app version instead of silently dropping what it does not understand.
    static func decode(_ json: Data) throws -> VaultData {
        struct Header: Decodable { let format: Int }
        guard let header = try? JSONDecoder().decode(Header.self, from: json) else { throw VaultError.damagedVault }
        guard header.format <= VaultData.currentFormat else { throw VaultError.newerFormat }
        guard let data = try? JSONDecoder().decode(VaultData.self, from: json) else { throw VaultError.damagedVault }
        return data
    }

    // MARK: Passwords

    private func write(_ ring: Keyring) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try storage.save(encoder.encode(ring))
        keyring = ring
    }
    private func seal(_ password: String, _ id: UUID, _ ring: Keyring) throws -> Data {
        try Sealing.seal(Data(password.utf8), to: keys.load(ring.deviceKey).publicKey, bound: Data(id.uuidString.utf8))
    }

    /// The locked form of a password. Used to undo a change without ever opening it.
    func sealedPasswords(_ ids: [UUID]) -> [UUID: Data?] { Dictionary(ids.map { ($0, keyring?.passwords[$0]) }, uniquingKeysWith: { a, _ in a }) }
    func setSealed(_ sealed: [UUID: Data?]) throws {
        guard var ring = keyring else { throw VaultError.locked }
        for (id, data) in sealed { ring.passwords[id] = data }
        try write(ring)
    }

    /// Saving needs no Touch ID, because locking only uses the public key.
    func setPasswords(_ new: [UUID: String]) throws {
        guard var ring = keyring else { throw VaultError.locked }
        for (id, password) in new { ring.passwords[id] = try seal(password, id, ring) }
        try write(ring)
    }

    /// `context` must be freshly approved: the Secure Enclave checks it for every password.
    func passwords(for ids: [UUID], _ context: LAContext) throws -> [UUID: String] {
        guard let ring = keyring else { throw VaultError.locked }
        let device = try keys.load(ring.deviceKey)
        var out: [UUID: String] = [:]
        for id in ids {
            guard let sealed = ring.passwords[id] else { continue }
            out[id] = String(decoding: try device.open(sealed, bound: Data(id.uuidString.utf8), context: context), as: UTF8.self)
        }
        return out
    }

    /// Deleted accounts keep their password until the app locks, so delete can be undone.
    func keepOnly(_ ids: Set<UUID>) throws {
        guard var ring = keyring, ring.passwords.keys.contains(where: { !ids.contains($0) }) else { return }
        ring.passwords = ring.passwords.filter { ids.contains($0.key) }
        try write(ring)
    }

    // MARK: Restore and erase

    var canUndoRestore: Bool { keyring?.beforeRestore != nil && FileManager.default.fileExists(atPath: fileBeforeRestore.path) }

    /// Swaps in new contents. If any part fails, the old contents are put back.
    func replaceAll(with data: VaultData, passwords: [UUID: String]) throws {
        guard let old = keyring else { throw VaultError.locked }
        var ring = old
        ring.passwords = [:]
        for (id, password) in passwords { ring.passwords[id] = try seal(password, id, old) }
        ring.beforeRestore = old.passwords
        let oldFile = try Data(contentsOf: file), olderFile = try? Data(contentsOf: fileBeforeRestore)
        do {
            try oldFile.write(to: fileBeforeRestore, options: .atomic)
            try write(ring)
            try save(data)
        } catch {
            try? oldFile.write(to: file, options: .atomic)
            // The file and the passwords from before an earlier restore must keep belonging together.
            if let olderFile { try? olderFile.write(to: fileBeforeRestore, options: .atomic) }
            if keyring != old { try write(old) }
            throw error
        }
    }

    func undoRestore() throws -> VaultData {
        guard var ring = keyring, let vaultKey, let before = ring.beforeRestore else { throw VaultError.locked }
        let data = try read(fileBeforeRestore, vaultKey)
        ring.passwords = before
        ring.beforeRestore = nil
        try write(ring)
        try save(data)
        try? FileManager.default.removeItem(at: fileBeforeRestore)
        return data
    }

    func eraseEverything() throws {
        try storage.delete()
        let old = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("vault") }
        for url in old {
            try FileManager.default.removeItem(at: url)
        }
        lock()
    }
}

// MARK: - Touch ID or Mac password

enum Gate {
    #if DEBUG
    static var skipForDemo = false
    static var refuseForDemo = false
    /// Lets a test do something while the prompt is "open".
    static var whileAsking: (@MainActor () -> Void)?
    #endif

    /// Shows the system prompt and returns an approval that the Secure Enclave accepts.
    static func approve(_ reason: String) async throws -> LAContext {
        let context = LAContext()
        #if DEBUG
        if refuseForDemo { throw LAError(.userCancel) }
        if skipForDemo { await whileAsking?(); return context }
        #endif
        try await context.evaluateAccessControl(EnclaveKey.accessControl(), operation: .useKeyKeyExchange, localizedReason: reason)
        return context
    }
    static func wasCancelled(_ error: Error) -> Bool {
        guard let code = (error as? LAError)?.code else { return false }
        return code == .userCancel || code == .appCancel || code == .systemCancel
    }
}
