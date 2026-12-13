import AppKit
import SwiftUI
import VistaCore
import VistaUpdater

@MainActor
final class PopoverUIState: ObservableObject {
    @Published var showingSettings: Bool
    @Published var copiedSummary = false
    @Published var copiedHistory = false
    @Published var exportError: String? = nil
    @Published var gaugeSweepProgress: Double = 1.0

    init(initialSettingsOpen: Bool = false) {
        self.showingSettings = initialSettingsOpen
    }
}

struct PopoverView: View {
    @ObservedObject var store: VistaStore
    @ObservedObject var prefs: VistaPreferences
    @ObservedObject var updater: UpdateManager
    @StateObject private var uiState: PopoverUIState

    private let enableScroll: Bool

    private var palette: VistaPalette {
        VistaPalette.forTheme(prefs.theme)
    }

    var body: some View {
        ZStack {
            if palette.isGlass {
                Rectangle().fill(.ultraThinMaterial)
            } else {
                palette.bg
            }

            VStack(alignment: .leading, spacing: 10) {
                headerBar

                if uiState.showingSettings {
                    settingsView
                } else if enableScroll {
                    let maxScrollHeight = min(820, max(540, (NSScreen.main?.visibleFrame.height ?? 900) - 96))
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 10) {
                            UpdateBannerView(updater: updater, palette: palette)
                            dashboardView
                        }
                    }
                    .frame(maxHeight: maxScrollHeight)
                } else {
                    UpdateBannerView(updater: updater, palette: palette)
                    dashboardView
                }

                footerBar
            }
            .padding(14)
        }
        .frame(width: 376)
        .onAppear {
            uiState.gaugeSweepProgress = 0.0
            withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
                uiState.gaugeSweepProgress = 1.0
            }
        }
    }

    @MainActor
    init(
        store: VistaStore,
        prefs: VistaPreferences,
        updater: UpdateManager = UpdateManager(),
        initialSettingsOpen: Bool = false,
        enableScroll: Bool = true
    ) {
        self.store = store
        self.prefs = prefs
        self.updater = updater
        self.enableScroll = enableScroll
        _uiState = StateObject(wrappedValue: PopoverUIState(initialSettingsOpen: initialSettingsOpen))
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 7, height: 7)
            Text(uiState.showingSettings ? "VISTA · SETTINGS" : "VISTA · \(prefs.selectedProvider.fullName)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(1.1)
                .foregroundStyle(palette.ink)

            let headerAlpha = activeSnapshot?.capabilities.isAlpha ?? prefs.selectedProvider.isAlpha
            if !uiState.showingSettings && headerAlpha {
                Text("ALPHA")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(palette.accent.opacity(0.22), in: RoundedRectangle(cornerRadius: 3))
                    .foregroundStyle(palette.accent)
            }

            if !uiState.showingSettings && activeSupportsQuota && LowQuotaBadge.shouldShowWarning(snapshot: activeQuota, enabled: prefs.showLowQuotaBadge) {
                Text("LOW QUOTA")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(palette.danger.opacity(0.2), in: RoundedRectangle(cornerRadius: 3))
                    .foregroundStyle(palette.danger)
            }

            Spacer()

            if !uiState.showingSettings {
                Button(action: copySummaryToClipboard) {
                    Image(systemName: uiState.copiedSummary ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(uiState.copiedSummary ? palette.signal : palette.mute)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Copy quota & token summary")

                Button(action: { store.refreshAll() }) {
                    TimelineView(.animation(paused: !store.isRefreshing)) { context in
                        let angle = store.isRefreshing
                            ? (context.date.timeIntervalSinceReferenceDate / 0.9)
                                .truncatingRemainder(dividingBy: 1.0) * 360
                            : 0
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accent)
                            .frame(width: 22, height: 22)
                            .rotationEffect(.degrees(angle))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Refresh quota & local transcripts")
            }

            Button(action: { uiState.showingSettings.toggle() }) {
                Image(systemName: uiState.showingSettings ? "xmark" : "slider.horizontal.3")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(uiState.showingSettings ? palette.accent : palette.mute)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(uiState.showingSettings ? "Back to dashboard" : "Preferences")
        }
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
        HStack(spacing: 4) {
            ForEach(ProviderScope.allCases) { scope in
                let isSelected = prefs.selectedProvider == scope
                let isAlpha = scope.providerId.flatMap { store.snapshotsByProvider[$0]?.capabilities.isAlpha } ?? scope.isAlpha
                Button(action: { prefs.selectedProvider = scope }) {
                    HStack(spacing: 3) {
                        Text(scope.label)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                        if isAlpha {
                            Text("α")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundStyle(isSelected ? palette.accentInk : palette.accent)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(
                        isSelected ? palette.accent : Color.clear,
                        in: RoundedRectangle(cornerRadius: 4)
                    )
                    .foregroundStyle(isSelected ? palette.accentInk : palette.mute)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
    }

    private var activeHistoryBucketId: String {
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
        providerSwitcherBar

        if let dbErr = store.historyError {
            HStack(spacing: 6) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 10))
                    .foregroundStyle(palette.danger)
                Text("SQLite history unavailable: \(dbErr)")
                    .font(.system(size: 10))
                    .foregroundStyle(palette.mute)
                    .lineLimit(2)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        }

        if let scanErr = activeScanError {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(palette.danger)
                Text("Scan error: \(scanErr)")
                    .font(.system(size: 10))
                    .foregroundStyle(palette.mute)
                    .lineLimit(2)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
        }

        if activeSupportsQuota {
            if let err = activeQuotaError {
                let bannerTitle = activeQuota == nil
                    ? "Quota unavailable"
                    : "Quota refresh failed · cached \(formattedTime(activeQuota?.fetchedAt))"
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.danger)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bannerTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.ink)
                        Text(err)
                            .font(.system(size: 10))
                            .foregroundStyle(palette.mute)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                .padding(10)
                .background(palette.danger.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.danger.opacity(0.35), lineWidth: 1))
            }

            if let quota = activeQuota {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(quota.groups) { group in
                            quotaGroupCard(group, now: context.date)
                        }
                    }
                }
                if prefs.showQuotaHistory {
                    QuotaHistoryView(points: store.quotaHistory, bucketId: activeHistoryBucketId, palette: palette)
                }
            } else if activeQuotaError == nil {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Fetching quota...")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.mute)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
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
        let title = "\(capabilities.displayName.uppercased())\(isAlpha ? " · ALPHA" : " · LOCAL")"
        let detail = capabilities.statusNote ?? "Local usage tracking only."
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: isAlpha ? "flask.fill" : "cylinder.split.1x2")
                .font(.system(size: 12))
                .foregroundStyle(isAlpha ? palette.accent : palette.signal)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(palette.ink)
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(palette.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(10)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(isAlpha ? palette.accent.opacity(0.45) : palette.border, lineWidth: 1))
    }

    private func formattedTime(_ date: Date?) -> String {
        guard let date else { return "—" }
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        fmt.dateStyle = .none
        return fmt.string(from: date)
    }

    private func quotaGroupCard(_ group: QuotaGroup, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(group.name.uppercased())
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(palette.mute)

            ForEach(group.buckets) { bucket in
                HStack(spacing: 8) {
                    Text(bucket.window == "5h" ? "5H" : "WK")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                        .frame(width: 22, alignment: .leading)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(palette.inset)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(bucketColor(bucket))
                                .frame(width: max(4, geo.size.width * bucket.clampedFraction * uiState.gaugeSweepProgress))
                        }
                    }
                    .frame(height: 8)

                    Text("\(bucket.remainingPercent)%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)
                        .frame(width: 40, alignment: .trailing)

                    Text(VistaFormat.countdown(until: bucket.resetTime, now: now))
                        .font(.system(size: 10, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.mute)
                        .frame(width: 54, alignment: .trailing)
                }
                .help(bucketTooltip(bucket))
            }
        }
        .padding(10)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
    }

    private func bucketColor(_ bucket: QuotaBucket) -> Color {
        if bucket.remainingPercent < 20 { return palette.danger }
        if bucket.remainingPercent < 45 { return palette.accent }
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
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("LOCAL TOKENS")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(palette.mute)
                Spacer()
                HStack(spacing: 2) {
                    ForEach(TokenWindow.allCases) { win in
                        Button(action: { prefs.selectedWindow = win }) {
                            Text(win.label)
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(
                                    prefs.selectedWindow == win ? palette.accent : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 3)
                                )
                                .foregroundStyle(prefs.selectedWindow == win ? palette.accentInk : palette.mute)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: 4))
            }

            let heroTotal = prefs.showCacheSeparately ? activeTokenCounts.total : activeTokenCounts.nonCachedTotal
            HStack(alignment: .firstTextBaseline) {
                Text(VistaFormat.compactTokens(heroTotal))
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.ink)
                    .help("Exact: \(VistaFormat.exactTokens(heroTotal)) tokens")
                Text("(\(activeTokenCounts.turns) turns)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.mute)
                Spacer()
            }

            HStack(spacing: 6) {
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
                VStack(alignment: .leading, spacing: 4) {
                    let sortedModels = activeModels.sorted {
                        let lhs = prefs.showCacheSeparately ? $0.counts.total : $0.counts.nonCachedTotal
                        let rhs = prefs.showCacheSeparately ? $1.counts.total : $1.counts.nonCachedTotal
                        return lhs > rhs
                    }
                    let topTotal = max(1, sortedModels.first.map { prefs.showCacheSeparately ? $0.counts.total : $0.counts.nonCachedTotal } ?? 1)
                    ForEach(sortedModels.prefix(3)) { item in
                        let itemVal = prefs.showCacheSeparately ? item.counts.total : item.counts.nonCachedTotal
                        HStack(spacing: 6) {
                            Text(VistaFormat.shortModelName(item.model))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                            Spacer()
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 2).fill(palette.inset)
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(palette.accent.opacity(0.85))
                                        .frame(width: max(3, geo.size.width * (Double(itemVal) / Double(topTotal))))
                                }
                            }
                            .frame(width: 68, height: 5)
                            Text(VistaFormat.compactTokens(itemVal))
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.mute)
                                .frame(width: 44, alignment: .trailing)
                        }
                        .help("\(item.model): \(VistaFormat.exactTokens(itemVal)) tokens (\(item.counts.turns) turns)")
                    }
                    if sortedModels.count > 3 {
                        let extra = sortedModels.count - 3
                        Text("+\(extra) more \(extra == 1 ? "model" : "models")")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(palette.mute.opacity(0.8))
                    }
                }
            }
        }
        .padding(10)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
    }

    private func tokenPill(_ label: String, _ value: Int64) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.mute)
            Text(VistaFormat.compactTokens(value))
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.ink)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(palette.inset, in: RoundedRectangle(cornerRadius: 4))
    }

    private var settingsView: some View {
        VStack(alignment: .leading, spacing: 10) {
            settingPicker("MENU BAR", selection: $prefs.displayMode)
            settingPicker("PRIMARY QUOTA", selection: $prefs.quotaTarget)
            settingPicker("THEME", selection: $prefs.theme)
            settingPicker("REFRESH", selection: $prefs.refreshInterval)

            VStack(alignment: .leading, spacing: 8) {
                instrumentToggle("Include cache-read tokens", isOn: $prefs.showCacheSeparately)
                instrumentToggle("Show SQLite quota history", isOn: $prefs.showQuotaHistory)
                instrumentToggle("Show provider breakdown (ALL)", isOn: $prefs.showProviderBreakdown)
                instrumentToggle("Show 7-day daily chart", isOn: $prefs.showDailyChart)
                instrumentToggle("Show recent sessions", isOn: $prefs.showRecentSessions)
                instrumentToggle("Low-quota warning badge (<20%)", isOn: $prefs.showLowQuotaBadge)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))

            Button(action: copyHistoryExportJSON) {
                HStack {
                    Image(systemName: uiState.copiedHistory ? "checkmark" : "square.and.arrow.up")
                        .font(.system(size: 11))
                        .foregroundStyle(uiState.copiedHistory ? palette.signal : palette.ink)
                    Text(uiState.copiedHistory ? "Copied SQLite History JSON" : "Copy SQLite History (JSON)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    Spacer()
                }
                .foregroundStyle(uiState.copiedHistory ? palette.signal : palette.ink)
                .padding(10)
                .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(uiState.copiedHistory ? palette.signal.opacity(0.5) : palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)

            if let err = uiState.exportError {
                Text(err)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.danger)
            }

            UpdateSettingsSection(updater: updater, autoCheckUpdates: $prefs.autoCheckUpdates, palette: palette)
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
        Button(action: { isOn.wrappedValue.toggle() }) {
            HStack {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.ink)
                Spacer()
                ZStack(alignment: isOn.wrappedValue ? .trailing : .leading) {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(isOn.wrappedValue ? palette.signal.opacity(0.28) : palette.inset)
                        .frame(width: 34, height: 18)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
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
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(palette.mute)
            HStack(spacing: 4) {
                ForEach(Array(T.allCases)) { option in
                    let isSelected = selection.wrappedValue == option
                    Button(action: { selection.wrappedValue = option }) {
                        Text(labelFor(option))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(
                                isSelected ? palette.accent : palette.inset,
                                in: RoundedRectangle(cornerRadius: 4)
                            )
                            .foregroundStyle(isSelected ? palette.accentInk : palette.ink)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(8)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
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
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(palette.mute)
                } else {
                    Text("Preferences saved automatically")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(palette.mute)
                }
                Spacer()
                Button(action: { NSApplication.shared.terminate(nil) }) {
                    Text("Quit")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.mute)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(palette.panel, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            if !uiState.showingSettings {
                Text("SQLite history · Antigravity, OpenCode & Claude Code (Alpha)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(palette.mute.opacity(0.82))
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
