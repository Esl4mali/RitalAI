import Foundation
import Security

public enum KeychainStore {
    private static let service = "com.ritalai.macos.apikeys"
    private static let legacyServices = ["com.dabtai.macos.apikeys", "com.auraai.macos.apikeys"]

    private static let lock = NSLock()
    /// Session-only RAM fallback when Keychain is unavailable (never written in plaintext to disk).
    private static var sessionMemoryFallback: [String: String] = [:]
    private static var didScrubLegacyFiles = false

    private static var legacyFallbackFileURLs: [URL] {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return ["RitalAI", "DabtAI", "AuraAI"].map {
            appSupport.appendingPathComponent($0, isDirectory: true).appendingPathComponent("credentials.json")
        }
    }

    private static func account(for provider: AIProvider) -> String {
        "provider.\(provider.rawValue)"
    }

    private static func profileAccount(for id: UUID) -> String {
        "profile.\(id.uuidString)"
    }

    /// Migrates any legacy plaintext `credentials.json` files (`RitalAI`, `DabtAI`, `AuraAI`) into Keychain/RAM and deletes them from disk.
    private static func migrateAndDeleteLegacyFilesLocked() {
        guard !didScrubLegacyFiles else { return }
        didScrubLegacyFiles = true

        let fm = FileManager.default
        for url in legacyFallbackFileURLs where fm.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               let dict = try? JSONDecoder().decode([String: String].self, from: data) {
                for (key, value) in dict {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty, let keyData = trimmed.data(using: .utf8) else { continue }
                    let accountName = key.hasPrefix("profile.") ? key : "provider.\(key)"
                    if !storeInKeychainLocked(account: accountName, data: keyData) {
                        sessionMemoryFallback[accountName] = trimmed
                    }
                }
            }
            if let existing = try? Data(contentsOf: url), !existing.isEmpty {
                try? Data(repeating: 0, count: existing.count).write(to: url, options: .atomic)
            }
            try? fm.removeItem(at: url)
        }
    }

    public static func loadKey(for provider: AIProvider) -> String {
        lock.lock()
        defer { lock.unlock() }
        migrateAndDeleteLegacyFilesLocked()
        return loadLocked(account: account(for: provider))
    }

    /// True only when every store answers "no such key". A locked or failing Keychain is not "missing".
    static func isKeyMissing(for provider: AIProvider) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        migrateAndDeleteLegacyFilesLocked()
        return isMissingLocked(account: account(for: provider))
    }

    static func isProfileKeyMissing(id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        migrateAndDeleteLegacyFilesLocked()
        return isMissingLocked(account: profileAccount(for: id))
    }

    private static func loadLocked(account: String) -> String {
        for svc in [service] + legacyServices {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            if status == errSecSuccess,
               let data = item as? Data,
               let key = String(data: data, encoding: .utf8),
               !key.isEmpty {
                return key
            }
        }
        return sessionMemoryFallback[account] ?? ""
    }

    private static func isMissingLocked(account: String) -> Bool {
        for svc in [service] + legacyServices {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: account
            ]
            guard SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound else { return false }
        }
        return (sessionMemoryFallback[account] ?? "").isEmpty
    }

    @discardableResult
    public static func saveKey(_ key: String, for provider: AIProvider) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return deleteKey(for: provider)
        }
        guard let data = trimmed.data(using: .utf8) else { return false }

        lock.lock()
        defer { lock.unlock() }
        migrateAndDeleteLegacyFilesLocked()

        let acct = account(for: provider)
        if storeInKeychainLocked(account: acct, data: data) {
            sessionMemoryFallback.removeValue(forKey: acct)
            return true
        }
        sessionMemoryFallback[acct] = trimmed
        return false
    }

    @discardableResult
    public static func deleteKey(for provider: AIProvider) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        migrateAndDeleteLegacyFilesLocked()
        return deleteLocked(account: account(for: provider))
    }

    public static func loadProfileKey(id: UUID) -> String {
        lock.lock()
        defer { lock.unlock() }
        migrateAndDeleteLegacyFilesLocked()
        return loadLocked(account: profileAccount(for: id))
    }

    @discardableResult
    public static func saveProfileKey(_ key: String, id: UUID) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return deleteProfileKey(id: id)
        }
        guard let data = trimmed.data(using: .utf8) else { return false }

        lock.lock()
        defer { lock.unlock() }
        migrateAndDeleteLegacyFilesLocked()

        let acct = profileAccount(for: id)
        if storeInKeychainLocked(account: acct, data: data) {
            sessionMemoryFallback.removeValue(forKey: acct)
            return true
        }
        sessionMemoryFallback[acct] = trimmed
        return false
    }

    @discardableResult
    public static func deleteProfileKey(id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        migrateAndDeleteLegacyFilesLocked()
        return deleteLocked(account: profileAccount(for: id))
    }

    private static func deleteLocked(account: String) -> Bool {
        sessionMemoryFallback.removeValue(forKey: account)
        var ok = true
        for svc in [service] + legacyServices {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: account
            ]
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                ok = false
            }
        }
        return ok
    }

    /// Stores or updates a generic password in the app Keychain without deleting existing items on transient errors.
    private static func storeInKeychainLocked(account: String, data: Data) -> Bool {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let existingStatus = SecItemCopyMatching(baseQuery as CFDictionary, nil)
        if existingStatus == errSecSuccess {
            let attributes: [String: Any] = [kSecValueData as String: data]
            let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
            if updateStatus == errSecSuccess {
                return true
            }
            if updateStatus != errSecItemNotFound {
                return false
            }
        } else if existingStatus != errSecItemNotFound {
            return false
        }

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }
}
