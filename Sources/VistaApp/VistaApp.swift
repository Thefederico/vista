import AppKit
import Combine
import SwiftUI
import VistaCore
import VistaUpdater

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
        let isOpenCode = variant == "opencode"
        let isClaudeAlpha = variant == "claude-alpha"
        let isAll = variant == "all" || variant == "multi-mac"
        let isSyncSettings = variant == "sync-settings"

        if variant == "menubar" {
            renderMenuBarStrip(to: path)
            return
        }

        prefs.theme = isGlass ? .glass : .instrument
        prefs.showDailyChart = !isNoExtras
        prefs.showRecentSessions = !isNoExtras
        if isOpenCode {
            prefs.selectedProvider = .opencode
        } else if isClaudeAlpha {
            prefs.selectedProvider = .claudeCode
        } else if isAll {
            prefs.selectedProvider = .all
        } else {
            prefs.selectedProvider = .antigravity
        }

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

            store.quotaHistory = (0..<10).map { i in
                QuotaHistoryPoint(
                    providerId: ProviderID.antigravity.rawValue,
                    fetchedAt: now.addingTimeInterval(TimeInterval(-3600 * (10 - i))),
                    groupName: "Gemini Models",
                    bucketId: "gemini-5h",
                    bucketName: "Five Hour Limit",
                    window: "5h",
                    remainingFraction: max(0.14, 0.96 - Double(i) * 0.06),
                    resetTime: nil
                )
            }

            let ocDaily: [DailyTokenPoint] = (0..<7).reversed().map { offset in
                let day = cal.date(byAdding: .day, value: -offset, to: startToday) ?? startToday
                let totals: [Int64] = [900_000, 1_400_000, 620_000, 1_900_000, 1_100_000, 661_000, 1_839_000]
                let idx = 6 - offset
                return DailyTokenPoint(
                    dayStart: day,
                    label: dayFmt.string(from: day),
                    counts: TokenCounts(input: totals[idx] * 7 / 10, cacheRead: totals[idx] * 2 / 10, output: totals[idx] / 10, turns: 12)
                )
            }
            let ccDaily: [DailyTokenPoint] = (0..<7).reversed().map { offset in
                let day = cal.date(byAdding: .day, value: -offset, to: startToday) ?? startToday
                let totals: [Int64] = [310_000, 640_000, 420_000, 810_000, 520_000, 640_000, 570_000]
                let idx = 6 - offset
                return DailyTokenPoint(
                    dayStart: day,
                    label: dayFmt.string(from: day),
                    counts: TokenCounts(input: totals[idx] * 7 / 10, cacheRead: totals[idx] * 2 / 10, output: totals[idx] / 10, turns: 6)
                )
            }

            let ocTokens = TokenSummary(
                today: TokenCounts(input: 1_240_000, cacheRead: 320_000, output: 195_000, thinking: 84_000, turns: 18),
                last7Days: TokenCounts(input: 8_420_000, cacheRead: 2_100_000, output: 1_120_000, thinking: 420_000, turns: 112),
                allTime: TokenCounts(input: 24_100_000, cacheRead: 6_300_000, output: 3_400_000, thinking: 1_150_000, turns: 340),
                byModelToday: [ModelTokenUsage(model: "qwen3.5_9b", counts: TokenCounts(input: 1_240_000, cacheRead: 320_000, output: 195_000, thinking: 84_000, turns: 18))],
                byModel7Days: [],
                byModelAllTime: [],
                daily7Days: ocDaily,
                recentSessions: [
                    SessionTokenUsage(conversationId: "oc-1", title: "Provider registry refactor", lastModified: now.addingTimeInterval(-600), counts: TokenCounts(input: 820_000, output: 110_000, turns: 11), primaryModel: "qwen3.5_9b")
                ],
                scannedFiles: 4,
                skippedMalformedLines: 0,
                scanDurationMs: 14.3,
                scannedAt: now
            )
            let ccTokens = TokenSummary(
                today: TokenCounts(input: 410_000, cacheRead: 92_000, output: 68_000, turns: 7),
                last7Days: TokenCounts(input: 2_890_000, cacheRead: 610_000, output: 410_000, turns: 41),
                allTime: TokenCounts(input: 6_120_000, cacheRead: 1_200_000, output: 910_000, turns: 92),
                byModelToday: [ModelTokenUsage(model: "claude-sonnet-4", counts: TokenCounts(input: 410_000, cacheRead: 92_000, output: 68_000, turns: 7))],
                byModel7Days: [],
                byModelAllTime: [],
                daily7Days: ccDaily,
                recentSessions: [
                    SessionTokenUsage(conversationId: "cc-1", title: "Store metadata refactor", lastModified: now.addingTimeInterval(-1800), counts: TokenCounts(input: 410_000, output: 68_000, turns: 7), primaryModel: "claude-sonnet-4")
                ],
                scannedFiles: 4,
                skippedMalformedLines: 0,
                scanDurationMs: 8.1,
                scannedAt: now
            )
            store.snapshotsByProvider = [
                .antigravity: ProviderSnapshot(providerId: .antigravity, capabilities: AntigravityProvider().capabilities, quota: store.quota, quotaError: nil, tokens: store.tokens, scanError: nil),
                .opencode: ProviderSnapshot(providerId: .opencode, capabilities: OpenCodeProvider().capabilities, quota: nil, quotaError: nil, tokens: ocTokens, scanError: nil),
                .claudeCode: ProviderSnapshot(providerId: .claudeCode, capabilities: ClaudeCodeProvider().capabilities, quota: nil, quotaError: nil, tokens: ccTokens, scanError: nil)
            ]

            var sumToday = store.tokens.today
            sumToday.add(ocTokens.today)
            sumToday.add(ccTokens.today)
            var sum7d = store.tokens.last7Days
            sum7d.add(ocTokens.last7Days)
            sum7d.add(ccTokens.last7Days)
            var sumAll = store.tokens.allTime
            sumAll.add(ocTokens.allTime)
            sumAll.add(ccTokens.allTime)
            let combinedDaily: [DailyTokenPoint] = (0..<7).map { i in
                var c = sampleDaily[i].counts
                c.add(ocDaily[i].counts)
                c.add(ccDaily[i].counts)
                return DailyTokenPoint(dayStart: sampleDaily[i].dayStart, label: sampleDaily[i].label, counts: c)
            }
            store.combinedTokens = TokenSummary(
                today: sumToday,
                last7Days: sum7d,
                allTime: sumAll,
                byModelToday: store.tokens.byModelToday + ocTokens.byModelToday + ccTokens.byModelToday,
                byModel7Days: [],
                byModelAllTime: [],
                daily7Days: combinedDaily,
                recentSessions: store.tokens.recentSessions + ocTokens.recentSessions + ccTokens.recentSessions,
                scannedFiles: store.tokens.scannedFiles + ocTokens.scannedFiles + ccTokens.scannedFiles,
                skippedMalformedLines: 0,
                scanDurationMs: store.tokens.scanDurationMs + ocTokens.scanDurationMs + ccTokens.scanDurationMs,
                scannedAt: now
            )
            if variant == "multi-mac" || isSyncSettings {
                let peer = SyncPeerConfig(name: "Mac mini", host: "100.64.0.10", port: 48215)
                prefs.syncPeers = [peer]
                prefs.syncSharingEnabled = isSyncSettings
                prefs.deviceScope = .allMacs
                store.syncServerPort = isSyncSettings ? 48215 : nil
                store.syncedPeers = [
                    SyncedPeerStatus(
                        deviceId: "mac-mini-1",
                        deviceName: "Mac mini",
                        endpoint: "100.64.0.10:48215",
                        lastSyncAt: now.addingTimeInterval(-45),
                        lastError: nil
                    )
                ]
                store.tailscaleStatus = TailscaleStatusResult(
                    isAvailable: true,
                    selfIPv4: "100.64.0.2",
                    selfHostName: "macbook-air",
                    peers: [
                        TailscalePeerInfo(hostName: "mac-mini", dnsName: "mac-mini.tailnet.ts.net", ipv4: "100.64.0.10", os: "macOS", online: true)
                    ]
                )
            }
        }

        let view = PopoverView(store: store, prefs: prefs, initialSettingsOpen: isSettings || isSyncSettings, enableScroll: false)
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
        let palette = VistaPalette.forTheme(.instrument)
        let rows: [(label: String, text: String, state: MenuBarIconState, isTemplate: Bool)] = [
            ("Normal (≥45%)", "85% · 10.9M", .quota(fraction: 0.85, showWarningDot: false), true),
            ("Medium (<45%)", "42% · 10.9M", .quota(fraction: 0.42, showWarningDot: false), true),
            ("Low-Quota Alert (<20%)", "14% · 10.9M", .quota(fraction: 0.14, showWarningDot: true), false),
            ("Error / Offline", "--", .offline, true),
            ("Syncing", "1.4M", .syncing, true)
        ]

        let strip = VStack(alignment: .leading, spacing: 10) {
            Text("MACOS MENU BAR STATES")
                .font(VistaTypography.sectionHeader)
                .tracking(0.6)
                .foregroundStyle(palette.mute)

            ForEach(rows, id: \.label) { row in
                HStack {
                    Text(row.label)
                        .font(VistaTypography.bodyCompact)
                        .foregroundStyle(palette.mute)
                    Spacer()
                    HStack(spacing: 5) {
                        Image(nsImage: LowQuotaBadge.renderStatusIcon(state: row.state))
                            .renderingMode(row.isTemplate ? .template : .original)
                            .foregroundStyle(palette.ink)
                        Text(row.text)
                            .font(VistaTypography.monoMetric)
                            .monospacedDigit()
                            .foregroundStyle(palette.ink)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.panel, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                    .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
                }
            }
        }
        .padding(14)
        .frame(width: VistaSpacing.popoverWidth)
        .background(palette.bg)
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
        let historyURL = HistoryStore.defaultDatabaseURL
        print("HISTORY_DB=\(historyURL.path)")

        let sem = DispatchSemaphore(value: 0)
        Task {
            let registry = ProviderRegistry.makeDefault()
            let snapshots = await registry.refreshAll()
            for snap in snapshots {
                let alphaTag = snap.capabilities.isAlpha ? " [ALPHA]" : ""
                print("PROVIDER=\(snap.providerId.rawValue)\(alphaTag) FILES=\(snap.tokens.scannedFiles) TODAY=\(snap.tokens.today.total) 7D=\(snap.tokens.last7Days.total) ALL=\(snap.tokens.allTime.total)")
                if let q = snap.quota {
                    for g in q.groups {
                        for b in g.buckets {
                            print("QUOTA \(g.name) | \(b.id) | \(b.remainingPercent)% | reset=\(VistaFormat.countdown(until: b.resetTime))")
                        }
                    }
                } else if let qErr = snap.quotaError {
                    print("QUOTA_ERROR[\(snap.providerId.rawValue)]=\(qErr)")
                } else if let note = snap.capabilities.statusNote {
                    print("QUOTA_NOTE[\(snap.providerId.rawValue)]=\(note)")
                }
            }
            let combined = await registry.loadCombinedTokens()
            print("COMBINED TODAY=\(combined.today.total) 7D=\(combined.last7Days.total) ALL=\(combined.allTime.total)")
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
    private let updater = UpdateManager()
    private let layoutState = PopoverLayoutState()
    private var refreshTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []
    private var pendingNotchRecheck = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item

        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            updateStatusButton()
        }

        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentViewController = NSHostingController(
            rootView: PopoverView(store: store, prefs: prefs, updater: updater, layoutState: layoutState)
        )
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

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusButton()
            }
            .store(in: &cancellables)

        store.refreshAll(includeRemote: prefs.deviceScope == .allMacs, peers: prefs.syncPeers)
        store.applySyncServerSettings(prefs: prefs)
        rescheduleTimer()
        updater.checkInBackgroundIfNeeded(autoCheckEnabled: prefs.autoCheckUpdates)

        DispatchQueue.main.async { [weak self] in
            self?.updateStatusButton()
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            if prefs.refreshInterval != .manual {
                let now = Date()
                let sameDay = Calendar.current.isDate(store.tokens.scannedAt, inSameDayAs: now)
                if !sameDay || now.timeIntervalSince(store.tokens.scannedAt) > 30 {
                    store.refreshTokensOnly(includeRemote: prefs.deviceScope == .allMacs, peers: prefs.syncPeers)
                }
            }
            let targetScreen = button.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
            let visibleHeight = targetScreen?.visibleFrame.height ?? 860
            layoutState.screenVisibleHeight = visibleHeight
            if let contentView = popover.contentViewController?.view {
                contentView.layoutSubtreeIfNeeded()
                let fittingHeight = contentView.fittingSize.height
                if fittingHeight > 0 {
                    let clampedHeight = min(visibleHeight - 16, max(360, fittingHeight))
                    popover.contentSize = NSSize(width: VistaSpacing.popoverWidth, height: clampedHeight)
                }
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
                guard let self else { return }
                self.store.refreshAll(includeRemote: self.prefs.deviceScope == .allMacs, peers: self.prefs.syncPeers)
            }
        }
    }

    private func updateStatusButton() {
        guard let button = statusItem?.button else { return }
        let scope = prefs.selectedProvider
        let activeSnapshot = store.snapshot(for: scope)
        let supportsQuota = activeSnapshot?.capabilities.supportsQuota ?? (scope == .all || scope == .antigravity)
        let quotaForBar = supportsQuota ? (activeSnapshot?.quota ?? store.quota) : nil
        let bucket = StatusBarFormatter.selectPrimaryBucket(from: quotaForBar, target: prefs.quotaTarget)

        let activeSummary = store.tokens(for: scope)
        let summaryForBar = activeSummary.allTime.total > 0 ? activeSummary : store.tokens
        let todayCount = prefs.showCacheSeparately ? summaryForBar.today.total : summaryForBar.today.nonCachedTotal

        let showBadge = supportsQuota && LowQuotaBadge.shouldShowWarning(snapshot: quotaForBar, enabled: prefs.showLowQuotaBadge)
        let iconState: MenuBarIconState
        if store.isRefreshing && quotaForBar == nil && todayCount == 0 {
            iconState = .syncing
        } else if supportsQuota && quotaForBar == nil && (activeSnapshot?.quotaError ?? store.quotaError) != nil {
            iconState = .offline
        } else {
            iconState = .quota(fraction: bucket?.clampedFraction ?? 0.0, showWarningDot: showBadge)
        }
        let icon = LowQuotaBadge.renderStatusIcon(state: iconState)
        let font = button.font ?? NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

        let availableWidth = availableWidthForStatusItem(button: button)
        let effectiveMode = StatusBarFormatter.effectiveDisplayMode(
            requested: prefs.displayMode,
            supportsQuota: supportsQuota,
            availableWidth: availableWidth
        ) { candidateMode in
            let candidateTitle = renderedStatusTitle(mode: candidateMode, bucket: bucket, todayTokens: todayCount)
            return stableStatusItemLength(mode: candidateMode, title: candidateTitle, font: font, iconWidth: icon.size.width)
        }

        let renderedTitle = renderedStatusTitle(mode: effectiveMode, bucket: bucket, todayTokens: todayCount)
        button.title = renderedTitle
        button.image = icon
        button.imagePosition = effectiveMode == .iconOnly ? .imageOnly : .imageLeading
        let targetLength = stableStatusItemLength(
            mode: effectiveMode,
            title: renderedTitle,
            font: font,
            iconWidth: icon.size.width
        )
        statusItem?.length = targetLength

        if !pendingNotchRecheck,
           let screen = button.window?.screen ?? NSScreen.main,
           screen.safeAreaInsets.top > 0,
           let auxRight = screen.auxiliaryTopRightArea,
           auxRight.width > 0,
           let winFrame = button.window?.frame,
           winFrame.minX < auxRight.minX,
           effectiveMode != .iconOnly {
            pendingNotchRecheck = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pendingNotchRecheck = false
                self.updateStatusButton()
            }
        }

        let sevenDayCount = prefs.showCacheSeparately ? summaryForBar.last7Days.total : summaryForBar.last7Days.nonCachedTotal
        let allTimeCount = prefs.showCacheSeparately ? summaryForBar.allTime.total : summaryForBar.allTime.nonCachedTotal
        let quotaTip = bucket.map { "\($0.name): \($0.remainingPercent)%" } ?? "\(scope.fullName) · No quota plan"
        button.toolTip = "\(quotaTip)\nToday: \(VistaFormat.exactTokens(todayCount)) tokens\n7 Days: \(VistaFormat.exactTokens(sevenDayCount)) tokens\nAll Time: \(VistaFormat.exactTokens(allTimeCount)) tokens"
    }

    private func renderedStatusTitle(
        mode: MenuBarDisplayMode,
        bucket: QuotaBucket?,
        todayTokens: Int64
    ) -> String {
        let raw = StatusBarFormatter.statusTitle(mode: mode, bucket: bucket, todayTokens: todayTokens)
        return raw.trimmingCharacters(in: .whitespaces)
    }

    private func availableWidthForStatusItem(button: NSStatusBarButton) -> CGFloat? {
        guard let screen = button.window?.screen ?? NSScreen.main,
              screen.safeAreaInsets.top > 0,
              let auxRight = screen.auxiliaryTopRightArea,
              auxRight.width > 0 else {
            return nil
        }
        guard let winFrame = button.window?.frame, winFrame.width > 0 else {
            return auxRight.width
        }
        if winFrame.maxX <= auxRight.minX {
            return 0
        }
        return max(0, winFrame.maxX - auxRight.minX - 4)
    }

    private func stableStatusItemLength(
        mode: MenuBarDisplayMode,
        title: String,
        font: NSFont,
        iconWidth: CGFloat
    ) -> CGFloat {
        if mode == .iconOnly || title.isEmpty {
            return ceil(iconWidth + 8)
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let actualWidth = (title as NSString).size(withAttributes: attrs).width
        return ceil(iconWidth + actualWidth + 10)
    }
}

