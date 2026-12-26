import Foundation
import Testing
@testable import CodeIslandCore

@Suite("Gmail poller")
struct GmailPollerTests {
    private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("First poll stores the baseline without emitting messages")
    func firstPollStoresBaselineWithoutEmittingMessages() async throws {
        let store = InMemoryHistoryStore()
        let client = MockGmailClient(
            profileResult: .success(GmailProfile(emailAddress: "me@example.com", historyId: "500"))
        )
        let poller = GmailPoller(client: client, historyStore: store, now: { [fixedNow] in fixedNow })

        let codes = try await poller.pollOnce()

        #expect(codes.isEmpty)
        #expect(store.historyId == "500")
        #expect(client.historyRequests.isEmpty)
        #expect(client.requestedMessageIDs.isEmpty)
    }

    @Test("Polling emits a new code and advances history")
    func pollingEmitsNewCodeAndAdvancesHistory() async throws {
        let store = InMemoryHistoryStore()
        store.historyId = "100"

        let message = makeMessage(
            id: "m1",
            receivedAt: fixedNow.addingTimeInterval(-10),
            body: "Your verification code is 482913. It expires in 10 minutes."
        )
        let page = GmailHistoryPage(
            history: [
                GmailHistory(
                    id: "101",
                    messagesAdded: [GmailMessageAdded(message: GmailMessageRef(id: "m1"))]
                )
            ],
            historyId: "101"
        )
        let client = MockGmailClient(
            historyResults: [.success(page)],
            messages: ["m1": message]
        )
        let poller = GmailPoller(client: client, historyStore: store, now: { [fixedNow] in fixedNow })

        let codes = try await poller.pollOnce()

        #expect(codes.map(\.code) == ["482913"])
        #expect(codes.first?.formattedCode == "482 913")
        #expect(codes.first?.source == .gmail)
        #expect(store.historyId == "101")
        #expect(client.historyRequests.first?.startHistoryId == "100")
        #expect(client.requestedMessageIDs == ["m1"])

        let secondResult = try await poller.pollOnce()
        #expect(secondResult.isEmpty)
    }

    @Test("Stale message does not trigger the island")
    func staleMessageDoesNotTriggerIsland() async throws {
        let store = InMemoryHistoryStore()
        store.historyId = "100"

        let message = makeMessage(
            id: "m-old",
            receivedAt: fixedNow.addingTimeInterval(-600),
            body: "Your verification code is 482913."
        )
        let page = GmailHistoryPage(
            history: [
                GmailHistory(
                    messagesAdded: [GmailMessageAdded(message: GmailMessageRef(id: "m-old"))]
                )
            ],
            historyId: "102"
        )
        let client = MockGmailClient(
            historyResults: [.success(page)],
            messages: ["m-old": message]
        )
        let poller = GmailPoller(
            client: client,
            historyStore: store,
            freshnessWindow: 120,
            now: { [fixedNow] in fixedNow }
        )

        let codes = try await poller.pollOnce()

        #expect(codes.isEmpty)
        #expect(store.historyId == "102")
        #expect(client.requestedMessageIDs == ["m-old"])
    }

    @Test("Expired history rebaselines silently")
    func expiredHistoryRebaselinesSilently() async throws {
        let store = InMemoryHistoryStore()
        store.historyId = "100"

        let client = MockGmailClient(
            profileResult: .success(GmailProfile(emailAddress: "me@example.com", historyId: "900")),
            historyResults: [.failure(GmailAPIError.historyExpired)]
        )
        let poller = GmailPoller(client: client, historyStore: store, now: { [fixedNow] in fixedNow })

        let codes = try await poller.pollOnce()

        #expect(codes.isEmpty)
        #expect(store.historyId == "900")
    }

    private func makeMessage(id: String, receivedAt: Date, body: String) -> GmailMessage {
        let encoded = Data(body.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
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
                    GmailHeader(name: "From", value: "GitHub <noreply@github.com>"),
                    GmailHeader(name: "Subject", value: "Your verification code")
                ],
                body: GmailBody(size: body.utf8.count, data: encoded)
            )
        )
    }
}
