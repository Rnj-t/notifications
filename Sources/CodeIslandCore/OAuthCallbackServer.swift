import Foundation
import Network

public enum OAuthCallbackServerError: Error, LocalizedError {
    case unableToBind
    case invalidRequest

    public var errorDescription: String? {
        switch self {
        case .unableToBind:
            return "Impossible de démarrer le serveur local OAuth."
        case .invalidRequest:
            return "Requête OAuth locale invalide."
        }
    }
}

public final class OAuthCallbackServer: @unchecked Sendable {
    private final class ResumeFlag: @unchecked Sendable {
        var didResume = false
    }

    private let queue = DispatchQueue(label: "com.codeisland.oauth-callback")
    private var listener: NWListener?
    private var continuation: CheckedContinuation<OAuthCallbackResult, Error>?
    private var pendingResult: OAuthCallbackResult?
    private var expectedState: String?

    public init() {}

    public func start() async throws -> UInt16 {
        guard let loopback = IPv4Address("127.0.0.1") else {
            throw OAuthCallbackServerError.unableToBind
        }

        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(loopback), port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UInt16, Error>) in
            let resumeFlag = ResumeFlag()

            listener.stateUpdateHandler = { state in
                guard !resumeFlag.didResume else { return }
                switch state {
                case .ready:
                    guard let port = listener.port?.rawValue, port > 0 else {
                        resumeFlag.didResume = true
                        continuation.resume(throwing: OAuthCallbackServerError.unableToBind)
                        return
                    }
                    resumeFlag.didResume = true
                    continuation.resume(returning: port)
                case .failed(let error):
                    resumeFlag.didResume = true
                    continuation.resume(throwing: error)
                case .cancelled:
                    resumeFlag.didResume = true
                    continuation.resume(throwing: CancellationError())
                default:
                    break
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.start(queue: self.queue)
        }
    }

    public func waitForCallback(expectedState: String) async throws -> OAuthCallbackResult {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<OAuthCallbackResult, Error>) in
            queue.async {
                self.expectedState = expectedState
                if let pending = self.pendingResult {
                    self.pendingResult = nil
                    continuation.resume(returning: self.validated(pending, expectedState: expectedState))
                } else {
                    self.continuation = continuation
                }
            }
        }
    }

    public func stop() {
        queue.async {
            self.listener?.cancel()
            self.listener = nil
            if let continuation = self.continuation {
                self.continuation = nil
                continuation.resume(throwing: CancellationError())
            }
        }
    }

    private func handle(_ connection: NWConnection) {
        queue.async {
            connection.start(queue: self.queue)
            self.receive(on: connection, accumulated: Data())
        }
    }

    private func receive(on connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            var buffer = accumulated
            if let data {
                buffer.append(data)
            }

            let headerTerminator = Data("\r\n\r\n".utf8)
            if buffer.range(of: headerTerminator) != nil || isComplete || buffer.count >= 65_536 {
                self.process(buffer, connection: connection)
            } else if error != nil {
                connection.cancel()
            } else {
                self.receive(on: connection, accumulated: buffer)
            }
        }
    }

    private func process(_ data: Data, connection: NWConnection) {
        let requestText = String(decoding: data, as: UTF8.self)
        guard let requestLine = requestText.components(separatedBy: "\r\n").first else {
            sendResponse(status: "400 Bad Request", body: "<p>Requête invalide.</p>", connection: connection)
            return
        }

        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET" else {
            sendResponse(status: "400 Bad Request", body: "<p>Requête invalide.</p>", connection: connection)
            return
        }

        let target = String(parts[1])
        guard let components = URLComponents(string: "http://127.0.0.1\(target)") else {
            sendResponse(status: "400 Bad Request", body: "<p>Requête invalide.</p>", connection: connection)
            return
        }

        var query: [String: String] = [:]
        for item in components.queryItems ?? [] {
            query[item.name] = item.value ?? ""
        }

        guard components.path == "/callback" else {
            sendResponse(status: "404 Not Found", body: "<p>Introuvable.</p>", connection: connection)
            return
        }

        let result = OAuthCallbackResult(
            code: query["code"],
            state: query["state"],
            error: query["error"],
            errorDescription: query["error_description"]
        )
        let success = result.error == nil && result.code != nil
        let body = success
            ? "<h1>Gmail connecté</h1><p>Vous pouvez fermer cet onglet et revenir dans Code Island.</p>"
            : "<h1>Connexion interrompue</h1><p>Revenez dans Code Island pour réessayer.</p>"

        sendResponse(status: success ? "200 OK" : "400 Bad Request", body: body, connection: connection)
        deliver(result)
    }

    private func sendResponse(status: String, body: String, connection: NWConnection) {
        let html = """
        <!doctype html>
        <html lang="fr">
        <head><meta charset="utf-8"><title>Code Island</title></head>
        <body style="font-family:-apple-system,BlinkMacSystemFont,sans-serif;margin:48px;line-height:1.5">
        \(body)
        </body>
        </html>
        """
        let bodyData = Data(html.utf8)
        let headers = [
            "HTTP/1.1 \(status)",
            "Content-Type: text/html; charset=utf-8",
            "Content-Length: \(bodyData.count)",
            "Connection: close",
            "",
            ""
        ].joined(separator: "\r\n")

        var responseData = Data(headers.utf8)
        responseData.append(bodyData)

        connection.send(content: responseData, completion: .contentProcessed { [weak self] _ in
            connection.cancel()
            self?.queue.async {
                self?.listener?.cancel()
                self?.listener = nil
            }
        })
    }

    private func deliver(_ result: OAuthCallbackResult) {
        guard expectedState != nil else {
            pendingResult = result
            return
        }

        if let continuation {
            self.continuation = nil
            continuation.resume(returning: validated(result, expectedState: expectedState ?? ""))
        } else {
            pendingResult = result
        }
    }

    private func validated(_ result: OAuthCallbackResult, expectedState: String) -> OAuthCallbackResult {
        guard let state = result.state, !state.isEmpty else {
            return OAuthCallbackResult(
                code: nil,
                state: result.state,
                error: "invalid_state",
                errorDescription: "Paramètre state manquant."
            )
        }

        guard state == expectedState else {
            return OAuthCallbackResult(
                code: nil,
                state: state,
                error: "invalid_state",
                errorDescription: "Paramètre state invalide."
            )
        }

        return result
    }
}
