import Foundation

public struct GmailProfile: Decodable, Equatable, Sendable {
    public let emailAddress: String
    public let historyId: String
    public let messagesTotal: Int?
    public let threadsTotal: Int?

    public init(emailAddress: String, historyId: String, messagesTotal: Int? = nil, threadsTotal: Int? = nil) {
        self.emailAddress = emailAddress
        self.historyId = historyId
        self.messagesTotal = messagesTotal
        self.threadsTotal = threadsTotal
    }
}

public struct GmailMessageRef: Decodable, Equatable, Sendable {
    public let id: String
    public let threadId: String?

    public init(id: String, threadId: String? = nil) {
        self.id = id
        self.threadId = threadId
    }
}

public struct GmailMessageAdded: Decodable, Equatable, Sendable {
    public let message: GmailMessageRef?

    public init(message: GmailMessageRef?) {
        self.message = message
    }
}

public struct GmailHistory: Decodable, Equatable, Sendable {
    public let id: String?
    public let messagesAdded: [GmailMessageAdded]?
    public let messages: [GmailMessageRef]?

    public init(
        id: String? = nil,
        messagesAdded: [GmailMessageAdded]? = nil,
        messages: [GmailMessageRef]? = nil
    ) {
        self.id = id
        self.messagesAdded = messagesAdded
        self.messages = messages
    }
}

public struct GmailHistoryPage: Decodable, Equatable, Sendable {
    public let history: [GmailHistory]?
    public let nextPageToken: String?
    public let historyId: String?

    public init(history: [GmailHistory]? = nil, nextPageToken: String? = nil, historyId: String? = nil) {
        self.history = history
        self.nextPageToken = nextPageToken
        self.historyId = historyId
    }
}

public struct GmailMessage: Decodable, Equatable, Sendable {
    public let id: String
    public let threadId: String?
    public let labelIds: [String]?
    public let snippet: String?
    public let internalDate: String?
    public let payload: GmailPayload?

    public init(
        id: String,
        threadId: String? = nil,
        labelIds: [String]? = nil,
        snippet: String? = nil,
        internalDate: String? = nil,
        payload: GmailPayload? = nil
    ) {
        self.id = id
        self.threadId = threadId
        self.labelIds = labelIds
        self.snippet = snippet
        self.internalDate = internalDate
        self.payload = payload
    }

    public var headers: [String: String] {
        var result: [String: String] = [:]
        for header in payload?.headers ?? [] {
            result[header.name.lowercased()] = header.value
        }
        return result
    }

    public var fromHeader: String {
        headers["from"] ?? ""
    }

    public var subjectHeader: String {
        headers["subject"] ?? ""
    }

    public var senderDisplayName: String {
        let value = fromHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let opening = value.firstIndex(of: "<"), let closing = value.firstIndex(of: ">"), opening < closing else {
            return value
        }

        let name = value[..<opening].trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            return name
        }

        let email = value[value.index(after: opening)..<closing].trimmingCharacters(in: .whitespacesAndNewlines)
        return email.isEmpty ? value : email
    }

    public var receivedDate: Date? {
        guard let internalDate, let milliseconds = Double(internalDate) else {
            return nil
        }
        return Date(timeIntervalSince1970: milliseconds / 1_000)
    }

    public var bodyText: String {
        guard let payload else {
            return snippet ?? ""
        }

        var plainParts: [String] = []
        var htmlParts: [String] = []
        Self.collectText(from: payload, plainParts: &plainParts, htmlParts: &htmlParts)

        if !plainParts.isEmpty {
            return plainParts.joined(separator: "\n")
        }
        if !htmlParts.isEmpty {
            return htmlParts.joined(separator: "\n")
        }
        return snippet ?? ""
    }

    private static func collectText(
        from part: GmailPayload,
        plainParts: inout [String],
        htmlParts: inout [String]
    ) {
        if let filename = part.filename, !filename.isEmpty {
            return
        }

        if let encoded = part.body?.data,
           let data = decodeBase64URL(encoded),
           let decoded = String(data: data, encoding: .utf8) {
            let mimeType = part.mimeType?.lowercased() ?? ""
            if mimeType == "text/html" {
                htmlParts.append(stripHTML(decoded))
            } else if mimeType == "text/plain" || mimeType.isEmpty {
                plainParts.append(decoded)
            }
        }

        for child in part.parts ?? [] {
            collectText(from: child, plainParts: &plainParts, htmlParts: &htmlParts)
        }
    }

    public static func decodeBase64URL(_ value: String) -> Data? {
        var normalized = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()

        let remainder = normalized.count % 4
        if remainder > 0 {
            normalized += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: normalized, options: .ignoreUnknownCharacters)
    }

    public static func stripHTML(_ html: String) -> String {
        var text = html
        let replacements = [
            ("(?is)<script[^>]*>.*?</script>", " "),
            ("(?is)<style[^>]*>.*?</style>", " "),
            ("(?i)<br\\s*/?>", "\n"),
            ("(?i)</p\\s*>", "\n"),
            ("(?is)<[^>]+>", " ")
        ]

        for (pattern, replacement) in replacements {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }

        let entities = [
            "&nbsp;": " ",
            "&amp;": "&",
            "&lt;": "<",
            "&gt;": ">",
            "&quot;": "\"",
            "&#39;": "'",
            "&#x27;": "'",
            "&apos;": "'"
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement, options: .caseInsensitive)
        }

        text = text.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: " *\\n *", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct GmailPayload: Decodable, Equatable, Sendable {
    public let partId: String?
    public let mimeType: String?
    public let filename: String?
    public let headers: [GmailHeader]?
    public let body: GmailBody?
    public let parts: [GmailPayload]?

    public init(
        partId: String? = nil,
        mimeType: String? = nil,
        filename: String? = nil,
        headers: [GmailHeader]? = nil,
        body: GmailBody? = nil,
        parts: [GmailPayload]? = nil
    ) {
        self.partId = partId
        self.mimeType = mimeType
        self.filename = filename
        self.headers = headers
        self.body = body
        self.parts = parts
    }
}

public struct GmailHeader: Decodable, Equatable, Sendable {
    public let name: String
    public let value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public struct GmailBody: Decodable, Equatable, Sendable {
    public let size: Int?
    public let data: String?

    public init(size: Int? = nil, data: String? = nil) {
        self.size = size
        self.data = data
    }
}
