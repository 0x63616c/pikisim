@_exported import Foundation
import PikiProtocol
#if canImport(CoreGraphics)
@_exported import CoreGraphics
#elseif PIKI_SDK_BUILD
@_exported import CoreGraphics
#else
@_exported import PikiCoreGraphics
#endif

#if !canImport(Darwin)
public typealias OSStatus = Int32
#endif

// MARK: - Keychain Status Codes

public let errSecSuccess: OSStatus = 0
public let errSecUnimplemented: OSStatus = -4
public let errSecParam: OSStatus = -50
public let errSecAllocate: OSStatus = -108
public let errSecNotAvailable: OSStatus = -25291
public let errSecDuplicateItem: OSStatus = -25299
public let errSecItemNotFound: OSStatus = -25300
public let errSecInteractionNotAllowed: OSStatus = -25308
public let errSecDecode: OSStatus = -26275
public let errSecAuthFailed: OSStatus = -25293

// MARK: - Keychain Attribute & Class Constants

#if canImport(CoreFoundation)
nonisolated(unsafe) public let kSecClass: CFString = "class" as CFString
nonisolated(unsafe) public let kSecClassGenericPassword: CFString = "genp" as CFString
nonisolated(unsafe) public let kSecClassInternetPassword: CFString = "inet" as CFString
nonisolated(unsafe) public let kSecClassCertificate: CFString = "cert" as CFString
nonisolated(unsafe) public let kSecClassKey: CFString = "keys" as CFString
nonisolated(unsafe) public let kSecClassIdentity: CFString = "idnt" as CFString

nonisolated(unsafe) public let kSecAttrService: CFString = "svce" as CFString
nonisolated(unsafe) public let kSecAttrAccount: CFString = "acct" as CFString
nonisolated(unsafe) public let kSecAttrAccessible: CFString = "pdmn" as CFString
nonisolated(unsafe) public let kSecAttrAccessibleWhenUnlocked: CFString = "ak" as CFString
nonisolated(unsafe) public let kSecAttrAccessibleAfterFirstUnlock: CFString = "ck" as CFString
nonisolated(unsafe) public let kSecAttrAccessibleWhenUnlockedThisDeviceOnly: CFString = "aku" as CFString
nonisolated(unsafe) public let kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly: CFString = "cku" as CFString
nonisolated(unsafe) public let kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly: CFString = "akpu" as CFString
nonisolated(unsafe) public let kSecAttrAccessGroup: CFString = "agrp" as CFString
nonisolated(unsafe) public let kSecAttrGeneric: CFString = "gena" as CFString
nonisolated(unsafe) public let kSecAttrLabel: CFString = "labl" as CFString
nonisolated(unsafe) public let kSecAttrSynchronizable: CFString = "sync" as CFString

nonisolated(unsafe) public let kSecValueData: CFString = "v_Data" as CFString
nonisolated(unsafe) public let kSecReturnData: CFString = "r_Data" as CFString
nonisolated(unsafe) public let kSecReturnAttributes: CFString = "r_Attributes" as CFString
nonisolated(unsafe) public let kSecReturnRef: CFString = "r_Ref" as CFString
nonisolated(unsafe) public let kSecMatchLimit: CFString = "m_Limit" as CFString
nonisolated(unsafe) public let kSecMatchLimitOne: CFString = "m_LimitOne" as CFString
nonisolated(unsafe) public let kSecMatchLimitAll: CFString = "m_LimitAll" as CFString
#else
public let kSecClass: String = "class"
public let kSecClassGenericPassword: String = "genp"
public let kSecClassInternetPassword: String = "inet"
public let kSecClassCertificate: String = "cert"
public let kSecClassKey: String = "keys"
public let kSecClassIdentity: String = "idnt"

public let kSecAttrService: String = "svce"
public let kSecAttrAccount: String = "acct"
public let kSecAttrAccessible: String = "pdmn"
public let kSecAttrAccessibleWhenUnlocked: String = "ak"
public let kSecAttrAccessibleAfterFirstUnlock: String = "ck"
public let kSecAttrAccessibleWhenUnlockedThisDeviceOnly: String = "aku"
public let kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly: String = "cku"
public let kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly: String = "akpu"
public let kSecAttrAccessGroup: String = "agrp"
public let kSecAttrGeneric: String = "gena"
public let kSecAttrLabel: String = "labl"
public let kSecAttrSynchronizable: String = "sync"

public let kSecValueData: String = "v_Data"
public let kSecReturnData: String = "r_Data"
public let kSecReturnAttributes: String = "r_Attributes"
public let kSecReturnRef: String = "r_Ref"
public let kSecMatchLimit: String = "m_Limit"
public let kSecMatchLimitOne: String = "m_LimitOne"
public let kSecMatchLimitAll: String = "m_LimitAll"
#endif

// MARK: - In-Memory Sandbox Keychain Store

public final class PikiKeychainStore: @unchecked Sendable {
    public static let shared = PikiKeychainStore()

    private struct ItemKey: Hashable {
        let itemClass: String
        let service: String
        let account: String
        let accessGroup: String
    }

    private struct StoredItem {
        let key: ItemKey
        var attributes: [String: Any]
        var data: Data
    }

