import AppKit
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
            MainActor.assumeIsolated {
                renderShot(to: outPath)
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
    static func renderShot(to path: String) {
        let store = VistaStore()
        let now = Date()
        store.quota = QuotaSnapshot(
            groups: [
                QuotaGroup(name: "Gemini Models", buckets: [
                    QuotaBucket(id: "gemini-5h", name: "Five Hour Limit", window: "5h", remainingFraction: 0.92, resetTime: now.addingTimeInterval(3 * 3600 + 31 * 60)),
                    QuotaBucket(id: "gemini-weekly", name: "Weekly Limit", window: "weekly", remainingFraction: 0.91, resetTime: now.addingTimeInterval(5 * 86400 + 9 * 3600))
                ]),
                QuotaGroup(name: "Claude and GPT models", buckets: [
                    QuotaBucket(id: "3p-5h", name: "Five Hour Limit", window: "5h", remainingFraction: 1.0),
                    QuotaBucket(id: "3p-weekly", name: "Weekly Limit", window: "weekly", remainingFraction: 1.0)
                ])
            ],
            fetchedAt: now
        )
        store.tokens = TokenSummary(
            today: TokenCounts(input: 7_200_000, cacheRead: 2_800_000, output: 512_906, thinking: 0, turns: 42),
            last7Days: TokenCounts(input: 98_400_000, cacheRead: 51_200_000, output: 7_008_383, thinking: 0, turns: 480),
            allTime: TokenCounts(input: 310_000_000, cacheRead: 155_000_000, output: 22_318_478, thinking: 0, turns: 1620),
            byModelToday: [],
            byModel7Days: [],
            byModelAllTime: [],
            daily7Days: [],
            recentSessions: [],
            scannedFiles: 71,
            skippedMalformedLines: 0,
            scanDurationMs: 112.4,
            scannedAt: now
        )

        let view = PopoverRootView(store: store)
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item

        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            updateStatusButton()
        }

        let pop = NSPopover()
        pop.contentSize = NSSize(width: 360, height: 480)
        pop.behavior = .transient
        pop.contentViewController = NSHostingController(rootView: PopoverRootView(store: store))
        popover = pop

        store.onUpdate = { [weak self] in
            self?.updateStatusButton()
        }
        store.refreshAll()
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func updateStatusButton() {
        guard let button = statusItem?.button else { return }
        let pct = store.quota?.primaryBucket?.remainingPercent
        let pctStr = pct.map { "\($0)%" } ?? "—%"
        let tokStr = VistaFormat.compactTokens(store.tokens.today.total)
        button.title = " \(pctStr) · \(tokStr)"
        button.image = StatusBarIconRenderer.render(fraction: store.quota?.primaryBucket?.clampedFraction ?? 1.0)
        button.imagePosition = .imageLeading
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

enum StatusBarIconRenderer {
    static func render(fraction: Double) -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius: CGFloat = 6.0

            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 225, endAngle: -45, clockwise: true)
            track.lineWidth = 2.0
            track.lineCapStyle = .round
            NSColor.labelColor.withAlphaComponent(0.28).setStroke()
            track.stroke()

            let clamped = min(max(fraction, 0.0), 1.0)
            if clamped > 0.01 {
                let sweep = 270.0 * clamped
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: 225, endAngle: 225 - sweep, clockwise: true)
                arc.lineWidth = 2.2
                arc.lineCapStyle = .round
                NSColor.labelColor.setStroke()
                arc.stroke()
            }

            let dotRect = NSRect(x: center.x - 1.5, y: center.y - 1.5, width: 3, height: 3)
            NSColor.labelColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct PopoverRootView: View {
    @ObservedObject var store: VistaStore

    private let bg = Color(red: 0.043, green: 0.071, blue: 0.125)      // #0B1220
    private let panel = Color(red: 0.078, green: 0.133, blue: 0.220)   // #142238
    private let ink = Color(red: 0.910, green: 0.933, blue: 0.973)     // #E8EEF8
    private let mute = Color(red: 0.561, green: 0.639, blue: 0.749)    // #8FA3BF
    private let accent = Color(red: 0.831, green: 0.655, blue: 0.173)  // #D4A72C
    private let signal = Color(red: 0.290, green: 0.871, blue: 0.502)  // #4ADE80

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("VISTA · ANTIGRAVITY")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(1.1)
                    .foregroundStyle(ink)
                Spacer()
                Button(action: { store.refreshAll() }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }

            if let err = store.quotaError {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.red)
            }

            if let quota = store.quota {
                ForEach(quota.groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.name.uppercased())
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(mute)
                        ForEach(group.buckets) { bucket in
                            HStack {
                                Text(bucket.window == "5h" ? "5H" : "WK")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(accent)
                                    .frame(width: 24, alignment: .leading)
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(bg)
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(bucket.clampedFraction < 0.2 ? Color.red : signal)
                                            .frame(width: max(4, geo.size.width * bucket.clampedFraction))
                                    }
                                }
                                .frame(height: 8)
                                Text("\(bucket.remainingPercent)%")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(ink)
                                    .frame(width: 36, alignment: .trailing)
                                Text(VistaFormat.countdown(until: bucket.resetTime))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(mute)
                                    .frame(width: 48, alignment: .trailing)
                            }
                        }
                    }
                    .padding(10)
                    .background(panel, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(ink.opacity(0.08), lineWidth: 1))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("LOCAL TOKENS")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(mute)
                HStack {
                    metric("TODAY", VistaFormat.compactTokens(store.tokens.today.total))
                    Spacer()
                    metric("7 DAYS", VistaFormat.compactTokens(store.tokens.last7Days.total))
                    Spacer()
                    metric("ALL TIME", VistaFormat.compactTokens(store.tokens.allTime.total))
                }
            }
            .padding(10)
            .background(panel, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(ink.opacity(0.08), lineWidth: 1))

            HStack {
                Text("\(store.tokens.scannedFiles) sessions · \(String(format: "%.0f", store.tokens.scanDurationMs))ms")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(mute)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(mute)
                    .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 360)
        .background(bg)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(mute)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .foregroundStyle(ink)
        }
    }
}
