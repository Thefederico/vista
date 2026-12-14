import AppKit
import SwiftUI
import VistaCore
import VistaUpdater

@MainActor
final class PopoverLayoutState: ObservableObject {
    @Published var screenVisibleHeight: CGFloat

    init(screenVisibleHeight: CGFloat = NSScreen.main?.visibleFrame.height ?? 860) {
        self.screenVisibleHeight = screenVisibleHeight
    }
}

@MainActor
final class PopoverUIState: ObservableObject {
    @Published var showingSettings: Bool
    @Published var copiedSummary = false
    @Published var copiedHistory = false
    @Published var exportError: String? = nil
    @Published var gaugeSweepProgress: Double = 1.0
    @Published var opencodeTokenDraft: String = ""
    @Published var showOpenCodeToken: Bool = false
    @Published var copiedOpenCodeCmd: Bool = false
    @Published var opencodeAuthFeedback: String? = nil

    init(initialSettingsOpen: Bool = false) {
        self.showingSettings = initialSettingsOpen
    }
}

struct PopoverView: View {
    @ObservedObject var store: VistaStore
    @ObservedObject var prefs: VistaPreferences
    @ObservedObject var updater: UpdateManager
    @ObservedObject var layoutState: PopoverLayoutState
    @StateObject private var uiState: PopoverUIState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let enableScroll: Bool

    private var palette: VistaPalette {
        VistaPalette.forTheme(prefs.theme)
    }

    var body: some View {
        ZStack {
            if palette.isGlass {
                Rectangle().fill(.ultraThinMaterial)
                palette.bg
            } else {
                palette.bg
            }

            VStack(alignment: .leading, spacing: VistaSpacing.sectionGap) {
                headerBar

                if !uiState.showingSettings {
                    providerSwitcherBar
                }

                if uiState.showingSettings {
                    if enableScroll {
                        ScrollView(.vertical, showsIndicators: true) {
                            settingsView
                        }
                        .frame(height: scrollHeight)
                    } else {
                        settingsView
                    }
                } else if enableScroll {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: VistaSpacing.sectionGap) {
                                Color.clear
                                    .frame(height: 0)
                                    .id("dashboardTop")
                                UpdateBannerView(updater: updater, palette: palette)
                                dashboardView
                            }
                        }
                        .frame(height: scrollHeight)
                        .onChange(of: prefs.selectedProvider) { _, _ in
                            proxy.scrollTo("dashboardTop", anchor: .top)
                        }
                    }
                } else {
                    UpdateBannerView(updater: updater, palette: palette)
                    dashboardView
                }

