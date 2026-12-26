import AppKit
import CodeIslandCore
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    enum ConnectionState: Equatable {
        case disconnected
        case connecting
        case connected
        case needsReconnect
    }

    @Published var clientID: String = ""
    @Published var clientSecret: String = ""
    @Published var accountEmail: String?
    @Published var connectionState: ConnectionState = .disconnected
    @Published var recentCodes: [DetectedCode] = []
    @Published var isPollingEnabled: Bool = true
    @Published var isBusy: Bool = false
    @Published var lastError: String?

    let islandController = IslandController()

    private let configurationStore: KeychainGmailConfigurationStore
    private let tokenStore: KeychainTokenStore
    private let historyStore: UserDefaultsGmailSyncStateStore
    private let transport: URLSessionHTTPTransport

    private var oauthClient: GmailOAuthClient?
    private var apiClient: GmailAPIClient?
    private var poller: GmailPoller?
    private var callbackServer: OAuthCallbackServer?
    private var hasRestoredSession = false

    private static let accountEmailKey = "gmail.accountEmail"

    init(
        configurationStore: KeychainGmailConfigurationStore = KeychainGmailConfigurationStore(),
        tokenStore: KeychainTokenStore = KeychainTokenStore(),
        historyStore: UserDefaultsGmailSyncStateStore = UserDefaultsGmailSyncStateStore(),
        transport: URLSessionHTTPTransport = URLSessionHTTPTransport()
    ) {
        self.configurationStore = configurationStore
        self.tokenStore = tokenStore
        self.historyStore = historyStore
        self.transport = transport

        if let configuration = try? configurationStore.loadConfiguration() {
            clientID = configuration.clientID
            clientSecret = configuration.clientSecret
        }
        accountEmail = UserDefaults.standard.string(forKey: Self.accountEmailKey)
    }

    var statusTitle: String {
        switch connectionState {
        case .disconnected:
            return "Non connecté"
        case .connecting:
            return "Connexion en cours"
        case .connected:
            return "Connecté"
        case .needsReconnect:
            return "Reconnexion requise"
        }
    }

    var canConnect: Bool {
        !clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isBusy
    }

    func restoreSessionIfNeeded() async {
        guard !hasRestoredSession else { return }
        hasRestoredSession = true

        let storedToken = try? tokenStore.loadToken()
        guard
            let configuration = try? configurationStore.loadConfiguration(),
            storedToken != nil
        else {
            return
        }

        makeClients(configuration: configuration)
        connectionState = .connected
        if accountEmail == nil {
            accountEmail = UserDefaults.standard.string(forKey: Self.accountEmailKey)
        }
        startPollerIfNeeded()
    }

    func connectGmail() async {
        let trimmedClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedClientID.isEmpty else {
            lastError = "Renseignez d’abord un Client ID OAuth Gmail."
            return
        }

        isBusy = true
        lastError = nil
        connectionState = .connecting

        let configuration = GmailOAuthConfiguration(
            clientID: trimmedClientID,
            clientSecret: clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        do {
            try configurationStore.saveConfiguration(configuration)
            makeClients(configuration: configuration)
            guard let oauthClient, let apiClient else {
                throw GmailOAuthError.invalidConfiguration
            }

            let verifier = OAuthPKCE.generateCodeVerifier()
            let state = OAuthPKCE.generateState()
            let server = OAuthCallbackServer()
            callbackServer = server

            let port = try await server.start()
            let redirectURI = "http://127.0.0.1:\(port)/callback"
            let authorizationURL = try GmailOAuthURLBuilder.authorizationURL(
                configuration: configuration,
                redirectURI: redirectURI,
                state: state,
                codeChallenge: OAuthPKCE.challenge(for: verifier)
            )

            let callback = try await waitForOAuthCallback(
                server: server,
                expectedState: state,
                authorizationURL: authorizationURL
            )

            if let error = callback.error {
                throw GmailOAuthError.authorizationDenied(callback.errorDescription ?? error)
            }
            guard let code = callback.code else {
                throw GmailOAuthError.missingAuthorizationCode
            }

            _ = try await oauthClient.exchangeAuthorizationCode(
                code: code,
                redirectURI: redirectURI,
                codeVerifier: verifier
            )

            let profile = try await apiClient.getProfile()
            accountEmail = profile.emailAddress
            UserDefaults.standard.set(profile.emailAddress, forKey: Self.accountEmailKey)
            historyStore.saveHistoryId(profile.historyId)

            self.oauthClient = oauthClient
            self.apiClient = apiClient
            connectionState = .connected
            startPollerIfNeeded()
        } catch {
            connectionState = .disconnected
            lastError = error.localizedDescription
        }

        callbackServer?.stop()
        callbackServer = nil
        isBusy = false
    }

    func disconnectGmail() async {
        if let poller {
            await poller.stop()
        }
        poller = nil
        oauthClient = nil
        apiClient = nil
        try? tokenStore.removeToken()
        historyStore.clearHistoryId()
        UserDefaults.standard.removeObject(forKey: Self.accountEmailKey)
        accountEmail = nil
        recentCodes = []
        islandController.clear()
        connectionState = .disconnected
        lastError = nil
    }

    func setPollingEnabled(_ enabled: Bool) {
        isPollingEnabled = enabled
        if enabled {
            startPollerIfNeeded()
        } else if let poller {
            Task {
                await poller.stop()
            }
        }
    }

    func pollNow() async {
        guard let apiClient else {
            lastError = "Connectez Gmail avant de lancer une vérification."
            return
        }

        if poller == nil {
            poller = GmailPoller(client: apiClient, historyStore: historyStore, interval: .seconds(20))
        }
        guard let poller else { return }

        isBusy = true
        defer { isBusy = false }

        do {
            let codes = try await poller.pollOnce()
            receiveCodes(codes)
            lastError = nil
        } catch {
            handlePollingError(error)
        }
    }

    private func makeClients(configuration: GmailOAuthConfiguration) {
        let oauth = GmailOAuthClient(
            configuration: configuration,
            tokenStore: tokenStore,
            transport: transport
        )
        let api = GmailAPIClient(
            tokenProvider: oauth,
            transport: transport
        )
        oauthClient = oauth
        apiClient = api
    }

    private func waitForOAuthCallback(
        server: OAuthCallbackServer,
        expectedState: String,
        authorizationURL: URL
    ) async throws -> OAuthCallbackResult {
        guard NSWorkspace.shared.open(authorizationURL) else {
            throw GmailOAuthError.invalidAuthorizationURL
        }

        return try await withThrowingTaskGroup(of: OAuthCallbackResult.self) { group in
            group.addTask {
                try await server.waitForCallback(expectedState: expectedState)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(300))
                throw GmailOAuthError.authorizationDenied("Délai d’autorisation dépassé.")
            }

            guard let result = try await group.next() else {
                group.cancelAll()
                throw GmailOAuthError.invalidAuthorizationURL
            }
            group.cancelAll()
            return result
        }
    }

    private func startPollerIfNeeded() {
        guard isPollingEnabled, let apiClient else { return }
        if poller == nil {
            poller = GmailPoller(client: apiClient, historyStore: historyStore, interval: .seconds(20))
        }
        guard let poller else { return }

        Task { [weak self] in
            guard let self else { return }
            let onCodes: @Sendable ([DetectedCode]) -> Void = { [weak self] codes in
                Task { @MainActor in
                    self?.receiveCodes(codes)
                }
            }
            let onError: @Sendable (Error) -> Void = { [weak self] error in
                Task { @MainActor in
                    self?.handlePollingError(error)
                }
            }
            await poller.start(onCodes: onCodes, onError: onError)
        }
    }

    private func receiveCodes(_ codes: [DetectedCode]) {
        guard !codes.isEmpty else { return }
        let existingIDs = Set(recentCodes.map(\.id))
        let newCodes = codes.filter { !existingIDs.contains($0.id) }
        guard !newCodes.isEmpty else { return }

        islandController.present(newCodes)
        recentCodes = (newCodes + recentCodes)
            .sorted { $0.detectedAt > $1.detectedAt }
            .prefix(20)
            .map { $0 }
    }

    #if DEBUG
    func triggerDebugGmailCode() {
        let now = Date()
        let code = DetectedCode(
            id: "debug-\(UUID().uuidString)",
            code: "482913",
            formattedCode: "482 913",
            source: .gmail,
            sender: "GitHub (démo)",
            subject: "Test Dynamic Island — aucun vrai email",
            receivedAt: now,
            detectedAt: now,
            expiresAt: now.addingTimeInterval(600),
            confidence: 1.0
        )
        receiveCodes([code])
    }
    #endif

    private func handlePollingError(_ error: Error) {
        lastError = error.localizedDescription
        if let oauthError = error as? GmailOAuthError {
            switch oauthError {
            case .notAuthenticated, .refreshTokenMissing:
                connectionState = .needsReconnect
                if let poller {
                    Task {
                        await poller.stop()
                    }
                }
            default:
                break
            }
        }
    }
}
