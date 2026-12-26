import Foundation
import Testing
@testable import CodeIslandCore

@Suite("Gmail OAuth")
struct OAuthTests {
    @Test("PKCE matches RFC 7636 vector")
    func pkceMatchesRFC7636Vector() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let expected = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"

        #expect(OAuthPKCE.challenge(for: verifier) == expected)
    }

    @Test("Authorization URL contains read-only scope and PKCE")
    func authorizationURLContainsReadOnlyScopeAndPKCE() throws {
        let configuration = GmailOAuthConfiguration(clientID: "client-123", clientSecret: "secret")
        let url = try GmailOAuthURLBuilder.authorizationURL(
            configuration: configuration,
            redirectURI: "http://127.0.0.1:53682/callback",
            state: "state-abc",
            codeChallenge: "challenge-xyz"
        )

        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })

        #expect(components.host == "accounts.google.com")
        #expect(query["client_id"] == "client-123")
        #expect(query["redirect_uri"] == "http://127.0.0.1:53682/callback")
        #expect(query["scope"] == GmailOAuthURLBuilder.gmailReadOnlyScope)
        #expect(query["access_type"] == "offline")
        #expect(query["code_challenge"] == "challenge-xyz")
        #expect(query["code_challenge_method"] == "S256")
        #expect(query["state"] == "state-abc")
    }

    @Test("Valid access token refreshes an expired token")
    func validAccessTokenRefreshesExpiredToken() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        let tokenStore = InMemoryTokenStore()
        tokenStore.token = OAuthToken(
            accessToken: "old-access",
            refreshToken: "old-refresh",
            expiresAt: fixedNow.addingTimeInterval(-10)
        )

        let transport = MockHTTPTransport { request in
            #expect(request.url?.absoluteString == "https://oauth2.googleapis.com/token")
            #expect(request.httpMethod == "POST")
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            #expect(body.contains("grant_type=refresh_token"))
            #expect(body.contains("refresh_token=old-refresh"))
            #expect(body.contains("client_id=client-123"))

            let json = """
            {
              "access_token": "new-access",
              "expires_in": 3600,
              "scope": "https://www.googleapis.com/auth/gmail.readonly",
              "token_type": "Bearer"
            }
            """
            return HTTPResponse(data: Data(json.utf8), statusCode: 200)
        }

        let client = GmailOAuthClient(
            configuration: GmailOAuthConfiguration(clientID: "client-123", clientSecret: "secret"),
            tokenStore: tokenStore,
            transport: transport,
            now: { fixedNow }
        )

        let token = try await client.validAccessToken()
        #expect(token == "new-access")
        #expect(tokenStore.token?.refreshToken == "old-refresh")
        #expect(tokenStore.token?.expiresAt == fixedNow.addingTimeInterval(3_600))
    }

    @Test("Authorization code exchange persists token")
    func exchangeAuthorizationCodePersistsToken() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        let tokenStore = InMemoryTokenStore()
        let transport = MockHTTPTransport { request in
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            #expect(body.contains("grant_type=authorization_code"))
            #expect(body.contains("code_verifier=verifier"))
            #expect(body.contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A53682%2Fcallback"))

            let json = """
            {
              "access_token": "access-1",
              "refresh_token": "refresh-1",
              "expires_in": 3600,
              "token_type": "Bearer"
            }
            """
            return HTTPResponse(data: Data(json.utf8), statusCode: 200)
        }

        let client = GmailOAuthClient(
            configuration: GmailOAuthConfiguration(clientID: "client-123"),
            tokenStore: tokenStore,
            transport: transport,
            now: { fixedNow }
        )

        let token = try await client.exchangeAuthorizationCode(
            code: "auth-code",
            redirectURI: "http://127.0.0.1:53682/callback",
            codeVerifier: "verifier"
        )

        #expect(token.accessToken == "access-1")
        #expect(token.refreshToken == "refresh-1")
        #expect(tokenStore.token == token)
    }

    @Test("Local callback server receives code")
    func localCallbackServerReceivesCode() async throws {
        let server = OAuthCallbackServer()
        let port = try await server.start()
        defer { server.stop() }

        async let callback = server.waitForCallback(expectedState: "state-ok")

        let url = try #require(URL(string: "http://127.0.0.1:\(port)/callback?code=abc123&state=state-ok"))
        let (_, response) = try await URLSession.shared.data(from: url)
        let result = try await callback

        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(result.code == "abc123")
        #expect(result.state == "state-ok")
        #expect(result.error == nil)
    }
}
