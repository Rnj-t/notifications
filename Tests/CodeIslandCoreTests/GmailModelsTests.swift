import Foundation
import Testing
@testable import CodeIslandCore

@Suite("Gmail models")
struct GmailModelsTests {
    @Test("Decodes a history page")
    func decodesHistoryPage() throws {
        let json = """
        {
          "history": [
            {
              "id": "123",
              "messagesAdded": [
                { "message": { "id": "m1", "threadId": "t1" } }
              ]
            }
          ],
          "historyId": "124"
        }
        """.data(using: .utf8)!

        let page = try JSONDecoder().decode(GmailHistoryPage.self, from: json)
        #expect(page.historyId == "124")
        #expect(page.history?.first?.messagesAdded?.first?.message?.id == "m1")
    }

    @Test("Extracts a multipart body and skips attachments")
    func extractsMultipartBodyAndSkipsAttachments() {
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

        #expect(message.bodyText == "Your verification code is 482913.")
        #expect(message.senderDisplayName == "GitHub")
        #expect(message.subjectHeader == "Your verification code")
        #expect(message.receivedDate == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test("Falls back to stripped HTML")
    func fallsBackToStrippedHTML() {
        let html = base64URL("<html><body><p>Votre code&nbsp;: <b>654321</b></p><br><p>Merci</p></body></html>")
        let message = GmailMessage(
            id: "m2",
            payload: GmailPayload(
                mimeType: "text/html",
                headers: [],
                body: GmailBody(data: html)
            )
        )

        let body = message.bodyText
        #expect(body.contains("Votre code : 654321"))
        #expect(!body.contains("<b>"))
    }

    private func base64URL(_ value: String) -> String {
        Data(value.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
