import Foundation

public actor GmailPoller {
    private let client: any GmailAPIClientProtocol
    private let historyStore: any GmailSyncStateStoring
    private let extractor: OTPExtractor
    private let interval: Duration
    private let freshnessWindow: TimeInterval
    private let now: @Sendable () -> Date
    private let maxHistoryPages: Int

    private var pollingTask: Task<Void, Never>?
    private var seenMessageIds = Set<String>()
    private var seenMessageOrder: [String] = []

    public init(
        client: any GmailAPIClientProtocol,
        historyStore: any GmailSyncStateStoring,
        extractor: OTPExtractor = OTPExtractor(),
        interval: Duration = .seconds(20),
        freshnessWindow: TimeInterval = 120,
        maxHistoryPages: Int = 5,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.client = client
        self.historyStore = historyStore
        self.extractor = extractor
        self.interval = interval
        self.freshnessWindow = freshnessWindow
        self.maxHistoryPages = maxHistoryPages
        self.now = now
    }

    public var isRunning: Bool {
        pollingTask != nil
    }

    public func start(
        onCodes: @escaping @Sendable ([DetectedCode]) -> Void,
        onError: @escaping @Sendable (Error) -> Void
    ) {
        guard pollingTask == nil else { return }

        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }

                do {
                    let codes = try await self.pollOnce()
                    if !codes.isEmpty {
                        onCodes(codes)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    onError(error)
                }

                do {
                    try await Task.sleep(for: self.interval)
                } catch {
                    return
                }
            }
        }
    }

    public func stop() {
        pollingTask?.cancel()
        pollingTask = nil
    }

    public func pollOnce() async throws -> [DetectedCode] {
        do {
            return try await performPoll()
        } catch GmailAPIError.historyExpired {
            let profile = try await client.getProfile()
            historyStore.saveHistoryId(profile.historyId)
            return []
        }
    }

    private func performPoll() async throws -> [DetectedCode] {
        guard let startHistoryId = historyStore.loadHistoryId() else {
            let profile = try await client.getProfile()
            historyStore.saveHistoryId(profile.historyId)
            return []
        }

        var pageToken: String?
        var pageCount = 0
        var latestHistoryId: String?
        var messageIDs: [String] = []
        var knownIDs = Set<String>()

        repeat {
            let page = try await client.listHistory(startHistoryId: startHistoryId, pageToken: pageToken)
            if let historyId = page.historyId {
                latestHistoryId = historyId
            }

            for history in page.history ?? [] {
                for added in history.messagesAdded ?? [] {
                    guard let message = added.message, !knownIDs.contains(message.id) else { continue }
                    knownIDs.insert(message.id)
                    messageIDs.append(message.id)
                }

                if (history.messagesAdded ?? []).isEmpty {
                    for message in history.messages ?? [] where !knownIDs.contains(message.id) {
                        knownIDs.insert(message.id)
                        messageIDs.append(message.id)
                    }
                }
            }

            pageToken = page.nextPageToken
            pageCount += 1
        } while pageToken != nil && pageCount < maxHistoryPages

        if let latestHistoryId {
            historyStore.saveHistoryId(latestHistoryId)
        }

        let currentDate = now()
        let earliestAcceptedDate = currentDate.addingTimeInterval(-freshnessWindow)
        var detectedCodes: [DetectedCode] = []

        for messageID in messageIDs {
            if seenMessageIds.contains(messageID) {
                continue
            }

            let message: GmailMessage
            do {
                message = try await client.getMessage(id: messageID)
            } catch {
                continue
            }

            markSeen(messageID)

            guard let receivedAt = message.receivedDate, receivedAt >= earliestAcceptedDate else {
                continue
            }
            guard let extraction = extractor.extract(from: message, now: currentDate) else {
                continue
            }

            let sender = message.senderDisplayName.isEmpty ? "Gmail" : message.senderDisplayName
            detectedCodes.append(
                DetectedCode(
                    id: message.id,
                    code: extraction.code,
                    formattedCode: extraction.formattedCode,
                    source: .gmail,
                    sender: sender,
                    subject: message.subjectHeader,
                    receivedAt: receivedAt,
                    detectedAt: currentDate,
                    expiresAt: extraction.expiresAt,
                    confidence: extraction.confidence
                )
            )
        }

        return detectedCodes
    }

    private func markSeen(_ messageID: String) {
        seenMessageIds.insert(messageID)
        seenMessageOrder.append(messageID)
        if seenMessageOrder.count > 500 {
            let removed = seenMessageOrder.removeFirst()
            seenMessageIds.remove(removed)
        }
    }
}
