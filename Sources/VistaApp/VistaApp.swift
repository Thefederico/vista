import AppKit
import Combine
import SwiftUI
import VistaCore

@main
struct VistaMain {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--probe") {
            runProbe()
            return
        }
        if let idx = args.firstIndex(of: "--render-shot"), idx + 1 < args.count {
            let outPath = args[idx + 1]
            let variant = args.firstIndex(of: "--variant").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "instrument"
            MainActor.assumeIsolated {
                renderShot(to: outPath, variant: variant)
            }
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    @MainActor
    static func renderShot(to path: String, variant: String) {
        let store = VistaStore()
        let prefs = VistaPreferences(defaults: UserDefaults(suiteName: "vista.shot.\(variant)") ?? .standard)
        let now = Date()

        let isLow = variant == "low-quota"
        let isEmpty = variant == "empty"
        let isGlass = variant == "glass"
        let isSettings = variant == "settings"
        let isNoExtras = variant == "no-extras"

        if variant == "menubar" {
            renderMenuBarStrip(to: path)
            return
        }

        prefs.theme = isGlass ? .glass : .instrument
        prefs.showDailyChart = !isNoExtras
        prefs.showRecentSessions = !isNoExtras && !isSettings

        if isEmpty {
            store.quota = nil
            store.quotaError = "Could not find agy CLI in PATH or ~/.local/bin."
            store.tokens = .empty
        } else {
            store.quota = QuotaSnapshot(
                groups: [
                    QuotaGroup(name: "Gemini Models", buckets: [
                        QuotaBucket(id: "gemini-5h", name: "Five Hour Limit", window: "5h", remainingFraction: isLow ? 0.14 : 0.92, resetTime: now.addingTimeInterval(3 * 3600 + 31 * 60)),
                        QuotaBucket(id: "gemini-weekly", name: "Weekly Limit", window: "weekly", remainingFraction: isLow ? 0.38 : 0.91, resetTime: now.addingTimeInterval(5 * 86400 + 9 * 3600))
                    ]),
                    QuotaGroup(name: "Claude and GPT models", buckets: [
                        QuotaBucket(id: "3p-5h", name: "Five Hour Limit", window: "5h", remainingFraction: 1.0),
                        QuotaBucket(id: "3p-weekly", name: "Weekly Limit", window: "weekly", remainingFraction: 1.0)
                    ])
                ],
                fetchedAt: now
            )

            let cal = Calendar.current
            let startToday = cal.startOfDay(for: now)
            let dayFmt = DateFormatter()
            dayFmt.dateFormat = "EEE"
            let sampleDaily: [DailyTokenPoint] = (0..<7).reversed().map { offset in
                let day = cal.date(byAdding: .day, value: -offset, to: startToday) ?? startToday
                let totals: [Int64] = [18_400_000, 31_200_000, 12_500_000, 26_100_000, 41_900_000, 16_000_000, 10_738_199]
                let idx = 6 - offset
                return DailyTokenPoint(
                    dayStart: day,
                    label: dayFmt.string(from: day),
                    counts: TokenCounts(input: totals[idx] * 7 / 10, cacheRead: totals[idx] * 2 / 10, output: totals[idx] / 10, turns: 24)
                )
            }

            store.tokens = TokenSummary(
                today: TokenCounts(input: 7_200_000, cacheRead: 2_800_000, output: 738_199, thinking: 120_000, turns: 42),
                last7Days: TokenCounts(input: 98_400_000, cacheRead: 51_200_000, output: 7_233_676, thinking: 820_000, turns: 480),
                allTime: TokenCounts(input: 310_000_000, cacheRead: 155_000_000, output: 22_543_771, thinking: 2_400_000, turns: 1620),
                byModelToday: [
                    ModelTokenUsage(model: "gemini-4-hydrogen-medium", counts: TokenCounts(input: 5_100_000, cacheRead: 2_100_000, output: 510_000, turns: 28)),
                    ModelTokenUsage(model: "gemini-4-neon-high", counts: TokenCounts(input: 2_100_000, cacheRead: 700_000, output: 228_199, turns: 14))
                ],
                byModel7Days: [],
                byModelAllTime: [],
                daily7Days: sampleDaily,
                recentSessions: [
                    SessionTokenUsage(conversationId: "demo-1", title: "Menu bar quota visualizer", lastModified: now.addingTimeInterval(-300), counts: TokenCounts(input: 2_400_000, output: 180_000, turns: 12), primaryModel: "gemini-4-hydrogen-medium"),
                    SessionTokenUsage(conversationId: "demo-2", title: "API latency benchmark", lastModified: now.addingTimeInterval(-3600), counts: TokenCounts(input: 1_900_000, output: 120_000, turns: 9), primaryModel: "gemini-4-neon-high"),
                    SessionTokenUsage(conversationId: "demo-3", title: "SQLite WAL reader audit", lastModified: now.addingTimeInterval(-9200), counts: TokenCounts(input: 980_000, output: 64_000, turns: 6), primaryModel: "gemini-4-carbon-low")
                ],
                scannedFiles: 71,
                skippedMalformedLines: 0,
                scanDurationMs: 94.2,
                scannedAt: now
            )
        }

        let view = PopoverView(store: store, prefs: prefs, initialSettingsOpen: isSettings, enableScroll: false)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        if let nsImage = renderer.nsImage,
           let tiff = nsImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
            print("WROTE_SHOT=\(path)")
        }
    }

    @MainActor
    static func renderMenuBarStrip(to path: String) {
        let strip = VStack(alignment: .leading, spacing: 10) {
            Text("MACOS MENU BAR MODES")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(1.0)
                .foregroundStyle(Color(red: 0.561, green: 0.639, blue: 0.749))

            ForEach([
                ("Both (92% · 10.9M)", " 92% · 10.9M", 0.92, false),
                ("Quota (92%)", " 92%", 0.92, false),
                ("Tokens (10.9M)", " 10.9M", 0.92, false),
                ("Icon only", "", 0.92, false),
                ("Low-Quota Alert (14% · 10.9M)", " 14% · 10.9M", 0.14, true)
            ], id: \.0) { row in
                HStack {
                    Text(row.0)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(red: 0.561, green: 0.639, blue: 0.749))
                    Spacer()
                    HStack(spacing: 4) {
                        Image(nsImage: LowQuotaBadge.renderStatusIcon(fraction: row.2, showWarningDot: row.3))
                            .renderingMode(row.3 ? .original : .template)
                            .foregroundStyle(Color.white)
                        if !row.1.isEmpty {
                            Text(row.1.trimmingCharacters(in: .whitespaces))
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.white)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 5))
                }
            }
        }
        .padding(14)
        .frame(width: 376)
        .background(Color(red: 0.043, green: 0.071, blue: 0.125))
        .preferredColorScheme(.dark)

        let renderer = ImageRenderer(content: strip)
        renderer.scale = 2.0
        if let nsImage = renderer.nsImage,
           let tiff = nsImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: path))
            print("WROTE_SHOT=\(path)")
        }
    }

    static func runProbe() {
        let scanner = TranscriptScanner()
        let summary = scanner.scan()
        print("SCAN_MS=\(String(format: "%.1f", summary.scanDurationMs))")
        print("FILES=\(summary.scannedFiles) MALFORMED=\(summary.skippedMalformedLines)")
        print("TODAY=\(summary.today.total) 7D=\(summary.last7Days.total) ALL=\(summary.allTime.total)")
        if let agyPath = AgyLocator.resolveAgyPath() {
            print("AGY_PATH=\(agyPath)")
        } else {
            print("AGY_PATH=MISSING")
        }

        let sem = DispatchSemaphore(value: 0)
        Task {
            let service = QuotaService()
            do {
                let snap = try await service.fetchUsage()
                for g in snap.groups {
                    for b in g.buckets {
                        print("QUOTA \(g.name) | \(b.id) | \(b.remainingPercent)% | reset=\(VistaFormat.countdown(until: b.resetTime))")
                    }
                }
            } catch {
                print("QUOTA_ERROR=\(error.localizedDescription)")
            }
            sem.signal()
        }
        sem.wait()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private let store = VistaStore()
    private let prefs = VistaPreferences()
    private var refreshTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item

        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            updateStatusButton()
        }

        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentViewController = NSHostingController(rootView: PopoverView(store: store, prefs: prefs))
        popover = pop

        store.onUpdate = { [weak self] in
            self?.updateStatusButton()
        }

        prefs.$refreshInterval
            .dropFirst()
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.rescheduleTimer()
            }
            .store(in: &cancellables)

        prefs.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.updateStatusButton()
                }
            }
            .store(in: &cancellables)

        store.refreshAll()
        rescheduleTimer()
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            let now = Date()
            let sameDay = Calendar.current.isDate(store.tokens.scannedAt, inSameDayAs: now)
            if !sameDay || now.timeIntervalSince(store.tokens.scannedAt) > 30 {
                store.refreshTokensOnly()
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func rescheduleTimer() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        let seconds = prefs.refreshInterval.rawValue
        guard seconds > 0 else { return }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.store.refreshAll()
            }
        }
    }

    private func updateStatusButton() {
        guard let button = statusItem?.button else { return }
        let bucket = StatusBarFormatter.selectPrimaryBucket(from: store.quota, target: prefs.quotaTarget)
        let todayCount = prefs.showCacheSeparately ? store.tokens.today.total : store.tokens.today.nonCachedTotal
        button.title = StatusBarFormatter.statusTitle(
            mode: prefs.displayMode,
            bucket: bucket,
            todayTokens: todayCount
        )
        let showBadge = LowQuotaBadge.shouldShowWarning(snapshot: store.quota, enabled: prefs.showLowQuotaBadge)
        button.image = LowQuotaBadge.renderStatusIcon(
            fraction: bucket?.clampedFraction ?? 0.0,
            showWarningDot: showBadge
        )
        button.imagePosition = prefs.displayMode == .iconOnly ? .imageOnly : .imageLeading
        let sevenDayCount = prefs.showCacheSeparately ? store.tokens.last7Days.total : store.tokens.last7Days.nonCachedTotal
        let allTimeCount = prefs.showCacheSeparately ? store.tokens.allTime.total : store.tokens.allTime.nonCachedTotal
        let quotaTip = bucket.map { "\($0.name): \($0.remainingPercent)%" } ?? "Quota unavailable"
        button.toolTip = "\(quotaTip)\nToday: \(VistaFormat.exactTokens(todayCount)) tokens\n7 Days: \(VistaFormat.exactTokens(sevenDayCount)) tokens\nAll Time: \(VistaFormat.exactTokens(allTimeCount)) tokens"
    }
}

@MainActor
final class VistaStore: ObservableObject {
    @Published var quota: QuotaSnapshot?
    @Published var tokens: TokenSummary = .empty
    @Published var quotaError: String?
    @Published var isRefreshing = false

    private let quotaService = QuotaService()
    private let scanner = TranscriptScanner()
    var onUpdate: (() -> Void)?

    func refreshTokensOnly() {
        Task.detached(priority: .userInitiated) { [scanner] in
            let scanned = scanner.scan()
            await MainActor.run {
                self.tokens = scanned
                self.onUpdate?()
            }
        }
    }

    func refreshAll() {
        guard !isRefreshing else { return }
        isRefreshing = true

        Task.detached(priority: .userInitiated) { [scanner, quotaService] in
            let scanned = scanner.scan()
            await MainActor.run {
                self.tokens = scanned
                self.onUpdate?()
            }

            do {
                let snap = try await quotaService.fetchUsage()
                await MainActor.run {
                    self.quota = snap
                    self.quotaError = nil
                    self.isRefreshing = false
                    self.onUpdate?()
                }
            } catch {
                await MainActor.run {
                    self.quotaError = error.localizedDescription
                    self.isRefreshing = false
                    self.onUpdate?()
                }
            }
        }
    }
}