    private let lock = NSLock()
    private var items: [ItemKey: StoredItem] = [:]

    public init() {}

    public func reset() {
        lock.withLock { items.removeAll() }
    }

    public func add(_ query: [String: Any], result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        let key = extractKey(from: query)
        let data = (query[kSecValueData as String] as? Data) ?? Data()
        return lock.withLock {
            if items[key] != nil {
                return errSecDuplicateItem
            }
            items[key] = StoredItem(key: key, attributes: query, data: data)
            if let result, boolFlag(query[kSecReturnData as String]) {
                result.pointee = data as NSData
            }
            return errSecSuccess
        }
    }

    public func copyMatching(_ query: [String: Any], result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        return lock.withLock {
            let matches = items.values.filter { matchesQuery($0, query: query) }
            guard !matches.isEmpty else { return errSecItemNotFound }

            let returnData = boolFlag(query[kSecReturnData as String])
            let returnAttrs = boolFlag(query[kSecReturnAttributes as String])
            let limitAll = (query[kSecMatchLimit as String] as? String) == (kSecMatchLimitAll as String)

            if let result {
                if limitAll {
                    let array: [Any] = matches.map { item in
                        formatItem(item, returnData: returnData, returnAttrs: returnAttrs)
                    }
                    result.pointee = array as NSArray
                } else if let first = matches.first {
                    let formatted = formatItem(first, returnData: returnData, returnAttrs: returnAttrs)
                    result.pointee = formatted as AnyObject
                }
            }
            return errSecSuccess
        }
    }

    public func update(_ query: [String: Any], attributesToUpdate: [String: Any]) -> OSStatus {
        return lock.withLock {
            let matchingKeys = items.values.filter { matchesQuery($0, query: query) }.map(\.key)
            guard !matchingKeys.isEmpty else { return errSecItemNotFound }
            for key in matchingKeys {
                guard var item = items[key] else { continue }
                for (k, v) in attributesToUpdate {
                    item.attributes[k] = v
                }
                if let newData = attributesToUpdate[kSecValueData as String] as? Data {
                    item.data = newData
                }
                items[key] = item
            }
            return errSecSuccess
        }
    }

    public func delete(_ query: [String: Any]) -> OSStatus {
        return lock.withLock {
            let matchingKeys = items.values.filter { matchesQuery($0, query: query) }.map(\.key)
            guard !matchingKeys.isEmpty else { return errSecItemNotFound }
            for key in matchingKeys {
                items.removeValue(forKey: key)
            }
            return errSecSuccess
        }
    }

    private func extractKey(from query: [String: Any]) -> ItemKey {
        ItemKey(
            itemClass: stringValue(query[kSecClass as String]) ?? (kSecClassGenericPassword as String),
            service: stringValue(query[kSecAttrService as String]) ?? "",
            account: stringValue(query[kSecAttrAccount as String]) ?? "",
            accessGroup: stringValue(query[kSecAttrAccessGroup as String]) ?? ""
        )
    }

    private func matchesQuery(_ item: StoredItem, query: [String: Any]) -> Bool {
        if let cls = stringValue(query[kSecClass as String]), cls != item.key.itemClass {
            return false
        }
        if let svc = stringValue(query[kSecAttrService as String]), svc != item.key.service {
            return false
        }
        if let acct = stringValue(query[kSecAttrAccount as String]), acct != item.key.account {
            return false
        }
        if let grp = stringValue(query[kSecAttrAccessGroup as String]), grp != item.key.accessGroup {
            return false
        }
        return true
    }

    private func formatItem(_ item: StoredItem, returnData: Bool, returnAttrs: Bool) -> Any {
        if returnData && returnAttrs {
            var dict = item.attributes
            dict[kSecValueData as String] = item.data
            return dict as NSDictionary
        } else if returnData {
            return item.data as NSData
        } else if returnAttrs {
            return item.attributes as NSDictionary
        } else {
            return item.data as NSData
        }
    }

    private func stringValue(_ raw: Any?) -> String? {
        if let s = raw as? String { return s }
        if let ns = raw as? NSString { return ns as String }
        return nil
    }

    private func boolFlag(_ raw: Any?) -> Bool {
        if let b = raw as? Bool { return b }
        if let n = raw as? NSNumber { return n.boolValue }
        return false
    }
}

// MARK: - Keychain C-Style Entry Points

@discardableResult
public func SecItemAdd(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    guard let dict = attributes as? [String: Any] else { return errSecParam }
    return PikiKeychainStore.shared.add(dict, result: result)
}

@discardableResult
public func SecItemCopyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
    guard let dict = query as? [String: Any] else { return errSecParam }
    return PikiKeychainStore.shared.copyMatching(dict, result: result)
}

@discardableResult
public func SecItemUpdate(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
    guard let q = query as? [String: Any], let u = attributesToUpdate as? [String: Any] else {
        return errSecParam
    }
    return PikiKeychainStore.shared.update(q, attributesToUpdate: u)
}

@discardableResult
public func SecItemDelete(_ query: CFDictionary) -> OSStatus {
    guard let dict = query as? [String: Any] else { return errSecParam }
    return PikiKeychainStore.shared.delete(dict)
}
