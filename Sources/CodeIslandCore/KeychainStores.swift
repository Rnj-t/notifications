import Foundation
import Security

public enum KeychainError: Error, LocalizedError {
    case unexpectedStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Keychain error (\(status))"
        }
    }
}

public struct KeychainStore: Sendable {
    private let service: String
    private let account: String

    public init(service: String, account: String) {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    public func save(_ data: Data) throws {
        let query = baseQuery
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func load() throws -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        return result as? Data
    }

    public func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}

public struct GmailOAuthConfiguration: Codable, Equatable, Sendable {
    public let clientID: String
    public let clientSecret: String

    public init(clientID: String, clientSecret: String = "") {
        self.clientID = clientID
        self.clientSecret = clientSecret
    }
}

public struct OAuthToken: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresAt: Date
    public let scope: String?
    public let tokenType: String

    public init(
        accessToken: String,
        refreshToken: String?,
        expiresAt: Date,
        scope: String? = nil,
        tokenType: String = "Bearer"
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.scope = scope
        self.tokenType = tokenType
    }

    public func isExpired(now: Date = Date(), leeway: TimeInterval = 60) -> Bool {
        expiresAt <= now.addingTimeInterval(leeway)
    }
}

public protocol GmailOAuthConfigurationStoring: Sendable {
    func loadConfiguration() throws -> GmailOAuthConfiguration?
    func saveConfiguration(_ configuration: GmailOAuthConfiguration) throws
}

public protocol OAuthTokenStoring: Sendable {
    func loadToken() throws -> OAuthToken?
    func saveToken(_ token: OAuthToken) throws
    func removeToken() throws
}

public protocol GmailSyncStateStoring: Sendable {
    func loadHistoryId() -> String?
    func saveHistoryId(_ historyId: String)
    func clearHistoryId()
}

public struct KeychainGmailConfigurationStore: GmailOAuthConfigurationStoring {
    private let store = KeychainStore(service: "com.codeisland.gmail", account: "oauth-configuration")

    public init() {}

    public func loadConfiguration() throws -> GmailOAuthConfiguration? {
        guard let data = try store.load() else { return nil }
        return try JSONDecoder().decode(GmailOAuthConfiguration.self, from: data)
    }

    public func saveConfiguration(_ configuration: GmailOAuthConfiguration) throws {
        let data = try JSONEncoder().encode(configuration)
        try store.save(data)
    }
}

public struct KeychainTokenStore: OAuthTokenStoring {
    private let store = KeychainStore(service: "com.codeisland.gmail", account: "oauth-token")

    public init() {}

    public func loadToken() throws -> OAuthToken? {
        guard let data = try store.load() else { return nil }
        return try JSONDecoder().decode(OAuthToken.self, from: data)
    }

    public func saveToken(_ token: OAuthToken) throws {
        let data = try JSONEncoder().encode(token)
        try store.save(data)
    }

    public func removeToken() throws {
        try store.delete()
    }
}

public final class UserDefaultsGmailSyncStateStore: GmailSyncStateStoring, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "gmail.historyId"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadHistoryId() -> String? {
        defaults.string(forKey: key)
    }

    public func saveHistoryId(_ historyId: String) {
        defaults.set(historyId, forKey: key)
    }

    public func clearHistoryId() {
        defaults.removeObject(forKey: key)
    }
}
