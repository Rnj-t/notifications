import Foundation
@testable import CodeIslandCore

struct CheckFailure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

final class Checker {
    private(set) var count = 0

    func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        count += 1
        if !condition() {
            throw CheckFailure(message: message)
        }
    }

    func require<T>(_ value: T?, _ message: String) throws -> T {
        count += 1
        guard let value else {
            throw CheckFailure(message: message)
        }
        return value
    }
}

@main
struct CodeIslandChecks {
    static func main() async {
        let checker = Checker()
        do {
            try checkOTPExtractor(checker)
            try checkGmailModels(checker)
            try await checkGmailPoller(checker)
            try await checkOAuth(checker)
            try await checkCallbackServer(checker)
            print("CodeIslandChecks: \(checker.count) vérifications réussies.")
        } catch {
            fputs("CodeIslandChecks: échec — \(error)\n", stderr)
            exit(1)
        }
    }

    private static func checkOTPExtractor(_ checker: Checker) throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let extractor = OTPExtractor()

        let github = makeMessage(
            id: "github",
            from: "GitHub <noreply@github.com>",
            subject: "Your GitHub verification code",
            body: "Your verification code is 482913. It expires in 10 minutes."
        )
        let githubResult = try checker.require(extractor.extract(from: github, now: now), "Code GitHub non détecté")
        try checker.expect(githubResult.code == "482913", "Code GitHub incorrect")
        try checker.expect(githubResult.formattedCode == "482 913", "Formatage du code incorrect")
        try checker.expect(githubResult.expiresAt == now.addingTimeInterval(600), "Expiration incorrecte")

        let dhl = makeMessage(
            id: "dhl",
            from: "DHL",
            subject: "DHL delivery update",
            body: "Your DHL delivery code is 774208. Use it at the door."
        )
        let dhlResult = try checker.require(extractor.extract(from: dhl, now: now), "Code DHL non détecté")
        try checker.expect(dhlResult.code == "774208", "Code DHL incorrect")

        let alphanumeric = makeMessage(
            id: "alpha",
            from: "Acme Security",
            subject: "Your security verification code",
            body: "Enter this code to continue: 9F4K2L"
        )
        let alphaResult = try checker.require(extractor.extract(from: alphanumeric, now: now), "Code alphanumérique non détecté")
        try checker.expect(alphaResult.code == "9F4K2L", "Code alphanumérique incorrect")

        let promo = makeMessage(
            id: "promo",
            from: "Shop",
            subject: "A special offer just for you",
            body: "Get 20% off your next order with code SAVE20. Limited time."
        )
        try checker.expect(extractor.extract(from: promo, now: now) == nil, "Code promotionnel accepté")

        let phone = makeMessage(
            id: "phone",
            from: "Support",
            subject: "We are here to help",
            body: "Call our support team at 0612345678 for assistance."
        )
        try checker.expect(extractor.extract(from: phone, now: now) == nil, "Numéro de téléphone accepté")

