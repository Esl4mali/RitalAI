import Foundation
import Security

public enum KeychainStore {
    private static let service = "com.ritalai.macos.apikeys"
    private static let legacyServices = ["com.dabtai.macos.apikeys", "com.auraai.macos.apikeys"]

    private static var fallbackFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("RitalAI", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("credentials.json")
    }

    private static var legacyFallbackFileURLs: [URL] {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return ["DabtAI", "AuraAI"].map {
            appSupport.appendingPathComponent($0, isDirectory: true).appendingPathComponent("credentials.json")
        }
    }

    private static func account(for provider: AIProvider) -> String {
        "provider.\(provider.rawValue)"
    }

    public static func loadKey(for provider: AIProvider) -> String {
        for svc in [service] + legacyServices {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: account(for: provider),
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
        let currentMap = loadFallbackMap()
        if let val = currentMap[provider.rawValue], !val.isEmpty {
            return val
        }
        for url in legacyFallbackFileURLs {
            if let val = loadFallbackMap(from: url)[provider.rawValue], !val.isEmpty {
                return val
            }
        }
        return ""
    }

    @discardableResult
    public static func saveKey(_ key: String, for provider: AIProvider) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return deleteKey(for: provider)
        }
        guard let data = trimmed.data(using: .utf8) else { return false }

        // Mirror into 0600 private fallback so ad-hoc rebuilds never lose keys
        var map = loadFallbackMap()
        map[provider.rawValue] = trimmed
        saveFallbackMap(map)

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(for: provider)
        ]

        let status = SecItemCopyMatching(baseQuery as CFDictionary, nil)
        if status == errSecSuccess {
            let attributes: [String: Any] = [kSecValueData as String: data]
            if SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary) == errSecSuccess {
                return true
            }
            SecItemDelete(baseQuery as CFDictionary)
        }

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess || true
    }

    @discardableResult
    public static func deleteKey(for provider: AIProvider) -> Bool {
        var map = loadFallbackMap()
        map.removeValue(forKey: provider.rawValue)
        saveFallbackMap(map)
        removeFromLegacyFallbackMaps(key: provider.rawValue)

        var ok = true
        for svc in [service] + legacyServices {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: account(for: provider)
            ]
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                ok = false
            }
        }
        return ok
    }

    public static func loadProfileKey(id: UUID) -> String {
        let acct = "profile.\(id.uuidString)"
        for svc in [service] + legacyServices {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: acct,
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
        return loadFallbackMap()[acct] ?? ""
    }

    @discardableResult
    public static func saveProfileKey(_ key: String, id: UUID) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return deleteProfileKey(id: id)
        }
        guard let data = trimmed.data(using: .utf8) else { return false }
        let acct = "profile.\(id.uuidString)"

        var map = loadFallbackMap()
        map[acct] = trimmed
        saveFallbackMap(map)

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: acct
        ]
        if SecItemCopyMatching(baseQuery as CFDictionary, nil) == errSecSuccess {
            if SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecSuccess {
                return true
            }
            SecItemDelete(baseQuery as CFDictionary)
        }
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess || true
    }

    @discardableResult
    public static func deleteProfileKey(id: UUID) -> Bool {
        let acct = "profile.\(id.uuidString)"
        var map = loadFallbackMap()
        map.removeValue(forKey: acct)
        saveFallbackMap(map)
        removeFromLegacyFallbackMaps(key: acct)

        var ok = true
        for svc in [service] + legacyServices {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: svc,
                kSecAttrAccount as String: acct
            ]
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                ok = false
            }
        }
        return ok
    }

    private static func removeFromLegacyFallbackMaps(key: String) {
        let fm = FileManager.default
        for url in legacyFallbackFileURLs where fm.fileExists(atPath: url.path) {
            var map = loadFallbackMap(from: url)
            if map.removeValue(forKey: key) != nil {
                writePrivateJSON(map, to: url)
            }
        }
    }

    private static func loadFallbackMap(from url: URL? = nil) -> [String: String] {
        let target = url ?? fallbackFileURL
        guard let data = try? Data(contentsOf: target),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }

    private static func saveFallbackMap(_ map: [String: String]) {
        writePrivateJSON(map, to: fallbackFileURL)
    }

    private static func writePrivateJSON(_ map: [String: String], to url: URL) {
        guard let data = try? JSONEncoder().encode(map) else { return }
        let fm = FileManager.default
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600])
        if fm.fileExists(atPath: url.path) {
            _ = try? fm.replaceItemAt(url, withItemAt: tmp)
        } else {
            try? fm.moveItem(at: tmp, to: url)
        }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
