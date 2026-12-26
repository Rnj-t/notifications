import Foundation
@testable import CodeIslandCore

final class InMemoryConfigurationStore: GmailOAuthConfigurationStoring, @unchecked Sendable {
    var configuration: GmailOAuthConfiguration?

    func loadConfiguration() throws -> GmailOAuthConfiguration? {
        configuration
    }

    func saveConfiguration(_ configuration: GmailOAuthConfiguration) throws {
        self.configuration = configuration
    }
}

final class InMemoryTokenStore: OAuthTokenStoring, @unchecked Sendable {
    var token: OAuthToken?

    func loadToken() throws -> OAuthToken? {
        token
    }

    func saveToken(_ token: OAuthToken) throws {
        self.token = token
    }

    func removeToken() throws {
        token = nil
    }
}

final class InMemoryHistoryStore: GmailSyncStateStoring, @unchecked Sendable {
    var historyId: String?

    func loadHistoryId() -> String? {
        historyId
    }

    func saveHistoryId(_ historyId: String) {
        self.historyId = historyId
    }

    func clearHistoryId() {
        historyId = nil
    }
}

final class MockHTTPTransport: HTTPTransport, @unchecked Sendable {
    var handler: (URLRequest) throws -> HTTPResponse
    private(set) var requests: [URLRequest] = []

    init(handler: @escaping (URLRequest) throws -> HTTPResponse) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requests.append(request)
        return try handler(request)
    }
}

final class MockGmailClient: GmailAPIClientProtocol, @unchecked Sendable {
    var profileResult: Result<GmailProfile, Error>
    var historyResults: [Result<GmailHistoryPage, Error>]
    var messages: [String: GmailMessage]
    private(set) var historyRequests: [(startHistoryId: String, pageToken: String?)] = []
    private(set) var requestedMessageIDs: [String] = []

    init(
        profileResult: Result<GmailProfile, Error> = .success(GmailProfile(emailAddress: "me@example.com", historyId: "100")),
        historyResults: [Result<GmailHistoryPage, Error>] = [],
        messages: [String: GmailMessage] = [:]
    ) {
        self.profileResult = profileResult
        self.historyResults = historyResults
        self.messages = messages
    }

    func getProfile() async throws -> GmailProfile {
        try profileResult.get()
    }

    func listHistory(startHistoryId: String, pageToken: String?) async throws -> GmailHistoryPage {
        historyRequests.append((startHistoryId, pageToken))
        guard !historyResults.isEmpty else {
            return GmailHistoryPage(history: [], nextPageToken: nil, historyId: nil)
        }
        return try historyResults.removeFirst().get()
    }

    func getMessage(id: String) async throws -> GmailMessage {
        requestedMessageIDs.append(id)
        guard let message = messages[id] else {
            throw GmailAPIError.invalidResponse
        }
        return message
    }
}