        let tracking = makeMessage(
            id: "tracking",
            from: "Shop",
            subject: "Your order has shipped",
            body: "Your order 12345678 has shipped. Track your parcel for details."
        )
        try checker.expect(extractor.extract(from: tracking, now: now) == nil, "Numéro de suivi accepté")
    }

    private static func checkGmailModels(_ checker: Checker) throws {
        let textBody = base64URL("Your verification code is 482913.")
        let htmlBody = base64URL("<p>Your verification code is 482913.</p>")
        let attachmentBody = base64URL("not a code 999999")

        let message = GmailMessage(
            id: "m1",
            threadId: "t1",
            labelIds: ["INBOX", "UNREAD"],
            snippet: "Ignored snippet",
            internalDate: "1800000000000",
            payload: GmailPayload(
                mimeType: "multipart/mixed",
                headers: [
                    GmailHeader(name: "From", value: "GitHub <noreply@github.com>"),
                    GmailHeader(name: "Subject", value: "Your verification code")
                ],
                body: GmailBody(size: 0, data: nil),
                parts: [
                    GmailPayload(
                        mimeType: "multipart/alternative",
                        body: nil,
                        parts: [
                            GmailPayload(mimeType: "text/plain", body: GmailBody(data: textBody)),
                            GmailPayload(mimeType: "text/html", body: GmailBody(data: htmlBody))
                        ]
                    ),
                    GmailPayload(
                        mimeType: "application/pdf",
                        filename: "receipt.pdf",
                        body: GmailBody(data: attachmentBody)
                    )
                ]
            )
        )

        try checker.expect(message.bodyText == "Your verification code is 482913.", "Corps MIME mal extrait")
        try checker.expect(message.senderDisplayName == "GitHub", "Expéditeur mal extrait")
        try checker.expect(message.receivedDate == Date(timeIntervalSince1970: 1_800_000_000), "Date de réception incorrecte")

        let historyJSON = """
        {"history":[{"id":"123","messagesAdded":[{"message":{"id":"m1","threadId":"t1"}}]}],"historyId":"124"}
        """.data(using: .utf8)!
        let page = try JSONDecoder().decode(GmailHistoryPage.self, from: historyJSON)
        try checker.expect(page.historyId == "124", "historyId non décodé")
        try checker.expect(page.history?.first?.messagesAdded?.first?.message?.id == "m1", "Message ajouté non décodé")
    }

    private static func checkGmailPoller(_ checker: Checker) async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

        let baselineStore = MemoryHistoryStore()
        let baselineClient = MockGmailClient(
            profile: GmailProfile(emailAddress: "me@example.com", historyId: "500"),
            histories: []
        )
        let baselinePoller = GmailPoller(client: baselineClient, historyStore: baselineStore, now: { fixedNow })
        let baselineResult = try await baselinePoller.pollOnce()
        try checker.expect(baselineResult.isEmpty, "Le premier polling ne doit rien émettre")
        try checker.expect(baselineStore.historyId == "500", "Le baseline historyId n’a pas été enregistré")

        let store = MemoryHistoryStore()
        store.historyId = "100"
        let message = makeMessage(
            id: "m1",
            receivedAt: fixedNow.addingTimeInterval(-10),
            body: "Your verification code is 482913."
        )
        let page = GmailHistoryPage(
            history: [
                GmailHistory(messagesAdded: [GmailMessageAdded(message: GmailMessageRef(id: "m1"))])
            ],
            historyId: "101"
        )
        let client = MockGmailClient(histories: [.success(page)], messages: ["m1": message])
        let poller = GmailPoller(client: client, historyStore: store, now: { fixedNow })
        let codes = try await poller.pollOnce()
        try checker.expect(codes.map(\.code) == ["482913"], "Code Gmail non émis")
        try checker.expect(store.historyId == "101", "historyId non avancé")
        try checker.expect(client.requestedMessageIDs == ["m1"], "Message Gmail non récupéré")

        let duplicateResult = try await poller.pollOnce()
        try checker.expect(duplicateResult.isEmpty, "Le même message a été émis deux fois")

        let expiredStore = MemoryHistoryStore()
        expiredStore.historyId = "100"
        let expiredClient = MockGmailClient(
            profile: GmailProfile(emailAddress: "me@example.com", historyId: "900"),
            histories: [.failure(GmailAPIError.historyExpired)]
        )
        let expiredPoller = GmailPoller(client: expiredClient, historyStore: expiredStore, now: { fixedNow })
        let expiredResult = try await expiredPoller.pollOnce()
        try checker.expect(expiredResult.isEmpty, "Un historique expiré ne doit rien émettre")
        try checker.expect(expiredStore.historyId == "900", "Le rebaseline historyId a échoué")
    }

    private static func checkOAuth(_ checker: Checker) async throws {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let challenge = OAuthPKCE.challenge(for: verifier)
        try checker.expect(challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "PKCE non conforme au vecteur RFC 7636")

        let url = try GmailOAuthURLBuilder.authorizationURL(
            configuration: GmailOAuthConfiguration(clientID: "client-123"),
            redirectURI: "http://127.0.0.1:53682/callback",
            state: "state-abc",
            codeChallenge: challenge
        )
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(uniqueKeysWithValues: queryItems.map { ($0.name, $0.value ?? "") })
        try checker.expect(query["scope"] == GmailOAuthURLBuilder.gmailReadOnlyScope, "Scope Gmail incorrect")
        try checker.expect(query["code_challenge_method"] == "S256", "Méthode PKCE incorrecte")
        try checker.expect(query["prompt"] == "consent", "Prompt OAuth incorrect")

        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        let tokenStore = MemoryTokenStore()
        tokenStore.token = OAuthToken(
            accessToken: "old-access",
            refreshToken: "old-refresh",
            expiresAt: fixedNow.addingTimeInterval(-10)
        )
        let transport = MockTransport { request in
            guard request.url?.absoluteString == "https://oauth2.googleapis.com/token" else {
                throw CheckFailure(message: "Endpoint de jeton inattendu")
            }
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            if !body.contains("grant_type=refresh_token") || !body.contains("refresh_token=old-refresh") {
                throw CheckFailure(message: "Requête de refresh invalide")
            }
            let json = #"{"access_token":"new-access","expires_in":3600,"token_type":"Bearer"}"#
            return HTTPResponse(data: Data(json.utf8), statusCode: 200)
        }
        let client = GmailOAuthClient(
            configuration: GmailOAuthConfiguration(clientID: "client-123", clientSecret: "secret"),
            tokenStore: tokenStore,
            transport: transport,
            now: { fixedNow }
        )
        let token = try await client.validAccessToken()
        try checker.expect(token == "new-access", "Le jeton expiré n’a pas été rafraîchi")
        try checker.expect(tokenStore.token?.refreshToken == "old-refresh", "Le refresh token n’a pas été conservé")
    }

    private static func checkCallbackServer(_ checker: Checker) async throws {
        let server = OAuthCallbackServer()
        let port = try await server.start()
        defer { server.stop() }

        async let callback = server.waitForCallback(expectedState: "state-ok")
        let url = try checker.require(URL(string: "http://127.0.0.1:\(port)/callback?code=abc123&state=state-ok"), "URL de callback invalide")
        let (_, response) = try await URLSession.shared.data(from: url)
        let result = try await callback

        try checker.expect((response as? HTTPURLResponse)?.statusCode == 200, "Le callback OAuth n’a pas répondu 200")
        try checker.expect(result.code == "abc123", "Le code OAuth n’a pas été capturé")
        try checker.expect(result.state == "state-ok", "Le state OAuth n’a pas été capturé")
    }

    private static func makeMessage(
        id: String,
        from: String = "GitHub <noreply@github.com>",
        subject: String = "Your verification code",
        receivedAt: Date = Date(timeIntervalSince1970: 1_800_000_000),
        body: String
    ) -> GmailMessage {
        let encoded = base64URL(body)
        let milliseconds = String(Int(receivedAt.timeIntervalSince1970 * 1_000))

        return GmailMessage(
            id: id,
            threadId: "thread",
            labelIds: ["INBOX", "UNREAD"],
            snippet: "",
            internalDate: milliseconds,
            payload: GmailPayload(
                mimeType: "text/plain",
                headers: [
                    GmailHeader(name: "From", value: from),
                    GmailHeader(name: "Subject", value: subject)
                ],
                body: GmailBody(size: body.utf8.count, data: encoded)
            )
        )
    }

    private static func base64URL(_ value: String) -> String {
        Data(value.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

final class MemoryHistoryStore: GmailSyncStateStoring, @unchecked Sendable {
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

final class MemoryTokenStore: OAuthTokenStoring, @unchecked Sendable {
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

final class MockTransport: HTTPTransport, @unchecked Sendable {
    let handler: (URLRequest) throws -> HTTPResponse

    init(handler: @escaping (URLRequest) throws -> HTTPResponse) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        try handler(request)
    }
}

final class MockGmailClient: GmailAPIClientProtocol, @unchecked Sendable {
    let profile: GmailProfile
    var histories: [Result<GmailHistoryPage, Error>]
    let messages: [String: GmailMessage]
    private(set) var requestedMessageIDs: [String] = []

    init(
        profile: GmailProfile = GmailProfile(emailAddress: "me@example.com", historyId: "100"),
        histories: [Result<GmailHistoryPage, Error>],
        messages: [String: GmailMessage] = [:]
    ) {
        self.profile = profile
        self.histories = histories
        self.messages = messages
    }

    func getProfile() async throws -> GmailProfile {
        profile
    }

    func listHistory(startHistoryId: String, pageToken: String?) async throws -> GmailHistoryPage {
        guard !histories.isEmpty else {
            return GmailHistoryPage(history: [], nextPageToken: nil, historyId: nil)
        }
        return try histories.removeFirst().get()
    }

    func getMessage(id: String) async throws -> GmailMessage {
        requestedMessageIDs.append(id)
        guard let message = messages[id] else {
            throw GmailAPIError.invalidResponse
        }
        return message
    }
}
