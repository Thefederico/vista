import AppKit
import SwiftUI
import VistaCore

@MainActor
final class TailscaleSyncFormState: ObservableObject {
    @Published var peerNameDraft = ""
    @Published var peerHostDraft = ""
    @Published var peerPortDraft = "\(SyncPeerConfig.defaultPort)"
    @Published var peerTokenDraft = ""
    @Published var serverPortDraft = ""
    @Published var showServerToken = false
    @Published var copiedEndpoint = false
    @Published var showAddManual = false
}

struct TailscaleSyncView: View {
    @ObservedObject var store: VistaStore
    @ObservedObject var prefs: VistaPreferences
    let palette: VistaPalette

    @StateObject private var form = TailscaleSyncFormState()

    private var statusBadgeText: String {
        if store.isSyncingPeers {
            return "Syncing…"
        }
        if let port = store.syncServerPort {
            return "Listening :\(port)"
        }
        if !store.syncedPeers.isEmpty {
            let count = store.syncedPeers.count
            return "\(count) \(count == 1 ? "peer" : "peers")"
        }
        return "Off"
    }

    private var statusBadgeColor: Color {
        if store.syncServerError != nil {
            return palette.danger
        }
        if store.syncServerPort != nil || !store.syncedPeers.isEmpty {
            return palette.signal
        }
        return palette.mute
    }

    var body: some View {
        VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
            HStack {
                Text("TAILSCALE SYNC")
                    .font(VistaTypography.sectionHeader)
                    .tracking(0.6)
                    .foregroundStyle(palette.mute)
                Spacer()
                Text(statusBadgeText)
                    .font(VistaTypography.labelMicro)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        (store.syncServerPort != nil || !store.syncedPeers.isEmpty) ? palette.signalSurface : palette.inset,
                        in: Capsule()
                    )
                    .foregroundStyle(statusBadgeColor)
            }

