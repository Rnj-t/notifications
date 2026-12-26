import Foundation
import Testing
@testable import CodeIslandCore

@Suite("OTP extractor")
struct OTPExtractorTests {
    private let extractor = OTPExtractor()

    @Test("Detects a GitHub verification code")
    func detectsGitHubVerificationCode() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let message = makeMessage(
            from: "GitHub <noreply@github.com>",
            subject: "Your GitHub verification code",
            body: "Your verification code is 482913. It expires in 10 minutes."
        )

        let result = try #require(extractor.extract(from: message, now: now))
        #expect(result.code == "482913")
        #expect(result.formattedCode == "482 913")
        #expect(result.confidence >= 0.55)
        #expect(result.expiresAt == now.addingTimeInterval(600))
    }

    @Test("Detects a DHL delivery code")
    func detectsDHLDeliveryCode() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let message = makeMessage(
            from: "DHL",
            subject: "DHL delivery update",
            body: "Your DHL delivery code is 774208. Use it at the door."
        )

        let result = try #require(extractor.extract(from: message, now: now))
        #expect(result.code == "774208")
        #expect(result.formattedCode == "774 208")
    }

    @Test("Detects an alphanumeric code")
    func detectsAlphanumericCode() throws {
        let message = makeMessage(
            from: "Acme Security",
            subject: "Your security verification code",
            body: "Enter this code to continue: 9F4K2L"
        )

        let result = try #require(extractor.extract(from: message))
        #expect(result.code == "9F4K2L")
        #expect(result.formattedCode == "9F4K2L")
    }

    @Test("Ignores a promotional coupon code")
    func ignoresPromotionalCouponCode() {
        let message = makeMessage(
            from: "Shop",
            subject: "A special offer just for you",
            body: "Get 20% off your next order with code SAVE20. Limited time."
        )

        #expect(extractor.extract(from: message) == nil)
    }

    @Test("Ignores a phone number")
    func ignoresPhoneNumber() {
        let message = makeMessage(
            from: "Support",
            subject: "We are here to help",
            body: "Call our support team at 0612345678 for assistance."
        )

        #expect(extractor.extract(from: message) == nil)
    }

    @Test("Ignores an order tracking number")
    func ignoresOrderTrackingNumber() {
        let message = makeMessage(
            from: "Shop",
            subject: "Your order has shipped",
            body: "Your order 12345678 has shipped. Track your parcel for details."
        )

        #expect(extractor.extract(from: message) == nil)
    }

    @Test("Extracts a code from an HTML body")
    func extractsCodeFromHTMLBody() throws {
        let html = "<html><body><p>Votre code de vérification est <b>123456</b>.</p><p>Il expire dans 5 minutes.</p></body></html>"
        let message = makeMessage(
            from: "Service <no-reply@example.com>",
            subject: "Code de vérification",
            mimeType: "text/html",
            body: html
        )

        let result = try #require(extractor.extract(from: message))
        #expect(result.code == "123456")
        #expect(result.formattedCode == "123 456")
    }

    private func makeMessage(
        from: String,
        subject: String,
        mimeType: String = "text/plain",
        body: String
    ) -> GmailMessage {
        let encoded = Data(body.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")

        return GmailMessage(
            id: UUID().uuidString,
            threadId: "thread",
            labelIds: ["INBOX", "UNREAD"],
            snippet: "",
            internalDate: "1800000000000",
            payload: GmailPayload(
                mimeType: mimeType,
                headers: [
                    GmailHeader(name: "From", value: from),
                    GmailHeader(name: "Subject", value: subject)
                ],
                body: GmailBody(size: body.utf8.count, data: encoded),
                parts: nil
            )
        )
    }
}
