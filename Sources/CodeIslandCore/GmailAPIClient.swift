import Foundation

public protocol AccessTokenProviding: Sendable {
    func validAccessToken(forceRefresh: Bool) async throws -> String
}

public protocol GmailAPIClientProtocol: Sendable {
    func getProfile() async throws -> GmailProfile
    func listHistory(startHistoryId: String, pageToken: String?) async throws -> GmailHistoryPage
    func getMessage(id: String) async throws -> GmailMessage
}

public enum GmailAPIError: Error, LocalizedError, Equatable {
    case invalidResponse
    case historyExpired
    case rateLimited
    case http(statusCode: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Réponse Gmail invalide."
        case .historyExpired:
            return "L’historique Gmail a expiré, une resynchronisation est nécessaire."
        case .rateLimited:
            return "Quota Gmail temporairement atteint."
        case .http(let statusCode, let message):
            return "Erreur Gmail \(statusCode) : \(message)"
        }
    }
}

private struct GmailErrorEnvelope: Decodable {
    struct ErrorDetail: Decodable {
        let message: String?
    }

    let error: ErrorDetail?
}

public actor GmailAPIClient: GmailAPIClientProtocol {
    private let tokenProvider: any AccessTokenProviding
    private let transport: any HTTPTransport
    private let baseURL: URL

    public init(
        tokenProvider: any AccessTokenProviding,
        transport: any HTTPTransport = URLSessionHTTPTransport(),
        baseURL: URL = URL(string: "https://gmail.googleapis.com/gmail/v1")!
    ) {
        self.tokenProvider = tokenProvider
        self.transport = transport
        self.baseURL = baseURL
    }

    public func getProfile() async throws -> GmailProfile {
        let data = try await get(path: "users/me/profile", queryItems: [])
        return try decode(GmailProfile.self, from: data)
    }

    public func listHistory(startHistoryId: String, pageToken: String? = nil) async throws -> GmailHistoryPage {
        var queryItems = [
            URLQueryItem(name: "startHistoryId", value: startHistoryId),
            URLQueryItem(name: "historyTypes", value: "messageAdded"),
            URLQueryItem(name: "labelId", value: "INBOX"),
            URLQueryItem(name: "maxResults", value: "100")
        ]
        if let pageToken {
            queryItems.append(URLQueryItem(name: "pageToken", value: pageToken))
        }

        do {
            let data = try await get(path: "users/me/history", queryItems: queryItems)
            return try decode(GmailHistoryPage.self, from: data)
        } catch GmailAPIError.http(let statusCode, _) where statusCode == 404 || statusCode == 410 {
            throw GmailAPIError.historyExpired
        }
    }

    public func getMessage(id: String) async throws -> GmailMessage {
        let escapedID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let data = try await get(
            path: "users/me/messages/\(escapedID)",
            queryItems: [URLQueryItem(name: "format", value: "full")]
        )
        return try decode(GmailMessage.self, from: data)
    }

    private func get(path: String, queryItems: [URLQueryItem]) async throws -> Data {
        let token = try await tokenProvider.validAccessToken(forceRefresh: false)
        let response = try await send(path: path, queryItems: queryItems, token: token)

        if response.statusCode == 401 {
            let refreshedToken = try await tokenProvider.validAccessToken(forceRefresh: true)
            let retry = try await send(path: path, queryItems: queryItems, token: refreshedToken)
            return try validatedData(from: retry)
        }

        return try validatedData(from: response)
    }

    private func send(path: String, queryItems: [URLQueryItem], token: String) async throws -> HTTPResponse {
        let endpoint = baseURL.appendingPathComponent(path)
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw GmailAPIError.invalidResponse
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw GmailAPIError.invalidResponse
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        return try await transport.send(request)
    }

    private func validatedData(from response: HTTPResponse) throws -> Data {
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 429 {
                throw GmailAPIError.rateLimited
            }
            let details = try? JSONDecoder().decode(GmailErrorEnvelope.self, from: response.data)
            let message = details?.error?.message ?? String(data: response.data, encoding: .utf8) ?? "HTTP \(response.statusCode)"
            throw GmailAPIError.http(statusCode: response.statusCode, message: message)
        }
        return response.data
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw GmailAPIError.invalidResponse
        }
    }
}
