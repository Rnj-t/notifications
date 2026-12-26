import Foundation

public enum CodeSource: String, Codable, Sendable {
    case gmail
    case messages

    public var displayName: String {
        switch self {
        case .gmail:
            return "Gmail"
        case .messages:
            return "Messages"
        }
    }
}

public struct DetectedCode: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let code: String
    public let formattedCode: String
    public let source: CodeSource
    public let sender: String
    public let subject: String
    public let receivedAt: Date
    public let detectedAt: Date
    public let expiresAt: Date?
    public let confidence: Double

    public init(
        id: String,
        code: String,
        formattedCode: String,
        source: CodeSource,
        sender: String,
        subject: String,
        receivedAt: Date,
        detectedAt: Date,
        expiresAt: Date?,
        confidence: Double
    ) {
        self.id = id
        self.code = code
        self.formattedCode = formattedCode
        self.source = source
        self.sender = sender
        self.subject = subject
        self.receivedAt = receivedAt
        self.detectedAt = detectedAt
        self.expiresAt = expiresAt
        self.confidence = confidence
    }
}
