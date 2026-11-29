import Foundation
import Security

/// 将 iOS 免费整理额度与买断缓存持久化到 Keychain，卸载重装后仍保留。
enum QuotaKeychainStore {
    private static let service = "com.winters.cleanphotos.quota"
    private static let ledgerAccount = "cleanup_quota_ledger_v1"
    private static let unlockAccount = "full_unlock_entitlement_v1"

    static func loadLedger() -> CleanupQuotaLedger? {
        guard let data = readData(account: ledgerAccount) else { return nil }
        do {
            return try JSONDecoder().decode(CleanupQuotaLedger.self, from: data)
        } catch {
            NSLog("[CleanPhotos] Keychain ledger decode failed: %@", error.localizedDescription)
            return nil
        }
    }

    static func saveLedger(_ ledger: CleanupQuotaLedger) {
        guard !PerfDryRun.on else { return }
        do {
            let data = try JSONEncoder().encode(ledger)
            writeData(data, account: ledgerAccount)
        } catch {
            NSLog("[CleanPhotos] Keychain ledger encode failed: %@", error.localizedDescription)
        }
    }

    static func deleteLedger() {
        guard !PerfDryRun.on else { return }
        deleteItem(account: ledgerAccount)
    }

    static func loadCachedUnlock() -> Bool {
        guard let data = readData(account: unlockAccount), data.count == 1 else { return false }
        return data[0] == 1
    }

    static func saveCachedUnlock(_ unlocked: Bool) {
        guard !PerfDryRun.on else { return }
        if unlocked {
            writeData(Data([1]), account: unlockAccount)
        } else {
            deleteItem(account: unlockAccount)
        }
    }

    static func deleteUnlock() {
        guard !PerfDryRun.on else { return }
        deleteItem(account: unlockAccount)
    }

    // MARK: - SecItem

    private static func baseQuery(account: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
    }

    private static func readData(account: String) -> Data? {
        var query = baseQuery(account: account)
        query[kSecReturnData] = kCFBooleanTrue
        query[kSecMatchLimit] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess {
            return result as? Data
        }
        if status != errSecItemNotFound {
            NSLog("[CleanPhotos] Keychain read(%@) failed: %d", account, status)
        }
        return nil
    }

    private static func writeData(_ data: Data, account: String) {
        let query = baseQuery(account: account)
        let updateAttributes: [CFString: Any] = [
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            NSLog("[CleanPhotos] Keychain update(%@) failed: %d", account, updateStatus)
            return
        }

        var addQuery = query
        addQuery[kSecValueData] = data
        addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus != errSecSuccess {
            NSLog("[CleanPhotos] Keychain add(%@) failed: %d", account, addStatus)
        }
    }

    private static func deleteItem(account: String) {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            NSLog("[CleanPhotos] Keychain delete(%@) failed: %d", account, status)
        }
    }
}