            // Scope toggle (This Mac / All Macs)
            HStack(spacing: 2) {
                ForEach(DeviceScope.allCases) { scope in
                    let isSelected = prefs.deviceScope == scope
                    Button(action: {
                        prefs.deviceScope = scope
                        store.refreshAll(includeRemote: scope == .allMacs, peers: prefs.syncPeers)
                    }) {
                        Text(scope.label)
                            .font(VistaTypography.labelSm)
                            .fontWeight(isSelected ? .semibold : .medium)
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

            // Share this Mac toggle
            Button(action: {
                prefs.syncSharingEnabled.toggle()
                store.applySyncServerSettings(prefs: prefs)
            }) {
                HStack {
                    Text("Share this Mac's data")
                        .font(VistaTypography.bodyCompact)
                        .foregroundStyle(palette.ink)
                    Spacer()
                    ZStack(alignment: prefs.syncSharingEnabled ? .trailing : .leading) {
                        Capsule()
                            .fill(prefs.syncSharingEnabled ? palette.signalSurface : palette.inset)
                            .frame(width: 34, height: 18)
                            .overlay(
                                Capsule()
                                    .stroke(prefs.syncSharingEnabled ? palette.signal.opacity(0.7) : palette.border, lineWidth: 1)
                            )
                        Circle()
                            .fill(prefs.syncSharingEnabled ? palette.signal : palette.mute)
                            .frame(width: 12, height: 12)
                            .padding(.horizontal, 3)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if prefs.syncSharingEnabled {
                sharingDetailsSection
            }

            if let serverErr = store.syncServerError {
                Text(serverErr)
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.danger)
            }

            Divider().overlay(palette.border)

            peersSection
        }
        .vistaCard(palette: palette)
        .onAppear {
            if form.serverPortDraft.isEmpty {
                form.serverPortDraft = "\(prefs.syncPort)"
            }
            if store.tailscaleStatus == nil {
                store.discoverTailscalePeers()
            }
        }
    }

    private var sharingDetailsSection: some View {
        let hostForCopy = store.tailscaleStatus?.selfIPv4
            ?? store.tailscaleStatus?.selfHostName
            ?? prefs.deviceName
        let endpointText = "\(hostForCopy):\(prefs.syncPort)"

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Name")
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.mute)
                    .frame(width: 40, alignment: .leading)
                TextField("This Mac", text: $prefs.deviceName)
                    .textFieldStyle(.plain)
                    .font(VistaTypography.labelSm)
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                    .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))

                Text("Port")
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.mute)
                TextField("48215", text: $form.serverPortDraft)
                    .textFieldStyle(.plain)
                    .font(VistaTypography.monoMetric)
                    .foregroundStyle(palette.ink)
                    .frame(width: 56)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                    .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
                    .onSubmit {
                        if let parsed = Int(form.serverPortDraft), (1...65535).contains(parsed) {
                            prefs.syncPort = parsed
                            store.applySyncServerSettings(prefs: prefs)
                        }
                    }
            }

            HStack(spacing: 6) {
                Text("Token")
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.mute)
                    .frame(width: 40, alignment: .leading)
                Group {
                    if form.showServerToken {
                        TextField("Optional bearer token", text: $prefs.syncAuthToken)
                    } else {
                        SecureField("Optional bearer token", text: $prefs.syncAuthToken)
                    }
                }
                .textFieldStyle(.plain)
                .font(VistaTypography.monoMetric)
                .foregroundStyle(palette.ink)
                .onSubmit {
                    store.applySyncServerSettings(prefs: prefs)
                }

                Button(action: { form.showServerToken.toggle() }) {
                    Image(systemName: form.showServerToken ? "eye.slash" : "eye")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.mute)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
            .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))

            HStack {
                Text(endpointText)
                    .font(VistaTypography.monoMetric)
                    .foregroundStyle(palette.mute)
                    .lineLimit(1)
                Spacer()
                Button(action: {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(endpointText, forType: .string)
                    form.copiedEndpoint = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        form.copiedEndpoint = false
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: form.copiedEndpoint ? "checkmark" : "doc.on.doc")
                        Text(form.copiedEndpoint ? "Copied" : "Copy")
                    }
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(form.copiedEndpoint ? palette.signal : palette.accent)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var peersSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("REMOTE MACS")
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.mute)
                Spacer()
                Button(action: { store.discoverTailscalePeers() }) {
                    HStack(spacing: 3) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                        Text("Discover")
                    }
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.accent)
                }
                .buttonStyle(.plain)

                Button(action: { form.showAddManual.toggle() }) {
                    HStack(spacing: 3) {
                        Image(systemName: form.showAddManual ? "minus.circle" : "plus.circle")
                        Text("Manual")
                    }
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.accent)
                }
                .buttonStyle(.plain)
            }

            if let ts = store.tailscaleStatus {
                if ts.isAvailable, !ts.peers.isEmpty {
                    let configuredHosts = Set(prefs.syncPeers.map(\.host))
                    let candidates = ts.peers.filter { !configuredHosts.contains($0.preferredHost) && !configuredHosts.contains($0.ipv4) }
                    if !candidates.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(candidates.prefix(3)) { peer in
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(peer.online ? palette.signal : palette.mute)
                                        .frame(width: 6, height: 6)
                                    Text(peer.hostName)
                                        .font(VistaTypography.labelSm)
                                        .foregroundStyle(palette.ink)
                                    Text(peer.ipv4)
                                        .font(VistaTypography.monoMetric)
                                        .foregroundStyle(palette.mute)
                                    Spacer()
                                    Button("Add") {
                                        let newPeer = SyncPeerConfig(
                                            name: peer.hostName,
                                            host: peer.preferredHost,
                                            port: SyncPeerConfig.defaultPort,
                                            authToken: prefs.syncAuthToken
                                        )
                                        prefs.syncPeers.append(newPeer)
                                        store.syncNow(peers: prefs.syncPeers, includeRemote: prefs.deviceScope == .allMacs)
                                    }
                                    .font(VistaTypography.labelMicro)
                                    .foregroundStyle(palette.accent)
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                            }
                        }
                    }
                } else if let note = ts.note {
                    Text(note)
                        .font(VistaTypography.labelMicro)
                        .foregroundStyle(palette.mute)
                }
            }

            if form.showAddManual {
                manualAddForm
            }

            if prefs.syncPeers.isEmpty {
                Text("No remote Macs added yet. Add your Mac mini's Tailscale IP or hostname.")
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(palette.mute)
            } else {
                ForEach(prefs.syncPeers) { peer in
                    let status = store.syncedPeers.first(where: { $0.endpoint == peer.endpoint })
                    peerRow(peer: peer, status: status)
                }

                Button(action: {
                    store.syncNow(peers: prefs.syncPeers, includeRemote: prefs.deviceScope == .allMacs)
                }) {
                    HStack {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text(store.isSyncingPeers ? "Syncing Peers…" : "Sync Peers Now")
                    }
                    .font(VistaTypography.labelSm)
                    .foregroundStyle(palette.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(palette.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                    .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.accent.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(store.isSyncingPeers)
            }
        }
    }

    private func peerRow(peer: SyncPeerConfig, status: SyncedPeerStatus?) -> some View {
        let dotColor: Color = {
            if status?.lastError != nil { return palette.danger }
            if status?.lastSyncAt != nil { return palette.signal }
            return palette.mute
        }()
        let subtitle: String = {
            if let err = status?.lastError { return err }
            if let lastSync = status?.lastSyncAt {
                let rel = RelativeDateTimeFormatter()
                rel.unitsStyle = .abbreviated
                return "Synced \(rel.localizedString(for: lastSync, relativeTo: Date()))"
            }
            return peer.endpoint
        }()
        return HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(peer.name.isEmpty ? peer.host : peer.name)
                    .font(VistaTypography.labelSm)
                    .foregroundStyle(palette.ink)
                Text(subtitle)
                    .font(VistaTypography.labelMicro)
                    .foregroundStyle(status?.lastError != nil ? palette.danger : palette.mute)
                    .lineLimit(1)
            }
            Spacer()
            Button(action: {
                store.removePeer(peer, prefs: prefs)
            }) {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.mute)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
        .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
    }

    private var manualAddForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                TextField("Name (e.g. Mac mini)", text: $form.peerNameDraft)
                    .textFieldStyle(.plain)
                    .font(VistaTypography.labelSm)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                    .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))

                TextField("Port", text: $form.peerPortDraft)
                    .textFieldStyle(.plain)
                    .font(VistaTypography.monoMetric)
                    .frame(width: 56)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                    .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
            }

            HStack(spacing: 6) {
                TextField("Tailscale IP or hostname", text: $form.peerHostDraft)
                    .textFieldStyle(.plain)
                    .font(VistaTypography.monoMetric)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                    .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))

                Button("Add") {
                    let host = form.peerHostDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !host.isEmpty else { return }
                    let port = Int(form.peerPortDraft) ?? SyncPeerConfig.defaultPort
                    let name = form.peerNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    let newPeer = SyncPeerConfig(
                        name: name.isEmpty ? host : name,
                        host: host,
                        port: port,
                        authToken: form.peerTokenDraft
                    )
                    prefs.syncPeers.append(newPeer)
                    form.peerNameDraft = ""
                    form.peerHostDraft = ""
                    form.peerTokenDraft = ""
                    form.showAddManual = false
                    store.syncNow(peers: prefs.syncPeers, includeRemote: prefs.deviceScope == .allMacs)
                }
                .font(VistaTypography.labelSm)
                .foregroundStyle(palette.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                .buttonStyle(.plain)
            }

            SecureField("Optional bearer token", text: $form.peerTokenDraft)
                .textFieldStyle(.plain)
                .font(VistaTypography.monoMetric)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
                .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
        }
        .padding(8)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: VistaRadius.sm))
        .overlay(RoundedRectangle(cornerRadius: VistaRadius.sm).stroke(palette.border, lineWidth: 1))
    }
}