                footerBar
            }
            .padding(VistaSpacing.popoverGutter)
        }
        .frame(width: VistaSpacing.popoverWidth)
        .onAppear {
            if reduceMotion {
                uiState.gaugeSweepProgress = 1.0
            } else {
                uiState.gaugeSweepProgress = 0.0
                withAnimation(VistaMotion.progressFill(reduceMotion: reduceMotion)) {
                    uiState.gaugeSweepProgress = 1.0
                }
            }
        }
    }

    private var scrollHeight: CGFloat {
        StatusBarFormatter.popoverScrollHeight(forScreenVisibleHeight: layoutState.screenVisibleHeight)
    }

    @MainActor
    init(
        store: VistaStore,
        prefs: VistaPreferences,
        updater: UpdateManager = UpdateManager(),
        layoutState: PopoverLayoutState = PopoverLayoutState(),
        initialSettingsOpen: Bool = false,
        enableScroll: Bool = true
    ) {
        self.store = store
        self.prefs = prefs
        self.updater = updater
        self.layoutState = layoutState
        self.enableScroll = enableScroll
        _uiState = StateObject(wrappedValue: PopoverUIState(initialSettingsOpen: initialSettingsOpen))
    }

    private var headerBar: some View {
        HStack(spacing: VistaSpacing.itemGap) {
            ZStack(alignment: .topTrailing) {
                VistaMarkView(
                    strokeColor: palette.accent,
                    barColor: palette.primaryContainer,
                    size: 16
                )
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 6, height: 6)
                    .overlay(Circle().stroke(palette.bg, lineWidth: 1))
                    .offset(x: 2, y: -2)
            }
            Text(uiState.showingSettings ? "Vista · Settings" : "Vista · \(prefs.selectedProvider.fullName)")
                .font(VistaTypography.titleScope)
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            let headerAlpha = activeSnapshot?.capabilities.isAlpha ?? prefs.selectedProvider.isAlpha
            if !uiState.showingSettings && headerAlpha {
                Text("ALPHA")
                    .font(VistaTypography.labelMicro)
                    .tracking(0.4)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(palette.alphaSurface, in: Capsule())
                    .foregroundStyle(palette.alpha)
            }

            if !uiState.showingSettings && activeSupportsQuota && LowQuotaBadge.shouldShowWarning(snapshot: activeQuota, enabled: prefs.showLowQuotaBadge) {
                HStack(spacing: 3) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9, weight: .semibold))
                    Text("LOW QUOTA")
                        .font(VistaTypography.labelMicro)
                        .tracking(0.4)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(palette.dangerSurface, in: Capsule())
                .foregroundStyle(palette.danger)
            }

            Spacer()

            if !uiState.showingSettings {
                VistaIconButton(
                    palette: palette,
                    tint: uiState.copiedSummary ? palette.signal : palette.mute,
                    action: copySummaryToClipboard
                ) {
                    Image(systemName: uiState.copiedSummary ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .medium))
                }
                .help("Copy quota & token summary")

                VistaIconButton(
                    palette: palette,
                    tint: palette.accent,
                    action: { store.refreshAll(includeRemote: prefs.deviceScope == .allMacs, peers: prefs.syncPeers) }
                ) {
                    TimelineView(.animation(paused: !store.isRefreshing)) { context in
                        let angle = store.isRefreshing
                            ? (context.date.timeIntervalSinceReferenceDate / 0.9)
                                .truncatingRemainder(dividingBy: 1.0) * 360
                            : 0
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                            .rotationEffect(.degrees(angle))
                    }
                }
                .help("Refresh quota & local transcripts")
            }

            VistaIconButton(
                palette: palette,
                isActive: uiState.showingSettings,
                action: {
                    withAnimation(VistaMotion.stateChange(reduceMotion: reduceMotion)) {
                        uiState.showingSettings.toggle()
                    }
                }
            ) {
                Image(systemName: uiState.showingSettings ? "xmark" : "slider.horizontal.3")
                    .font(.system(size: 12, weight: .medium))
            }
            .help(uiState.showingSettings ? "Back to dashboard" : "Preferences")
        }
        .frame(height: VistaSpacing.headerHeight)
    }

    private var activeSnapshot: ProviderSnapshot? {
        store.snapshot(for: prefs.selectedProvider)
    }

    private var activeSupportsQuota: Bool {
        activeSnapshot?.capabilities.supportsQuota ?? (prefs.selectedProvider == .all || prefs.selectedProvider == .antigravity)
    }

    private var activeQuota: QuotaSnapshot? {
        activeSupportsQuota ? (activeSnapshot?.quota ?? store.quota) : nil
    }

    private var activeQuotaError: String? {
        activeSupportsQuota ? (activeSnapshot?.quotaError ?? store.quotaError) : nil
    }

    private var activeScanError: String? {
        activeSnapshot?.scanError
    }

    private var statusDotColor: Color {
        if activeQuotaError != nil || activeScanError != nil { return palette.danger }
        if activeSupportsQuota && LowQuotaBadge.shouldShowWarning(snapshot: activeQuota, enabled: prefs.showLowQuotaBadge) {
            return palette.danger
        }
        if store.isRefreshing { return palette.accent }
        return palette.signal
    }

    private var activeSummary: TokenSummary {
        store.tokens(for: prefs.selectedProvider)
    }

    private var providerSwitcherBar: some View {
        HStack(spacing: 2) {
            ForEach(ProviderScope.allCases) { scope in
                let isSelected = prefs.selectedProvider == scope
                let isAlpha = scope.providerId.flatMap { store.snapshotsByProvider[$0]?.capabilities.isAlpha } ?? scope.isAlpha
                Button(action: {
                    prefs.selectedProvider = scope
                }) {
                    HStack(spacing: 3) {
                        Text(scope.label)
                            .font(VistaTypography.labelSm)
                            .fontWeight(isSelected ? .semibold : .medium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.9)
                        if isAlpha {
                            Text("α")
                                .font(VistaTypography.labelMicro)
                                .foregroundStyle(isSelected ? palette.accent : palette.alpha)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 22)
                    .contentShape(Rectangle())
                    .vistaSegmentedPill(isSelected: isSelected, palette: palette)
                    .foregroundStyle(isSelected ? palette.ink : palette.mute)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(height: VistaSpacing.segmentedHeight)
        .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.regular))
        .overlay(RoundedRectangle(cornerRadius: VistaRadius.regular).stroke(palette.border, lineWidth: 1))
        .animation(VistaMotion.stateChange(reduceMotion: reduceMotion), value: prefs.selectedProvider)
    }

    private var activeHistoryBucketId: String {
        if prefs.selectedProvider == .opencode {
            return activeQuota?.primaryBucket?.id ?? "opencode-5h"
        }
        switch prefs.quotaTarget {
        case .gemini5h:
            return "gemini-5h"
        case .claude5h:
            return "3p-5h"
        case .lowest:
            return StatusBarFormatter.selectPrimaryBucket(from: activeQuota, target: .lowest)?.id ?? "gemini-5h"
        }
    }

    @ViewBuilder
    private var dashboardView: some View {
        if !store.syncedPeers.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "network")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.signal)
                Text(prefs.deviceScope == .allMacs
                     ? "All Macs · \(store.syncedPeers.count + 1) devices"
                     : "This Mac only")
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.mute)
                Spacer()
                HStack(spacing: 2) {
                    ForEach(DeviceScope.allCases) { scope in
                        let isSelected = prefs.deviceScope == scope
                        Button(scope.label) {
                            prefs.deviceScope = scope
                            store.refreshAll(includeRemote: scope == .allMacs, peers: prefs.syncPeers)
                        }
                        .font(VistaTypography.labelMicro)
                        .foregroundStyle(isSelected ? palette.ink : palette.mute)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .vistaSegmentedPill(isSelected: isSelected, palette: palette)
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(palette.panel, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
            .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
        }

        if let dbErr = store.historyError {
            HStack(spacing: VistaSpacing.itemGap) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.danger)
                Text("SQLite history unavailable: \(dbErr)")
                    .font(VistaTypography.labelSm)
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.dangerSurface, in: RoundedRectangle(cornerRadius: VistaRadius.regular))
            .overlay(RoundedRectangle(cornerRadius: VistaRadius.regular).stroke(palette.danger.opacity(0.35), lineWidth: 1))
        }

        if let scanErr = activeScanError {
            HStack(spacing: VistaSpacing.itemGap) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.danger)
                Text("Scan error: \(scanErr)")
                    .font(VistaTypography.labelSm)
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.dangerSurface, in: RoundedRectangle(cornerRadius: VistaRadius.regular))
            .overlay(RoundedRectangle(cornerRadius: VistaRadius.regular).stroke(palette.danger.opacity(0.35), lineWidth: 1))
        }

        if activeSupportsQuota {
            if let err = activeQuotaError {
                let bannerTitle = activeQuota == nil
                    ? "Quota unavailable"
                    : "Quota refresh failed · cached \(formattedTime(activeQuota?.fetchedAt))"
                HStack(alignment: .top, spacing: VistaSpacing.itemGap) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.danger)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bannerTitle)
                            .font(VistaTypography.labelLg)
                            .foregroundStyle(palette.ink)
                        Text(err)
                            .font(VistaTypography.labelSm)
                            .foregroundStyle(palette.mute)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                .padding(10)
                .background(palette.dangerSurface, in: RoundedRectangle(cornerRadius: VistaRadius.regular))
                .overlay(RoundedRectangle(cornerRadius: VistaRadius.regular).stroke(palette.danger.opacity(0.35), lineWidth: 1))
            }

            if let quota = activeQuota {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(alignment: .leading, spacing: VistaSpacing.sectionGap) {
                        ForEach(quota.groups) { group in
                            quotaGroupCard(group, now: context.date)
                        }
                    }
                }
                if prefs.showQuotaHistory {
                    QuotaHistoryView(
                        points: store.quotaHistory(for: prefs.selectedProvider),
                        bucketId: activeHistoryBucketId,
                        palette: palette
                    )
                }
            } else if activeQuotaError == nil {
                HStack(spacing: VistaSpacing.itemGap) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Fetching quota...")
                        .font(VistaTypography.bodyCompact)
                        .foregroundStyle(palette.mute)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .vistaCard(palette: palette)
            }
        } else if let caps = activeSnapshot?.capabilities {
            providerStatusCard(capabilities: caps)
        }

        tokensCard

        if prefs.selectedProvider == .all && prefs.showProviderBreakdown {
            ProviderBreakdownView(
                snapshots: store.snapshotsByProvider,
                window: prefs.selectedWindow,
                includeCache: prefs.showCacheSeparately,
                palette: palette
            )
        }

        if prefs.showDailyChart {
            DailyChartView(points: activeSummary.daily7Days, includeCache: prefs.showCacheSeparately, palette: palette)
        }

        if prefs.showRecentSessions {
            RecentSessionsView(sessions: activeSummary.recentSessions, includeCache: prefs.showCacheSeparately, palette: palette)
        }
    }

    private func providerStatusCard(capabilities: ProviderCapabilities) -> some View {
        let isAlpha = capabilities.isAlpha
        let title = "\(capabilities.displayName)\(isAlpha ? " · ALPHA" : " · Local")"
        let detail = capabilities.statusNote ?? "Local usage tracking only."
        return VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
            HStack(alignment: .top, spacing: VistaSpacing.itemGap) {
                Image(systemName: isAlpha ? "flask.fill" : "cylinder.split.1x2")
                    .font(.system(size: 13))
                    .foregroundStyle(isAlpha ? palette.alpha : palette.signal)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(VistaTypography.labelLg)
                        .foregroundStyle(palette.ink)
                    Text(detail)
                        .font(VistaTypography.labelSm)
                        .foregroundStyle(palette.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            if prefs.selectedProvider == .opencode && !capabilities.supportsQuota {
                HStack(spacing: 6) {
                    Button(action: {
                        withAnimation(VistaMotion.stateChange(reduceMotion: reduceMotion)) {
                            uiState.showingSettings = true
                        }
                    }) {
                        Label("Paste Token", systemImage: "key.fill")
                            .font(VistaTypography.labelSm)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                            .foregroundStyle(palette.accentInk)
                    }
                    .buttonStyle(.plain)

                    Button(action: openOpenCodeAuthPage) {
                        Label("opencode.ai/auth", systemImage: "arrow.up.right.square")
                            .font(VistaTypography.labelSm)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                            .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
                            .foregroundStyle(palette.ink)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .vistaCard(palette: palette, borderColor: isAlpha ? palette.alpha.opacity(0.45) : palette.border)
    }

    private func formattedTime(_ date: Date?) -> String {
        guard let date else { return "—" }
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        fmt.dateStyle = .none
        return fmt.string(from: date)
    }

    private func quotaGroupCard(_ group: QuotaGroup, now: Date) -> some View {
        VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
            Text(group.name.uppercased())
                .font(VistaTypography.sectionHeader)
                .tracking(0.6)
                .foregroundStyle(palette.mute)

            ForEach(group.buckets) { bucket in
                HStack(spacing: VistaSpacing.itemGap) {
                    let windowTag: String = switch bucket.window {
                    case "5h": "5H"
                    case "monthly": "MO"
                    default: "WK"
                    }
                    Text(windowTag)
                        .font(VistaTypography.labelMicro)
                        .tracking(0.4)
                        .foregroundStyle(palette.accent)
                        .frame(width: 24, alignment: .leading)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(palette.inset)
                            Capsule()
                                .fill(bucketColor(bucket))
                                .frame(width: max(4, geo.size.width * bucket.clampedFraction * uiState.gaugeSweepProgress))
                        }
                    }
                    .frame(height: 8)

                    Text("\(bucket.remainingPercent)%")
                        .font(VistaTypography.monoMetric)
                        .monospacedDigit()
                        .foregroundStyle(bucket.remainingPercent < 20 ? palette.danger : palette.ink)
                        .frame(width: 42, alignment: .trailing)

                    Text(VistaFormat.countdown(until: bucket.resetTime, now: now))
                        .font(VistaTypography.labelMicro)
                        .monospacedDigit()
                        .foregroundStyle(palette.mute)
                        .frame(width: 54, alignment: .trailing)
                }
                .help(bucketTooltip(bucket))
            }
        }
        .vistaCard(palette: palette)
    }

    private func bucketColor(_ bucket: QuotaBucket) -> Color {
        if bucket.remainingPercent < 20 { return palette.danger }
        if bucket.remainingPercent < 45 { return palette.caution }
        return palette.signal
    }

    private func bucketTooltip(_ bucket: QuotaBucket) -> String {
        var parts = ["\(bucket.name): \(bucket.remainingPercent)% remaining"]
        if let reset = bucket.resetTime {
            let fmt = DateFormatter()
            fmt.dateStyle = .medium
            fmt.timeStyle = .short
            parts.append("Resets \(fmt.string(from: reset))")
        }
        return parts.joined(separator: " · ")
    }

    private var activeTokenCounts: TokenCounts {
        switch prefs.selectedWindow {
        case .today: return activeSummary.today
        case .sevenDays: return activeSummary.last7Days
        case .allTime: return activeSummary.allTime
        }
    }

    private var activeModels: [ModelTokenUsage] {
        switch prefs.selectedWindow {
        case .today: return activeSummary.byModelToday
        case .sevenDays: return activeSummary.byModel7Days
        case .allTime: return activeSummary.byModelAllTime
        }
    }

    private var tokensCard: some View {
        VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
            HStack {
                Text("LOCAL TOKENS")
                    .font(VistaTypography.sectionHeader)
                    .tracking(0.6)
                    .foregroundStyle(palette.mute)
                Spacer()
                HStack(spacing: 2) {
                    ForEach(TokenWindow.allCases) { win in
                        let isSelected = prefs.selectedWindow == win
                        Button(action: {
                            withAnimation(VistaMotion.stateChange(reduceMotion: reduceMotion)) {
                                prefs.selectedWindow = win
                            }
                        }) {
                            Text(win.label)
                                .font(VistaTypography.labelMicro)
                                .fontWeight(isSelected ? .semibold : .medium)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .vistaSegmentedPill(isSelected: isSelected, palette: palette, cornerRadius: VistaRadius.xs)
                                .foregroundStyle(isSelected ? palette.accent : palette.mute)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
            }

            let heroTotal = prefs.showCacheSeparately ? activeTokenCounts.total : activeTokenCounts.nonCachedTotal
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(VistaFormat.compactTokens(heroTotal))
                    .font(VistaTypography.heroMetric)
                    .monospacedDigit()
                    .foregroundStyle(palette.ink)
                    .help("Exact: \(VistaFormat.exactTokens(heroTotal)) tokens")
                Text("\(activeTokenCounts.turns) turns")
                    .font(VistaTypography.labelSm)
                    .monospacedDigit()
                    .foregroundStyle(palette.mute)
                Spacer()
            }

            HStack(spacing: 4) {
                tokenPill("IN", activeTokenCounts.input)
                tokenPill("OUT", activeTokenCounts.output)
                if prefs.showCacheSeparately {
                    tokenPill("CACHE", activeTokenCounts.cacheRead)
                }
                if activeTokenCounts.thinking > 0 {
                    tokenPill("THINK", activeTokenCounts.thinking)
                }
            }

            if !activeModels.isEmpty {
                Divider().overlay(palette.border)
                VStack(alignment: .leading, spacing: 6) {
                    let sortedModels = activeModels.sorted {
                        let lhs = prefs.showCacheSeparately ? $0.counts.total : $0.counts.nonCachedTotal
                        let rhs = prefs.showCacheSeparately ? $1.counts.total : $1.counts.nonCachedTotal
                        return lhs > rhs
                    }
                    let topTotal = max(1, sortedModels.first.map { prefs.showCacheSeparately ? $0.counts.total : $0.counts.nonCachedTotal } ?? 1)
                    ForEach(sortedModels.prefix(3)) { item in
                        let itemVal = prefs.showCacheSeparately ? item.counts.total : item.counts.nonCachedTotal
                        HStack(spacing: VistaSpacing.itemGap) {
                            Text(VistaFormat.shortModelName(item.model))
                                .font(VistaTypography.bodyCompact)
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(palette.inset)
                                    Capsule()
                                        .fill(palette.primaryContainer)
                                        .frame(width: max(4, geo.size.width * (Double(itemVal) / Double(topTotal))))
                                }
                            }
                            .frame(width: 68, height: 6)
                            Text(VistaFormat.compactTokens(itemVal))
                                .font(VistaTypography.monoMetric)
                                .monospacedDigit()
                                .foregroundStyle(palette.mute)
                                .frame(width: 48, alignment: .trailing)
                        }
                        .help("\(item.model): \(VistaFormat.exactTokens(itemVal)) tokens (\(item.counts.turns) turns)")
                    }
                    if sortedModels.count > 3 {
                        let extra = sortedModels.count - 3
                        Text("+\(extra) \(extra == 1 ? "model" : "models")")
                            .font(VistaTypography.labelMicro)
                            .monospacedDigit()
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(palette.secondaryContainer, in: Capsule())
                            .foregroundStyle(palette.onSecondaryContainer)
                    }
                }
            }
        }
        .vistaCard(palette: palette)
    }

    private func tokenPill(_ label: String, _ value: Int64) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(VistaTypography.labelMicro)
                .foregroundStyle(palette.mute)
                .lineLimit(1)
            Text(VistaFormat.compactTokens(value))
                .font(VistaTypography.monoMetric)
                .monospacedDigit()
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
        .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border.opacity(0.6), lineWidth: 0.5))
    }

    private var settingsView: some View {
        VStack(alignment: .leading, spacing: VistaSpacing.sectionGap) {
            settingPicker("MENU BAR", selection: $prefs.displayMode)
            settingPicker("PRIMARY QUOTA", selection: $prefs.quotaTarget)
            settingPicker("THEME", selection: $prefs.theme)
            settingPicker("REFRESH", selection: $prefs.refreshInterval)

            opencodeAuthSection

            TailscaleSyncView(store: store, prefs: prefs, palette: palette)

            VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
                instrumentToggle("Include cache-read tokens", isOn: $prefs.showCacheSeparately)
                instrumentToggle("Show SQLite quota history", isOn: $prefs.showQuotaHistory)
                instrumentToggle("Show provider breakdown (ALL)", isOn: $prefs.showProviderBreakdown)
                instrumentToggle("Show 7-day daily chart", isOn: $prefs.showDailyChart)
                instrumentToggle("Show recent sessions", isOn: $prefs.showRecentSessions)
                instrumentToggle("Low-quota warning badge (<20%)", isOn: $prefs.showLowQuotaBadge)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .vistaCard(palette: palette)

            Button(action: copyHistoryExportJSON) {
                HStack {
                    Image(systemName: uiState.copiedHistory ? "checkmark" : "square.and.arrow.up")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(uiState.copiedHistory ? palette.signal : palette.ink)
                    Text(uiState.copiedHistory ? "Copied SQLite History JSON" : "Copy SQLite History (JSON)")
                        .font(VistaTypography.labelLg)
                    Spacer()
                }
                .foregroundStyle(uiState.copiedHistory ? palette.signal : palette.ink)
                .vistaCard(palette: palette, borderColor: uiState.copiedHistory ? palette.signal.opacity(0.5) : palette.border)
            }
            .buttonStyle(.plain)

            if let err = uiState.exportError {
                Text(err)
                    .font(VistaTypography.labelSm)
                    .foregroundStyle(palette.danger)
            }

            UpdateSettingsSection(updater: updater, autoCheckUpdates: $prefs.autoCheckUpdates, palette: palette)

            aboutSection
        }
        .onAppear {
            if uiState.opencodeTokenDraft.isEmpty && !prefs.opencodeApiKey.isEmpty {
                uiState.opencodeTokenDraft = prefs.opencodeApiKey
            }
        }
    }

    private var opencodeAuthSection: some View {
        let resolved = OpenCodeProvider().resolveAPIKeyWithSource()
        let isConnected = resolved != nil
        let statusText: String = {
            if let resolved {
                return "Connected · \(resolved.source.rawValue)"
            }
            return "Not configured"
        }()

        return VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
            HStack {
                Text("OPENCODE AUTH")
                    .font(VistaTypography.sectionHeader)
                    .tracking(0.6)
                    .foregroundStyle(palette.mute)
                Spacer()
                Text(statusText)
                    .font(VistaTypography.labelMicro)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        (isConnected ? palette.signalSurface : palette.inset),
                        in: Capsule()
                    )
                    .foregroundStyle(isConnected ? palette.signal : palette.caution)
            }

            HStack(spacing: 6) {
                Group {
                    if uiState.showOpenCodeToken {
                        TextField("Paste OpenCode Go / Zen API key", text: $uiState.opencodeTokenDraft)
                    } else {
                        SecureField("Paste OpenCode Go / Zen API key", text: $uiState.opencodeTokenDraft)
                    }
                }
                .textFieldStyle(.plain)
                .font(VistaTypography.monoMetric)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
                .foregroundStyle(palette.ink)

                Button(action: { uiState.showOpenCodeToken.toggle() }) {
                    Image(systemName: uiState.showOpenCodeToken ? "eye.slash" : "eye")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.mute)
                        .frame(width: 26, height: 26)
                        .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                        .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help(uiState.showOpenCodeToken ? "Hide token" : "Show token")
            }

            HStack(spacing: 6) {
                Button(action: saveOpenCodeToken) {
                    Text("Save & Connect")
                        .font(VistaTypography.labelSm)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(palette.accent, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                        .foregroundStyle(palette.accentInk)
                }
                .buttonStyle(.plain)

                if !prefs.opencodeApiKey.isEmpty {
                    Button(action: clearOpenCodeToken) {
                        Text("Clear")
                            .font(VistaTypography.labelSm)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                            .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
                            .foregroundStyle(palette.danger)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button(action: {
                    uiState.opencodeAuthFeedback = "Re-scanning OpenCode config..."
                    store.refreshAll()
                }) {
                    Label("Re-detect", systemImage: "arrow.clockwise")
                        .font(VistaTypography.labelSm)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                        .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
                        .foregroundStyle(palette.ink)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                Button(action: openOpenCodeAuthPage) {
                    Label("Open opencode.ai/auth", systemImage: "arrow.up.right.square")
                        .font(VistaTypography.labelSm)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                        .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
                        .foregroundStyle(palette.ink)
                }
                .buttonStyle(.plain)

                Button(action: copyOpenCodeLoginCommand) {
                    Label(
                        uiState.copiedOpenCodeCmd ? "Copied!" : "Copy: opencode auth login",
                        systemImage: uiState.copiedOpenCodeCmd ? "checkmark" : "terminal"
                    )
                    .font(VistaTypography.labelSm)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                    .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
                    .foregroundStyle(uiState.copiedOpenCodeCmd ? palette.signal : palette.mute)
                }
                .buttonStyle(.plain)
            }

            if let feedback = uiState.opencodeAuthFeedback {
                Text(feedback)
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.mute)
            } else {
                Text("Auto-reads ~/.local/share/opencode/auth.json or opencode.json. Paste a key here if not detected.")
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .vistaCard(palette: palette)
    }

    private func saveOpenCodeToken() {
        let trimmed = uiState.opencodeTokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        uiState.opencodeTokenDraft = trimmed
        prefs.opencodeApiKey = trimmed
        uiState.opencodeAuthFeedback = trimmed.isEmpty
            ? "Manual token cleared. Falling back to auto-detection."
            : "Token saved. Refreshing OpenCode quota..."
        store.refreshAll()
    }

    private func clearOpenCodeToken() {
        uiState.opencodeTokenDraft = ""
        prefs.opencodeApiKey = ""
        uiState.opencodeAuthFeedback = "Manual token cleared. Falling back to auto-detection."
        store.refreshAll()
    }

    private func openOpenCodeAuthPage() {
        if let url = URL(string: "https://opencode.ai/auth") {
            NSWorkspace.shared.open(url)
        }
    }

    private func copyOpenCodeLoginCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("opencode auth login", forType: .string)
        uiState.copiedOpenCodeCmd = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            uiState.copiedOpenCodeCmd = false
        }
    }

    private func copyHistoryExportJSON() {
        uiState.exportError = nil
        Task {
            do {
                let data = try await store.exportHistoryJSON()
                guard let json = String(data: data, encoding: .utf8) else {
                    uiState.exportError = "Failed to encode history JSON."
                    return
                }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(json, forType: .string)
                uiState.copiedHistory = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    uiState.copiedHistory = false
                }
            } catch {
                uiState.exportError = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func instrumentToggle(_ label: String, isOn: Binding<Bool>) -> some View {
        Button(action: {
            withAnimation(VistaMotion.stateChange(reduceMotion: reduceMotion)) {
                isOn.wrappedValue.toggle()
            }
        }) {
            HStack {
                Text(label)
                    .font(VistaTypography.bodyCompact)
                    .foregroundStyle(palette.ink)
                Spacer()
                ZStack(alignment: isOn.wrappedValue ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn.wrappedValue ? palette.signalSurface : palette.inset)
                        .frame(width: 34, height: 18)
                        .overlay(
                            Capsule()
                                .stroke(isOn.wrappedValue ? palette.signal.opacity(0.7) : palette.border, lineWidth: 1)
                        )
                    Circle()
                        .fill(isOn.wrappedValue ? palette.signal : palette.mute)
                        .frame(width: 12, height: 12)
                        .padding(.horizontal, 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func settingPicker<T: CaseIterable & Hashable & Identifiable>(_ title: String, selection: Binding<T>) -> some View where T.AllCases: RandomAccessCollection {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(VistaTypography.sectionHeader)
                .tracking(0.6)
                .foregroundStyle(palette.mute)
            HStack(spacing: 2) {
                ForEach(Array(T.allCases)) { option in
                    let isSelected = selection.wrappedValue == option
                    Button(action: {
                        withAnimation(VistaMotion.stateChange(reduceMotion: reduceMotion)) {
                            selection.wrappedValue = option
                        }
                    }) {
                        Text(labelFor(option))
                            .font(VistaTypography.labelSm)
                            .fontWeight(isSelected ? .semibold : .medium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .vistaSegmentedPill(isSelected: isSelected, palette: palette)
                            .foregroundStyle(isSelected ? palette.ink : palette.mute)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.regular))
            .overlay(RoundedRectangle(cornerRadius: VistaRadius.regular).stroke(palette.border, lineWidth: 1))
        }
        .vistaCard(palette: palette)
    }

    private var aboutSection: some View {
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.3.0"
        return HStack(spacing: VistaSpacing.itemGap) {
            VistaLockupView(palette: palette, markSize: 22)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("v\(version)")
                    .font(VistaTypography.monoMetric)
                    .monospacedDigit()
                    .foregroundStyle(palette.ink)
                Text("macOS Menu Bar Instrument")
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.mute)
            }
        }
        .vistaCard(palette: palette)
    }

    private func labelFor<T>(_ value: T) -> String {
        if let v = value as? MenuBarDisplayMode { return v.label }
        if let v = value as? PrimaryQuotaTarget { return v.label }
        if let v = value as? VisualTheme { return v.label }
        if let v = value as? RefreshIntervalOption { return v.label }
        return "\(value)"
    }

    private var footerBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if !uiState.showingSettings {
                    let updatedStr = activeQuota.map { " · \(formattedTime($0.fetchedAt))" } ?? ""
                    let sessionWord = activeSummary.scannedFiles == 1 ? "session" : "sessions"
                    Text("\(activeSummary.scannedFiles) \(sessionWord) · \(String(format: "%.0f", activeSummary.scanDurationMs))ms\(updatedStr)")
                        .font(VistaTypography.labelMicro)
                        .monospacedDigit()
                        .foregroundStyle(palette.mute)
                } else {
                    Text("Preferences saved automatically")
                        .font(VistaTypography.labelMicro)
                        .foregroundStyle(palette.mute)
                }
                Spacer()
                VistaGhostDangerButton(title: "Quit", palette: palette) {
                    NSApplication.shared.terminate(nil)
                }
            }
            if !uiState.showingSettings {
                Text("Local SQLite · Antigravity, OpenCode & Claude")
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.mute.opacity(0.82))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    private func copySummaryToClipboard() {
        var lines: [String] = ["Vista — \(prefs.selectedProvider.fullName) Status"]
        if let quota = activeQuota {
            for g in quota.groups {
                let buckets = g.buckets.map { "\($0.window): \($0.remainingPercent)%" }.joined(separator: ", ")
                lines.append("\(g.name): \(buckets)")
            }
        }
        let todayVal = prefs.showCacheSeparately ? activeSummary.today.total : activeSummary.today.nonCachedTotal
        let sevenVal = prefs.showCacheSeparately ? activeSummary.last7Days.total : activeSummary.last7Days.nonCachedTotal
        let allVal = prefs.showCacheSeparately ? activeSummary.allTime.total : activeSummary.allTime.nonCachedTotal
        lines.append("Tokens Today: \(VistaFormat.exactTokens(todayVal))")
        lines.append("Tokens 7 Days: \(VistaFormat.exactTokens(sevenVal))")
        lines.append("Tokens All Time: \(VistaFormat.exactTokens(allVal))")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        uiState.copiedSummary = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            uiState.copiedSummary = false
        }
    }
}