@MainActor
final class VistaStore: ObservableObject {
    @Published var quota: QuotaSnapshot?
    @Published var tokens: TokenSummary = .empty
    @Published var combinedTokens: TokenSummary = .empty
    @Published var snapshotsByProvider: [ProviderID: ProviderSnapshot] = [:]
    @Published var quotaHistory: [QuotaHistoryPoint] = []
    @Published var quotaHistoryByProvider: [ProviderID: [QuotaHistoryPoint]] = [:]
    @Published var quotaError: String?
    @Published var historyError: String?
    @Published var isRefreshing = false
    @Published var syncedPeers: [SyncedPeerStatus] = []
    @Published var syncServerPort: UInt16? = nil
    @Published var syncServerError: String? = nil
    @Published var isSyncingPeers = false
    @Published var tailscaleStatus: TailscaleStatusResult? = nil

    private let registry = ProviderRegistry.makeDefault()
    var onUpdate: (() -> Void)?

    func snapshot(for scope: ProviderScope) -> ProviderSnapshot? {
        guard let pid = scope.providerId else {
            return snapshotsByProvider[.antigravity]
        }
        return snapshotsByProvider[pid]
    }

    func quotaHistory(for scope: ProviderScope) -> [QuotaHistoryPoint] {
        let pid = scope.providerId ?? .antigravity
        return quotaHistoryByProvider[pid] ?? (pid == .antigravity ? quotaHistory : [])
    }

