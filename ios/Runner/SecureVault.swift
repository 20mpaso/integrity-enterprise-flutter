import Foundation
import CryptoKit
import Security

/// Encrypted, device-only storage for sessions, offline records and payment proofs.
final class SecureVault {
    static let shared = SecureVault()
    static let limit = 20 * 1024 * 1024
    private let lock = NSRecursiveLock()
    private let service: String
    private let directory: URL

    init(directory: URL? = nil, service: String = "mw.integrity.business.vault") {
        self.service = service
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("IntegrityVault", isDirectory: true)
    }
    private func file(_ key: String) throws -> URL {
        guard key.range(of: "^[A-Za-z0-9_.-]{1,180}$", options: .regularExpression) != nil else { throw DeviceError.message("Invalid storage key.") }
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name + ".bin")
    }
    private func master(create: Bool) throws -> SymmetricKey {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "master", kSecAttrSynchronizable as String: false]
        var read = query
        read[kSecReturnData as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(read as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data, data.count == 32 { return SymmetricKey(data: data) }
        guard status == errSecItemNotFound, create else { throw DeviceError.message("Secure storage is unavailable. Unlock this iPhone and try again.") }
        // Never generate a replacement key over existing encrypted records.
        if FileManager.default.fileExists(atPath: directory.path), !(try FileManager.default.contentsOfDirectory(atPath: directory.path)).isEmpty {
            throw DeviceError.message("The device storage key is missing. Existing offline records have been preserved.")
        }
        let key = SymmetricKey(size: .bits256)
        var add = query
        add[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { throw DeviceError.message("Unable to create secure storage.") }
        return key
    }
    func read(_ key: String) throws -> String? {
        lock.lock(); defer { lock.unlock() }
        let url = try file(key)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let raw = try Data(contentsOf: url)
        guard raw.count <= Self.limit + 64 else { throw DeviceError.message("Saved record is too large.") }
        let data = try AES.GCM.open(AES.GCM.SealedBox(combined: raw), using: master(create: false), authenticating: Data(key.utf8))
        guard let value = String(data: data, encoding: .utf8) else { throw DeviceError.message("Saved record is not valid text.") }
        return value
    }
    func write(_ key: String, _ value: String) throws {
        lock.lock(); defer { lock.unlock() }
        let url = try file(key)
        let data = Data(value.utf8)
        guard data.count <= Self.limit else { throw DeviceError.message("Record exceeds the 20 MB storage limit.") }
        let keyValue = try master(create: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var folder = directory
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        guard let sealed = try AES.GCM.seal(data, using: keyValue, authenticating: Data(key.utf8)).combined else { throw DeviceError.message("Unable to protect record.") }
        try sealed.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    func delete(_ key: String) throws {
        lock.lock(); defer { lock.unlock() }
        let url = try file(key)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}

enum DeviceError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}
