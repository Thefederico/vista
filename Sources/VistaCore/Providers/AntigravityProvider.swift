import Foundation

public final class AntigravityProvider: UsageProvider, @unchecked Sendable {
    public let providerId: ProviderID = .antigravity
    public let capabilities = ProviderCapabilities(
        displayName: "Antigravity",
        shortLabel: "AGY",
        supportsQuota: true,
        isAlpha: false,
        statusNote: nil
    )

    private let quotaService: QuotaService
    private let scanner: TranscriptScanner

    public init(
        quotaService: QuotaService = QuotaService(),
        scanner: TranscriptScanner = TranscriptScanner()
    ) {
        self.quotaService = quotaService
        self.scanner = scanner
    }

    public func fetchQuota() async -> Result<QuotaSnapshot, Error>? {
        do {
            let snap = try await quotaService.fetchUsage()
            return .success(snap)
        } catch {
            return .failure(error)
        }
    }

    public func scanTokens(now: Date = Date()) -> Result<TokenSummary, Error> {
        .success(scanner.scan(now: now))
    }
}
