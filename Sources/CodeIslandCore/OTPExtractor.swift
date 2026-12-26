import Foundation

public struct OTPExtraction: Equatable, Sendable {
    public let code: String
    public let formattedCode: String
    public let confidence: Double
    public let expiresAt: Date?

    public init(code: String, formattedCode: String, confidence: Double, expiresAt: Date?) {
        self.code = code
        self.formattedCode = formattedCode
        self.confidence = confidence
        self.expiresAt = expiresAt
    }
}

public struct OTPExtractor: Sendable {
    private static let positiveKeywords = [
        "code", "otp", "passcode", "verification", "vérification", "verify",
        "confirmer", "confirmation", "security", "sécurité", "sign in", "sign-in",
        "login", "connexion", "2fa", "mfa", "one-time", "one time", "validation",
        "valider", "authenticate", "authentification", "mot de passe"
    ]

    private static let negativeKeywords = [
        "order", "commande", "colis", "tracking", "suivi", "facture", "invoice",
        "total", "amount", "montant", "promo", "coupon", "offer", "sale", "remise",
        "réduction", "téléphone", "phone", "appelez", "call", "support", "ticket"
    ]

    private static let numericPattern = "(?<![A-Za-z0-9])([0-9]{4,8})(?![A-Za-z0-9])"
    private static let alphanumericPattern = "(?<![A-Za-z0-9])([A-Z0-9-]{5,8})(?![A-Za-z0-9])"
    private static let expiryPatterns: [(pattern: String, unitContains: [String], multiplier: TimeInterval)] = [
        ("(?i)expires?\\s+in\\s+(\\d+)\\s*(minutes?|mins?|hours?|hrs?|h)\\b", ["hour", "hr", "h"], 3_600),
        ("(?i)valid\\s+for\\s+(\\d+)\\s*(minutes?|mins?|hours?|hrs?|h)\\b", ["hour", "hr", "h"], 3_600),
        ("(?i)expire\\s+dans\\s+(\\d+)\\s*(minutes?|mins?|heures?|h)\\b", ["heure"], 3_600),
        ("(?i)valable\\s+(\\d+)\\s*(minutes?|mins?|heures?|h)\\b", ["heure"], 3_600)
    ]

    public init() {}

    public func extract(from message: GmailMessage, now: Date = Date()) -> OTPExtraction? {
        extract(
            subject: message.subjectHeader,
            sender: message.senderDisplayName,
            body: message.bodyText,
            snippet: message.snippet ?? "",
            now: now
        )
    }

    public func extract(
        subject: String,
        sender: String = "",
        body: String,
        snippet: String = "",
        now: Date = Date()
    ) -> OTPExtraction? {
        let bodyText = [body, snippet]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
        let combined = [subject, sender, bodyText]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        guard !combined.isEmpty else {
            return nil
        }

        let nsText = combined as NSString
        let lowered = combined.lowercased()
        let hasGlobalPositive = Self.positiveKeywords.contains { lowered.contains($0) }
        let subjectLowered = subject.lowercased()
        let subjectHasPositive = Self.positiveKeywords.contains { subjectLowered.contains($0) }

        var candidates: [(value: String, location: Int, matchedText: String)] = []

        for pattern in [Self.numericPattern, Self.alphanumericPattern] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let matches = regex.matches(in: combined, range: NSRange(location: 0, length: nsText.length))
            for match in matches {
                guard match.numberOfRanges >= 2, match.range(at: 1).location != NSNotFound else { continue }
                let raw = nsText.substring(with: match.range(at: 1))
                let normalized = Self.normalizeCandidate(raw)
                guard Self.isPlausibleCandidate(normalized) else { continue }
                candidates.append((normalized, match.range(at: 1).location, raw))
            }
        }

        let deduplicated = Dictionary(grouping: candidates, by: { "\($0.location):\($0.value)" })
            .compactMap { $0.value.first }
            .sorted { $0.location < $1.location }

        guard !deduplicated.isEmpty else {
            return nil
        }

        var best: (value: String, score: Double)?

        for candidate in deduplicated {
            let candidateRange = NSRange(location: candidate.location, length: candidate.matchedText.utf16.count)
            let localContext = Self.context(
                around: candidateRange,
                in: nsText,
                radius: 55
            ).lowercased()

            var score = 0.15
            if hasGlobalPositive { score += 0.10 }
            if Self.positiveKeywords.contains(where: { localContext.contains($0) }) { score += 0.30 }
            if subjectHasPositive { score += 0.20 }
            if subject.lowercased().contains(candidate.value) { score += 0.10 }
            if Self.negativeKeywords.contains(where: { localContext.contains($0) }) { score -= 0.35 }
            if localContext.contains("%") || localContext.contains("€") { score -= 0.20 }

            if candidate.value.allSatisfy(\.isNumber) {
                switch candidate.value.count {
                case 6: score += 0.05
                case 7, 8: score += 0.03
                default: break
                }
            }

            if score > (best?.score ?? 0) {
                best = (candidate.value, score)
            }
        }

        guard let best, best.score >= 0.55 else {
            return nil
        }

        return OTPExtraction(
            code: best.value,
            formattedCode: Self.format(best.value),
            confidence: min(best.score, 1.0),
            expiresAt: Self.parseExpiry(in: combined, now: now)
        )
    }

    private static func normalizeCandidate(_ value: String) -> String {
        value.uppercased().trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private static func isPlausibleCandidate(_ value: String) -> Bool {
        let characters = Array(value)
        guard characters.count >= 4, characters.count <= 8 else {
            return false
        }

        let hasDigit = characters.contains(where: \.isNumber)
        let hasLetter = characters.contains { $0.isLetter }
        let hasOnlyValidCharacters = characters.allSatisfy { $0.isNumber || $0.isLetter || $0 == "-" }
        guard hasDigit, hasOnlyValidCharacters else {
            return false
        }

        if hasLetter {
            return characters.count >= 5
        }
        return true
    }

    private static func context(around range: NSRange, in text: NSString, radius: Int) -> String {
        let start = max(0, range.location - radius)
        let end = min(text.length, NSMaxRange(range) + radius)
        guard end > start else { return "" }
        return text.substring(with: NSRange(location: start, length: end - start))
    }

    private static func parseExpiry(in text: String, now: Date) -> Date? {
        let nsText = text as NSString
        for item in expiryPatterns {
            guard let regex = try? NSRegularExpression(pattern: item.pattern) else { continue }
            guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: nsText.length)) else { continue }
            guard match.numberOfRanges >= 3 else { continue }

            let amountString = nsText.substring(with: match.range(at: 1))
            let unit = nsText.substring(with: match.range(at: 2)).lowercased()
            guard let amount = Double(amountString), amount > 0 else { continue }
            let multiplier = item.unitContains.contains(where: { unit.contains($0) }) ? item.multiplier : 60
            return now.addingTimeInterval(amount * multiplier)
        }
        return nil
    }

    public static func format(_ code: String) -> String {
        let characters = Array(code)
        if characters.allSatisfy(\.isNumber) {
            if characters.count == 6 {
                return "\(String(characters.prefix(3))) \(String(characters.suffix(3)))"
            }
            if characters.count == 8 {
                return "\(String(characters.prefix(4))) \(String(characters.suffix(4)))"
            }
        }
        return code
    }
}