    func tokens(for scope: ProviderScope) -> TokenSummary {
        guard let pid = scope.providerId else {
            if combinedTokens.allTime.total > 0 {
                return combinedTokens
            }
            return ProviderRegistry.combineInMemory(Array(snapshotsByProvider.values.map(\.tokens)))
        }
        return snapshotsByProvider[pid]?.tokens ?? .empty
    }

    func exportHistoryJSON() async throws -> Data {
        try await registry.exportHistoryJSON()
    }

    func refreshTokensOnly(includeRemote: Bool = true, peers: [SyncPeerConfig] = []) {
        refreshAll(includeRemote: includeRemote, peers: peers)
    }

    func applySyncServerSettings(prefs: VistaPreferences) {
        let enabled = prefs.syncSharingEnabled
        let port = prefs.syncPort
        let token = prefs.syncAuthToken
        let deviceId = prefs.deviceId
        let deviceName = prefs.deviceName
        Task.detached(priority: .utility) { [registry] in
            do {
                let bound = try await registry.configureSyncServer(
                    enabled: enabled,
                    port: port,
                    authToken: token,
                    deviceId: deviceId,
                    deviceName: deviceName
                )
                await MainActor.run {
                    self.syncServerPort = bound
                    self.syncServerError = nil
                }
            } catch {
                await MainActor.run {
                    self.syncServerPort = nil
                    self.syncServerError = error.localizedDescription
                }
            }
        }
    }

