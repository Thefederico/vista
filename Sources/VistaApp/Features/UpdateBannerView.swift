import AppKit
import SwiftUI
import VistaUpdater

struct UpdateBannerView: View {
    @ObservedObject var updater: UpdateManager
    let palette: VistaPalette

    var body: some View {
        switch updater.state {
        case .available(let release):
            bannerContainer(borderColor: palette.accent.opacity(0.45)) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Update \(release.tagName) available")
                            .font(VistaTypography.labelLg)
                            .foregroundStyle(palette.ink)
                        Text("Verified SHA-256 · Auto-relaunch")
                            .font(VistaTypography.labelMicro)
                            .foregroundStyle(palette.mute)
                    }
                    Spacer()
                    Button(action: {
                        Task { await updater.installUpdate(release) }
                    }) {
                        Text("Update")
                            .font(VistaTypography.labelSm)
                            .fontWeight(.semibold)
                            .foregroundStyle(palette.accentInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(palette.accent, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                    }
                    .buttonStyle(.plain)
                }
            }

        case .downloading(let release, let progress):
            bannerContainer(borderColor: palette.accent.opacity(0.45)) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Downloading \(release.tagName)…")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.ink)
                        Spacer()
                        if let progress {
                            Text("\(Int((progress * 100).rounded()))%")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(palette.mute)
                        }
                    }
                    ProgressView(value: progress ?? 0.5)
                        .progressViewStyle(.linear)
                        .tint(palette.accent)
                }
            }

        case .verifying(let release), .installing(let release):
            bannerContainer(borderColor: palette.signal.opacity(0.45)) {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Verifying & installing \(release.tagName)…")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.ink)
                    Spacer()
                }
            }

        default:
            EmptyView()
        }
    }

    private func bannerContainer<Content: View>(borderColor: Color, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.panel, in: RoundedRectangle(cornerRadius: VistaRadius.regular))
            .overlay(RoundedRectangle(cornerRadius: VistaRadius.regular).stroke(borderColor, lineWidth: 1))
    }
}

struct UpdateSettingsSection: View {
    @ObservedObject var updater: UpdateManager
    @Binding var autoCheckUpdates: Bool
    let palette: VistaPalette

    var body: some View {
        VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
            HStack {
                Text("UPDATES")
                    .font(VistaTypography.sectionHeader)
                    .tracking(0.6)
                    .foregroundStyle(palette.mute)
                Spacer()
                Text(versionLabel)
                    .font(VistaTypography.labelMicro)
                    .monospacedDigit()
                    .foregroundStyle(palette.mute)
            }

            Button(action: { autoCheckUpdates.toggle() }) {
                HStack {
                    Text("Check GitHub Releases automatically")
                        .font(VistaTypography.bodyCompact)
                        .foregroundStyle(palette.ink)
                    Spacer()
                    ZStack(alignment: autoCheckUpdates ? .trailing : .leading) {
                        Capsule()
                            .fill(autoCheckUpdates ? palette.signalSurface : palette.inset)
                            .frame(width: 34, height: 18)
                            .overlay(
                                Capsule()
                                    .stroke(autoCheckUpdates ? palette.signal.opacity(0.7) : palette.border, lineWidth: 1)
                            )
                        Circle()
                            .fill(autoCheckUpdates ? palette.signal : palette.mute)
                            .frame(width: 12, height: 12)
                            .padding(.horizontal, 3)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            statusRow

            actionRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .vistaCard(palette: palette)
    }

    private var versionLabel: String {
        if let build = updater.currentBuildNumber {
            return "v\(updater.currentVersion.description) (\(build))"
        }
        return "v\(updater.currentVersion.description)"
    }

    @ViewBuilder
    private var statusRow: some View {
        switch updater.state {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Checking GitHub Releases…")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.mute)
            }
        case .upToDate(let current, _):
            Text("Up to date (v\(current.description))")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(palette.signal)
        case .available(let release):
            HStack(spacing: 6) {
                Text("New release: \(release.tagName)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.accent)
                Spacer()
                Button("Release Notes") {
                    NSWorkspace.shared.open(release.htmlURL)
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(palette.mute)
                .buttonStyle(.plain)
            }
        case .downloading(let release, let progress):
            VStack(alignment: .leading, spacing: 4) {
                Text("Downloading \(release.zipAsset.name)… \(progress.map { "\(Int(($0 * 100).rounded()))%" } ?? "")")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.ink)
                ProgressView(value: progress ?? 0.5)
                    .progressViewStyle(.linear)
                    .tint(palette.accent)
            }
        case .verifying(let release):
            Text("Verifying SHA-256 for \(release.tagName)…")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(palette.ink)
        case .installing(let release):
            Text("Installing \(release.tagName) and relaunching…")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(palette.signal)
        case .failed(let message):
            Text(message)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(palette.danger)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var actionRow: some View {
        switch updater.state {
        case .available(let release):
            Button(action: {
                Task { await updater.installUpdate(release) }
            }) {
                HStack {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 11))
                    Text("Install \(release.tagName) & Relaunch")
                        .font(VistaTypography.labelLg)
                    Spacer()
                }
                .foregroundStyle(palette.accentInk)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
            }
            .buttonStyle(.plain)

        case .checking, .downloading, .verifying, .installing:
            EmptyView()

        default:
            Button(action: {
                Task { await updater.checkForUpdates(silentIfUpToDateOrFailed: false) }
            }) {
                HStack {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 11))
                    Text("Check for Updates")
                        .font(VistaTypography.labelLg)
                    Spacer()
                }
                .foregroundStyle(palette.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }
}
