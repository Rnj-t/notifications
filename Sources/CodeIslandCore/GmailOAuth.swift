import CryptoKit
import Foundation
import Security

public struct OAuthCallbackResult: Equatable, Sendable {
    public let code: String?
    public let state: String?
    public let error: String?
    public let errorDescription: String?

    public init(code: String?, state: String?, error: String?, errorDescription: String?) {
        self.code = code
        self.state = state
        self.error = error
        self.errorDescription = errorDescription
    }
}

public enum OAuthPKCE {
    public static func generateCodeVerifier() -> String {
        base64URL(randomBytes(count: 64))
    }

    public static func challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URL(Data(digest))
    }

    public static func generateState() -> String {
        base64URL(randomBytes(count: 32))
    }

    private static func randomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        precondition(status == errSecSuccess, "Unable to generate secure random bytes")
        return Data(bytes)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

public enum GmailOAuthError: Error, LocalizedError, Equatable {
    case invalidConfiguration
    case invalidAuthorizationURL
    case authorizationDenied(String)
    case invalidState
    case missingAuthorizationCode
    case tokenExchangeFailed(String)
    case notAuthenticated
    case refreshTokenMissing
    case invalidTokenResponse

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            return "Renseignez un Client ID OAuth Gmail valide."
        case .invalidAuthorizationURL:
            return "Impossible de construire l’URL d’autorisation Gmail."
        case .authorizationDenied(let message):
            return "Autorisation Gmail refusée : \(message)"
        case .invalidState:
            return "La réponse OAuth ne correspond pas à cette demande. Réessayez."
        case .missingAuthorizationCode:
            return "Google n’a pas renvoyé de code d’autorisation."
        case .tokenExchangeFailed(let message):
            return "Échange du jeton OAuth impossible : \(message)"
        case .notAuthenticated:
            return "Aucun compte Gmail n’est connecté."
        case .refreshTokenMissing:
            return "Le jeton Gmail ne peut pas être renouvelé. Reconnectez le compte."
        case .invalidTokenResponse:
            return "Réponse OAuth invalide."
        }
    }
}

public enum GmailOAuthURLBuilder {
    public static let gmailReadOnlyScope = "https://www.googleapis.com/auth/gmail.readonly"
    public static let authorizationEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"

    public static func authorizationURL(
        configuration: GmailOAuthConfiguration,
        redirectURI: String,
        state: String,
        codeChallenge: String
    ) throws -> URL {
        guard !configuration.clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw GmailOAuthError.invalidConfiguration
        }

        var components = URLComponents(string: authorizationEndpoint)
        components?.queryItems = [
            URLQueryItem(name: "client_id", value: configuration.clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: gmailReadOnlyScope),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "include_granted_scopes", value: "true"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]

        guard let url = components?.url else {
            throw GmailOAuthError.invalidAuthorizationURL
        }
        return url
    }
}

private struct OAuthTokenResponse: Decodable {
    let accessToken: String
    let expiresIn: Int?
    let refreshToken: String?
    let scope: String?
    let tokenType: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case scope
        case tokenType = "token_type"
    }
}

private struct OAuthErrorResponse: Decodable {
    let error: String?
    let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case error
        case errorDescription = "error_description"
    }
}

public actor GmailOAuthClient: AccessTokenProviding {
    public let configuration: GmailOAuthConfiguration
    private let tokenStore: any OAuthTokenStoring
    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date
    private let tokenEndpoint: URL

    public init(
        configuration: GmailOAuthConfiguration,
        tokenStore: any OAuthTokenStoring,
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        now: @escaping @Sendable () -> Date = { Date() },
        tokenEndpoint: URL = URL(string: "https://oauth2.googleapis.com/token")!
    ) {
        self.configuration = configuration
        self.tokenStore = tokenStore
        self.transport = transport
        self.now = now
        self.tokenEndpoint = tokenEndpoint
    }

    public func loadStoredToken() throws -> OAuthToken? {
        try tokenStore.loadToken()
    }

    public func exchangeAuthorizationCode(
        code: String,
        redirectURI: String,
        codeVerifier: String
    ) async throws -> OAuthToken {
        guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw GmailOAuthError.missingAuthorizationCode
        }

        var parameters: [String: String] = [
            "client_id": configuration.clientID,
            "code": code,
            "code_verifier": codeVerifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI
        ]
        if !configuration.clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parameters["client_secret"] = configuration.clientSecret
        }

        let token = try await requestToken(parameters: parameters, existingRefreshToken: nil)
        try tokenStore.saveToken(token)
        return token
    }

    public func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        guard let token = try tokenStore.loadToken() else {
            throw GmailOAuthError.notAuthenticated
        }

        if !forceRefresh && !token.isExpired(now: now()) {
            return token.accessToken
        }

        guard let refreshToken = token.refreshToken, !refreshToken.isEmpty else {
            throw GmailOAuthError.refreshTokenMissing
        }

        var parameters: [String: String] = [
            "client_id": configuration.clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token"
        ]
        if !configuration.clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parameters["client_secret"] = configuration.clientSecret
        }

        let refreshed = try await requestToken(parameters: parameters, existingRefreshToken: refreshToken)
        try tokenStore.saveToken(refreshed)
        return refreshed.accessToken
    }

    public func removeStoredToken() throws {
        try tokenStore.removeToken()
    }

    private static func formEncoded(_ parameters: [String: String]) -> Data? {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let pairs = parameters
            .sorted { $0.key < $1.key }
            .map { key, value in
                let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(encodedKey)=\(encodedValue)"
            }
        return pairs.joined(separator: "&").data(using: .utf8)
    }

    private func requestToken(parameters: [String: String], existingRefreshToken: String?) async throws -> OAuthToken {
        guard let body = Self.formEncoded(parameters) else {
            throw GmailOAuthError.invalidConfiguration
        }

        var request = URLRequest(url: tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = body
        request.timeoutInterval = 30

        let response = try await transport.send(request)
        guard (200..<300).contains(response.statusCode) else {
            let details = (try? JSONDecoder().decode(OAuthErrorResponse.self, from: response.data))
            let message = details?.errorDescription ?? details?.error ?? String(data: response.data, encoding: .utf8) ?? "HTTP \(response.statusCode)"
            throw GmailOAuthError.tokenExchangeFailed(message)
        }

        let decoded: OAuthTokenResponse
        do {
            decoded = try JSONDecoder().decode(OAuthTokenResponse.self, from: response.data)
        } catch {
            throw GmailOAuthError.invalidTokenResponse
        }

        guard !decoded.accessToken.isEmpty else {
            throw GmailOAuthError.invalidTokenResponse
        }

        let lifetime = TimeInterval(decoded.expiresIn ?? 3_600)
        return OAuthToken(
            accessToken: decoded.accessToken,
            refreshToken: decoded.refreshToken ?? existingRefreshToken,
            expiresAt: now().addingTimeInterval(lifetime),
            scope: decoded.scope,
            tokenType: decoded.tokenType ?? "Bearer"
        )
    }
}