    func discoverTailscalePeers() {
        Task.detached(priority: .utility) {
            let result = TailscaleDiscovery.discover()
            await MainActor.run {
                self.tailscaleStatus = result
            }
        }
    }

    func syncNow(peers: [SyncPeerConfig], includeRemote: Bool) {
        guard !isSyncingPeers else { return }
        isSyncingPeers = true
        Task.detached(priority: .userInitiated) { [registry] in
            _ = await registry.syncPeers(peers)
            let updatedPeers = await registry.loadSyncedPeers()
            await MainActor.run {
                self.syncedPeers = updatedPeers
                self.isSyncingPeers = false
            }
            await MainActor.run {
                self.refreshAll(includeRemote: includeRemote, peers: [])
            }
        }
    }

    func removePeer(_ peer: SyncPeerConfig, prefs: VistaPreferences) {
        prefs.syncPeers.removeAll { $0.id == peer.id }
        let matchingStatus = syncedPeers.first { $0.endpoint == peer.endpoint }
        Task.detached(priority: .userInitiated) { [registry] in
            if let deviceId = matchingStatus?.deviceId {
                await registry.removeSyncedPeer(deviceId: deviceId)
            }
            let updatedPeers = await registry.loadSyncedPeers()
            await MainActor.run {
                self.syncedPeers = updatedPeers
                self.refreshAll(includeRemote: prefs.deviceScope == .allMacs, peers: [])
            }
        }
    }

    func refreshAll(includeRemote: Bool = true, peers: [SyncPeerConfig] = []) {
        guard !isRefreshing else { return }
        isRefreshing = true

        Task.detached(priority: .userInitiated) { [registry] in
            if !peers.isEmpty {
                _ = await registry.syncPeers(peers)
            }
            let snapshots = await registry.refreshAll(includeRemote: includeRemote)
            let combinedRaw = await registry.loadCombinedTokens(includeRemote: includeRemote)
            let updatedPeers = await registry.loadSyncedPeers()
            let history = await registry.loadQuotaHistory(providerId: .antigravity, bucketId: nil, limit: 80)
            let ocHistory = await registry.loadQuotaHistory(providerId: .opencode, bucketId: nil, limit: 80)
            let dbErr = await registry.historyError
            var byProvider: [ProviderID: ProviderSnapshot] = [:]
            var totalSessions = 0
            var totalMs = 0.0
            for snap in snapshots {
                byProvider[snap.providerId] = snap
                totalSessions += snap.tokens.scannedFiles
                totalMs += snap.tokens.scanDurationMs
            }
            let effectiveCombined = combinedRaw.allTime.total > 0
                ? combinedRaw
                : ProviderRegistry.combineInMemory(snapshots.map(\.tokens))
            let combined = TokenSummary(
                today: effectiveCombined.today,
                last7Days: effectiveCombined.last7Days,
                allTime: effectiveCombined.allTime,
                byModelToday: effectiveCombined.byModelToday,
                byModel7Days: effectiveCombined.byModel7Days,
                byModelAllTime: effectiveCombined.byModelAllTime,
                daily7Days: effectiveCombined.daily7Days,
                recentSessions: effectiveCombined.recentSessions,
                scannedFiles: max(effectiveCombined.scannedFiles, totalSessions),
                skippedMalformedLines: effectiveCombined.skippedMalformedLines,
                scanDurationMs: totalMs,
                scannedAt: effectiveCombined.scannedAt
            )
            let agy = byProvider[.antigravity]

            await MainActor.run {
                self.snapshotsByProvider = byProvider
                self.combinedTokens = combined
                self.syncedPeers = updatedPeers
                self.quotaHistory = history
                self.quotaHistoryByProvider = [
                    .antigravity: history,
                    .opencode: ocHistory
                ]
                self.quota = agy?.quota
                self.quotaError = agy?.quotaError
                self.historyError = dbErr
                self.tokens = agy?.tokens ?? combined
                self.isRefreshing = false
                self.onUpdate?()
            }
        }
    }
}
