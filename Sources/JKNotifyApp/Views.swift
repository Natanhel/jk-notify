import SwiftUI
#if SPM_MODULE
import JKNotifyCore
#endif

// MARK: - Design tokens (1:1 with the design board mockup)

extension View {
    /// Show the pointing-hand cursor on hover (SwiftUI buttons don't on macOS).
    /// Uses `onContinuousHover` + `set()` rather than `push()/pop()`, which imbalances
    /// and leaves the cursor stuck when a hovered view disappears (e.g. a row collapsing).
    func pointerCursor() -> some View {
        onContinuousHover { phase in
            switch phase {
            case .active: NSCursor.pointingHand.set()
            case .ended: NSCursor.arrow.set()
            }
        }
    }
}

extension Color {
    init(hex: UInt, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: opacity)
    }
}

enum Theme {
    static let panelTop = Color(hex: 0x282931)
    static let panelBottom = Color(hex: 0x16171C)
    static let menuTop = Color(hex: 0x2A2B33)
    static let menuBottom = Color(hex: 0x1A1B20)
    static let text = Color(hex: 0xECEDF1)
    static let text2 = Color(hex: 0x9A9CA6)
    static let text3 = Color(hex: 0x6A6C76)
    static let hair = Color.white.opacity(0.08)
    static let hair2 = Color.white.opacity(0.05)
    static let signal = Color(hex: 0x7D8CFF)
    static let signalDim = Color(hex: 0x7D8CFF, opacity: 0.16)
    static let signalLine = Color(hex: 0x7D8CFF, opacity: 0.5)
    static let fieldBg = Color.white.opacity(0.06)
    static let barTrack = Color.white.opacity(0.10)

    static let queued = Color(hex: 0x98989D)
    static let running = Color(hex: 0x0A84FF)
    static let success = Color(hex: 0x30D158)
    static let fail = Color(hex: 0xFF453A)
    static let unstable = Color(hex: 0xFFD60A)
    static let error = Color(hex: 0xFF9F0A)

    static let panelGradient = LinearGradient(colors: [panelTop, panelBottom], startPoint: .top, endPoint: .bottom)
    static let menuGradient = LinearGradient(colors: [menuTop, menuBottom], startPoint: .top, endPoint: .bottom)
}

extension Font {
    static let jkName = Font.system(size: 15, weight: .semibold)
    static let jkMeta = Font.system(size: 12)
    static let jkMono = Font.system(size: 11, design: .monospaced)
    static let jkMonoSmall = Font.system(size: 10, design: .monospaced)
    static let jkTitle = Font.system(size: 13, weight: .semibold)
}

// MARK: - State → shape + color (shape carries state, never color alone)

extension RowVM {
    var iconKind: JKIconKind {
        if isLoading { return .run }
        if errorMessage != nil { return .err }
        switch status {
        case .queued, .unknown: return .queue
        case .running: return .run
        case .finished:
            switch result {
            case .success, .none: return .ok
            case .failure, .aborted: return .fail
            case .unstable: return .warn
            case .notBuilt: return .queue
            }
        }
    }

    var tint: Color {
        if isLoading { return Theme.running }
        if errorMessage != nil { return Theme.error }
        switch status {
        case .queued: return Theme.queued
        case .running: return Theme.running
        case .unknown: return Theme.text3
        case .finished:
            switch result {
            case .success: return Theme.success
            case .failure, .aborted: return Theme.fail
            case .unstable: return Theme.unstable
            case .notBuilt, nil: return Theme.text2
            }
        }
    }

    /// Bad states get the left accent bar, matching the mockup.
    var isBad: Bool {
        if errorMessage != nil { return true }
        guard status == .finished else { return false }
        return result != nil && result?.isGood == false
    }

    var buildLabel: String { buildNumber.map { "#\($0)" } ?? "—" }

    /// Right-aligned status/result chip on line 2.
    var trailing: String {
        if isLoading { return "" }
        if errorMessage != nil { return "" }
        switch status {
        case .finished: return detail
        case .running: return timing ?? progress.map { "\(Int($0 * 100))%" } ?? "running"
        case .queued: return "queued"
        case .unknown: return "—"
        }
    }

    /// Optional third line (step / error / wait text).
    var step: String? {
        if isLoading { return "Loading…" }
        if let errorMessage { return errorMessage }
        switch status {
        case .running: return detail        // "~48s left" / "running longer than usual" / "Running…"
        case .queued: return "Waiting for an executor"
        default: return nil
        }
    }

    var barFraction: Double {
        switch status {
        case .finished: return 1
        case .running: return progress ?? 0.08
        case .queued, .unknown: return 0
        }
    }
}

// MARK: - Reusable bits

/// Thin 3pt progress bar matching the mockup.
struct ProgressBar: View {
    var fraction: Double
    var color: Color
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.barTrack)
                Capsule().fill(color)
                    .frame(width: max(0, min(1, fraction)) * geo.size.width)
            }
        }
        .frame(height: 3)
    }
}

// MARK: - The floating "Always On" panel

/// Reports the natural height of the panel's scrollable content so the window can
/// size itself to the number of jobs.
struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct PanelView: View {
    @EnvironmentObject var model: AppModel

    private let titleBarHeight: CGFloat = 31   // title (30) + hairline (1)
    private let bannerHeight: CGFloat = 30
    private let filterBannerHeight: CGFloat = 22
    private let emptyHeight: CGFloat = 150
    private let filteredEmptyHeight: CGFloat = 124
    private let cascadeHeight: CGFloat = 58     // the minimized worst-state strip
    @State private var measuredRowsHeight: CGFloat = 0
    @State private var minimized = false

    var body: some View {
        ZStack {
            Theme.panelGradient
            VStack(spacing: 0) {
                titleBar
                Rectangle().fill(Theme.hair).frame(height: 1)
                if minimized {
                    minimizedStrip
                } else {
                if let error = model.globalError { banner(error) }
                if model.ranByMeOnly { filterBanner }
                if model.rows.isEmpty {
                    emptyState
                } else if model.displayedRows.isEmpty {
                    filteredEmptyState
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(model.displayedRows) { row in
                                JobRowView(row: row, isExpanded: model.expandedRowID == row.id) {
                                    model.expandedRowID = (model.expandedRowID == row.id) ? nil : row.id
                                }
                                if model.expandedRowID == row.id { RowDetailView(row: row) }
                                Rectangle().fill(Theme.hair2).frame(height: 1)
                            }
                        }
                        .background(GeometryReader { geo in
                            Color.clear.preference(key: ContentHeightKey.self, value: geo.size.height)
                        })
                    }
                }
                }
            }
        }
        .ignoresSafeArea()
        .frame(minWidth: 280, minHeight: 28)
        .preferredColorScheme(.dark)
        .onHover { model.panelHoverChanged($0) }
        .onPreferenceChange(ContentHeightKey.self) { measuredRowsHeight = $0; applyHeight() }
        .onChange(of: model.ranByMeOnly) { _, _ in applyHeight() }
        .onChange(of: model.globalError) { _, _ in applyHeight() }
        .onChange(of: model.rows.count) { _, _ in applyHeight() }
        .onChange(of: minimized) { _, _ in applyHeight() }
        .sheet(isPresented: $model.showAddSheet) { AddWatchView().environmentObject(model) }
        .sheet(isPresented: $model.showSettings) { SettingsView().environmentObject(model) }
        .onAppear {
            let env = ProcessInfo.processInfo.environment
            if env["JKNOTIFY_OPEN_ADD"] == "1" { model.showAddSheet = true }
            if env["JKNOTIFY_OPEN_SETTINGS"] == "1" { model.showSettings = true }
            if env["JKNOTIFY_FILTER"] == "1" { model.ranByMeOnly = true }
            if env["JKNOTIFY_MINIMIZED"] == "1" { minimized = true }
        }
    }

    /// Recompute the window height for the current content state.
    private func applyHeight() {
        // Minimized: the panel is just the title bar + the compact worst-state strip.
        if minimized {
            model.panel?.updateContentHeight(titleBarHeight + cascadeHeight)
            return
        }
        let content: CGFloat
        if model.rows.isEmpty { content = emptyHeight }
        else if model.displayedRows.isEmpty { content = filteredEmptyHeight }
        else { content = measuredRowsHeight }
        let total = titleBarHeight
            + (model.globalError != nil ? bannerHeight : 0)
            + (model.ranByMeOnly ? filterBannerHeight : 0)
            + content
        model.panel?.updateContentHeight(total)
    }

    private var filterBanner: some View {
        HStack(spacing: 6) {
            JKIcon(kind: .personFill, size: 12, color: Theme.signal)
            Text("Ran by me · showing \(model.ranByMeCount) of \(model.totalCount)")
                .font(.jkMonoSmall).foregroundStyle(Theme.signal)
            Spacer()
        }
        .padding(.horizontal, 13).frame(height: filterBannerHeight)
        .background(Theme.signal.opacity(0.08))
        .contentShape(Rectangle())
        .onTapGesture { model.ranByMeOnly = false }
        .pointerCursor()
        .help("Clear filter")
    }

    private var filteredEmptyState: some View {
        VStack(spacing: 6) {
            Spacer()
            JKIcon(kind: .person, size: 26, color: Theme.text3)
            Text("None run by you").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
            Text("You're watching \(model.totalCount) job\(model.totalCount == 1 ? "" : "s"), but none of their latest runs were triggered by your account.")
                .font(.jkMonoSmall).foregroundStyle(Theme.text2)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
            Button("Show all jobs") { model.ranByMeOnly = false }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.signal).pointerCursor()
            Spacer()
        }
        .frame(maxWidth: .infinity).frame(height: filteredEmptyHeight)
    }

    /// The minimized view: the design's "menu-bar · worst-state cascade" as a live status
    /// strip — four tiles (idle/passed · running · failed · can't-reach) with current counts.
    private var minimizedStrip: some View {
        let aggregate = model.aggregate
        return HStack(spacing: 0) {
            mbTile(.check, active: aggregate.succeeded > 0, activeColor: Theme.success,
                   caption: aggregate.total == 0 ? "idle" : "\(aggregate.succeeded) passed")
            mbDivider
            mbTile(.run, active: aggregate.running > 0, activeColor: Theme.running,
                   caption: "\(aggregate.running) running", spinning: aggregate.running > 0)
            mbDivider
            mbTile(.fail, active: aggregate.failed > 0, activeColor: Theme.fail,
                   caption: "\(aggregate.failed) failed", badge: aggregate.failed)
            mbDivider
            mbTile(.err, active: aggregate.errored > 0, activeColor: Theme.error,
                   caption: aggregate.errored > 0 ? "\(aggregate.errored) unreachable" : "can't reach")
        }
        .frame(height: cascadeHeight)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeInOut(duration: 0.15)) { minimized = false } }
        .help("Click to show the full list")
    }

    private var mbDivider: some View {
        Rectangle().fill(Theme.hair2).frame(width: 1, height: 32)
    }

    private func mbTile(_ kind: JKIconKind, active: Bool, activeColor: Color,
                        caption: String, spinning: Bool = false, badge: Int = 0) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                JKIcon(kind: kind, size: 18, color: active ? activeColor : Theme.text3,
                       spinning: spinning && active)
                    .frame(width: 18, height: 18)
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .frame(minWidth: 13, minHeight: 13)
                        .background(Theme.fail, in: Capsule())
                        .offset(x: 7, y: -5)
                }
            }
            Text(caption)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(active ? Theme.text2 : Theme.text3)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
    }

    private var titleBar: some View {
        HStack(spacing: 9) {
            JKIcon(kind: .bell, size: 14, color: Theme.signal)
            Text("jk-notify").font(.jkTitle).foregroundStyle(Theme.text)
            Spacer()
            titleButton(model.ranByMeOnly ? .personFill : .person, on: model.ranByMeOnly) { model.ranByMeOnly.toggle() }
                .help("Show only jobs you ran")
            titleButton(.plus, on: false) { model.showAddSheet = true }
                .help("Add a job")
            minimizeButton
            titleButton(.pin, on: model.alwaysOn) { model.alwaysOn.toggle() }
                .help("Always on top")
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(Color.white.opacity(0.02))
    }

    /// Collapses the panel to the compact worst-state strip (and back). A disclosure
    /// chevron: points up to minimize, down to expand.
    private var minimizeButton: some View {
        Button { withAnimation(.easeInOut(duration: 0.15)) { minimized.toggle() } } label: {
            JKIcon(kind: .chevron, size: 14, color: minimized ? Theme.signal : Theme.text2)
                .rotationEffect(.degrees(minimized ? 90 : -90))
                .frame(width: 20, height: 20)
                .background(minimized ? Theme.signalDim : Color.clear, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain).pointerCursor()
        .help(minimized ? "Show the full list" : "Minimize to status strip")
    }

    private func titleButton(_ kind: JKIconKind, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            JKIcon(kind: kind, size: 14, color: on ? Theme.signal : Theme.text2)
                .frame(width: 20, height: 20)
                .background(on ? Theme.signalDim : Color.clear, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain).pointerCursor()
    }

    private func banner(_ text: String) -> some View {
        HStack(spacing: 6) {
            JKIcon(kind: .err, size: 14, color: Theme.error)
            Text(text).font(.jkMono).foregroundStyle(Theme.text2)
            Spacer()
        }
        .padding(.horizontal, 13).padding(.vertical, 6)
        .background(Theme.error.opacity(0.10))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            JKIcon(kind: .slash, size: 30, color: Theme.text3)
            Text("No jobs yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
            Text("Add a job to start watching.").font(.jkMono).foregroundStyle(Theme.text2)
            Button("Add a job") { model.showAddSheet = true }
                .buttonStyle(.plain)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Theme.signalDim, in: RoundedRectangle(cornerRadius: 7))
                .foregroundStyle(Theme.signal)
                .pointerCursor()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One watched-job row (≈56pt), 1:1 with the mockup. Click anywhere on it to
/// expand the detail/log drilldown.
struct JobRowView: View {
    @EnvironmentObject var model: AppModel
    let row: RowVM
    var isExpanded: Bool
    var onToggle: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            JKIcon(kind: .chevron, size: 9, color: Theme.text3)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .frame(width: 10).padding(.top, 5)
            JKIcon(kind: row.iconKind, size: 17, color: row.tint, spinning: row.status == .running || row.isLoading)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(row.label).font(.jkName).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer(minLength: 4)
                    if row.url != nil {
                        Button { model.openInBrowser(row.url) } label: {
                            JKIcon(kind: .link, size: 13, color: Theme.text3)
                        }
                        .buttonStyle(.plain).pointerCursor().help("Open in Jenkins")
                    }
                    Button { model.removeWatch(id: row.id) } label: {
                        JKIcon(kind: .close, size: 13, color: Theme.text3)
                    }
                    .buttonStyle(.plain).pointerCursor().help("Stop watching this job")
                }
                HStack(spacing: 8) {
                    (Text(row.contextName ?? "—").foregroundColor(Theme.text3)
                     + Text(" · \(row.buildLabel)").foregroundColor(Theme.text2))
                        .font(.jkMeta).lineLimit(1)
                    Spacer(minLength: 6)
                    if !row.trailing.isEmpty {
                        Text(row.trailing).font(.jkMono)
                            .foregroundStyle(row.status == .finished ? row.tint : Theme.text2)
                            .lineLimit(1)
                    }
                }
                ProgressBar(fraction: row.barFraction, color: row.tint).padding(.top, 6)
                if let step = row.step {
                    Text(step).font(.jkMono)
                        .foregroundStyle(row.errorMessage != nil ? Theme.error : Theme.text2)
                        .lineLimit(1).padding(.top, 4)
                }
            }
        }
        .padding(.horizontal, 13).padding(.top, 9).padding(.bottom, 11)
        .overlay(alignment: .leading) {
            if row.isBad { Rectangle().fill(row.tint).frame(width: 3) }
        }
        .background(isExpanded ? Color.white.opacity(0.03) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { onToggle() }
        .pointerCursor()
        .contextMenu {
            Button(isExpanded ? "Hide details" : "Show details") { onToggle() }
            if row.url != nil { Button("Open in Jenkins") { model.openInBrowser(row.url) } }
            Button("Stop watching", role: .destructive) { model.removeWatch(id: row.id) }
        }
    }
}

/// Expanded drilldown for a watched job: the console-log tail (Plate 03). Loads in the
/// background, shows the last 10 lines by default with a "Show all" toggle, and keeps
/// the latest output in view (scrolled to the bottom).
struct RowDetailView: View {
    @EnvironmentObject var model: AppModel
    let row: RowVM
    @State private var lines: [String] = []
    @State private var loading = true
    @State private var showAll = false

    private let bottomAnchor = "log-bottom"
    private var visibleLines: [String] { showAll ? lines : Array(lines.suffix(10)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(headerText).font(.jkMonoSmall).foregroundStyle(Theme.text3)
                Spacer()
                if lines.count > 10 {
                    Button(showAll ? "Show last 10" : "Show all") { showAll.toggle() }
                        .buttonStyle(.plain).font(.jkMonoSmall).foregroundStyle(Theme.signal).pointerCursor()
                }
                if row.url != nil {
                    Button { model.openInBrowser(row.url) } label: {
                        JKIcon(kind: .link, size: 13, color: Theme.text3)
                    }
                    .buttonStyle(.plain).pointerCursor()
                    .help(row.buildNumber.map { "Open #\($0) in Jenkins" } ?? "Open in Jenkins")
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(loading ? "Loading log…" : visibleLines.joined(separator: "\n"))
                            .font(.jkMono).foregroundStyle(Color(hex: 0xC9CCD6))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(11)
                        Color.clear.frame(height: 1).id(bottomAnchor)
                    }
                }
                .frame(maxHeight: showAll ? 320 : 150)
                .background(Color(hex: 0x0A0B0E))
                .onChange(of: lines) { _, _ in scrollToBottom(proxy) }
                .onChange(of: showAll) { _, _ in scrollToBottom(proxy) }
            }
        }
        .padding(.horizontal, 13).padding(.bottom, 11)
        .task(id: row.id) {
            loading = true
            let raw = await model.fetchLog(jobPath: row.jobPath, build: row.buildNumber, context: row.contextName)
            lines = raw.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            loading = false
        }
    }

    private var headerText: String {
        if loading { return "Loading log…" }
        if lines.count <= 10 { return "Console · \(lines.count) line\(lines.count == 1 ? "" : "s")" }
        return showAll ? "Console · all \(lines.count) lines" : "Console · last 10 of \(lines.count)"
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(bottomAnchor, anchor: .bottom) }
        }
    }
}

// MARK: - Menu-bar dropdown

struct MenuView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            Theme.menuGradient.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                summaryHeader
                toggleRow
                divider
                if model.rows.isEmpty {
                    Text("No jobs yet").font(.system(size: 13)).foregroundStyle(Theme.text2)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                } else {
                    ForEach(model.rows.prefix(6)) { row in menuItem(row) }
                    if model.rows.count > 6 {
                        Text("Show all \(model.rows.count) in panel").font(.system(size: 12))
                            .foregroundStyle(Theme.signal)
                            .padding(.horizontal, 14).padding(.vertical, 2)
                            .onTapGesture { model.panel?.show() }
                            .pointerCursor()
                    }
                }
                divider
                action("Add job…", key: "⌘N") { model.panel?.show(); model.showAddSheet = true }
                action("Settings…", key: "⌘,") { model.panel?.show(); model.showSettings = true }
                action("Open panel", key: "") { model.panel?.show() }
                divider
                action("Quit jk-notify", key: "⌘Q", destructive: true) { NSApplication.shared.terminate(nil) }
            }
            .padding(.vertical, 8)
        }
        .frame(width: 300)
        .preferredColorScheme(.dark)
    }

    private var summaryHeader: some View {
        let a = model.aggregate
        return HStack(spacing: 9) {
            Circle().fill(summaryColor(a)).frame(width: 10, height: 10)
                .shadow(color: summaryColor(a).opacity(0.5), radius: 3)
            Text(summaryText(a)).font(.jkTitle).foregroundStyle(Theme.text)
            Spacer()
        }
        .padding(.horizontal, 14).frame(height: 36)
    }

    private var toggleRow: some View {
        HStack {
            Text("Always On").font(.system(size: 13)).foregroundStyle(Theme.text)
            Spacer()
            Toggle("", isOn: $model.alwaysOn).labelsHidden().toggleStyle(.switch).tint(Theme.signal)
        }
        .padding(.horizontal, 14).frame(height: 28)
    }

    private func menuItem(_ row: RowVM) -> some View {
        HStack(spacing: 10) {
            JKIcon(kind: row.iconKind, size: 13, color: row.tint).frame(width: 14)
            Text(row.label).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
            Spacer(minLength: 6)
            Text(row.errorMessage != nil ? "can’t reach" : row.trailing)
                .font(.jkMono).foregroundStyle(Theme.text3).lineLimit(1)
        }
        .padding(.horizontal, 14).frame(height: 26)
        .contentShape(Rectangle())
        .onTapGesture { model.panel?.show() }
        .pointerCursor()
    }

    private func action(_ title: String, key: String, destructive: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack {
                Text(title).font(.system(size: 13)).foregroundStyle(destructive ? Theme.fail : Theme.text2)
                Spacer()
                if !key.isEmpty { Text(key).font(.jkMono).foregroundStyle(Theme.text3) }
            }
            .padding(.horizontal, 14).frame(height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain).pointerCursor()
    }

    private var divider: some View {
        Rectangle().fill(Theme.hair).frame(height: 1).padding(.vertical, 6)
    }

    private func summaryText(_ a: AppModel.Aggregate) -> String {
        if a.total == 0 { return "No jobs watched" }
        var parts: [String] = []
        if a.running > 0 { parts.append("\(a.running) running") }
        if a.failed > 0 { parts.append("\(a.failed) failed") }
        if a.errored > 0 { parts.append("\(a.errored) error") }
        if parts.isEmpty { parts.append("\(a.succeeded) done") }
        return parts.joined(separator: " · ")
    }

    private func summaryColor(_ a: AppModel.Aggregate) -> Color {
        if a.errored > 0 { return Theme.error }
        if a.failed > 0 { return Theme.fail }
        if a.running > 0 { return Theme.running }
        return Theme.success
    }
}

// MARK: - Add a job (live search), 1:1 with Plate 04

struct AddWatchView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var searchFocused: Bool
    @State private var query = ""
    @State private var contextChoice = ""   // "" = active cluster
    @State private var highlighted = 0

    private var contextOrNil: String? { contextChoice.isEmpty ? nil : contextChoice }

    var body: some View {
        ZStack {
            Theme.panelGradient.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                header
                Rectangle().fill(Theme.hair).frame(height: 1)
                VStack(alignment: .leading, spacing: 0) {
                    fieldLabel("Cluster")
                    clusterPopup.padding(.bottom, 13)
                    fieldLabel("Find a job")
                    searchBox.padding(.bottom, model.indexing ? 4 : 10)
                    if model.indexing {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small).scaleEffect(0.7)
                            Text("Indexing all jobs… showing partial results")
                                .font(.jkMonoSmall).foregroundStyle(Theme.text3)
                        }
                        .padding(.bottom, 8)
                    }
                    resultsArea
                    hint.padding(.top, 12)
                    HStack {
                        Spacer()
                        Button("Done") { dismiss() }.buttonStyle(.plain)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Theme.fieldBg, in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle(Theme.text)
                            .pointerCursor()
                    }
                    .padding(.top, 12)
                }
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 14)
            }
        }
        .frame(width: 320)
        .preferredColorScheme(.dark)
        .task {
            let env = ProcessInfo.processInfo.environment
            if let c = env["JKNOTIFY_CLUSTER"] { contextChoice = c }
            await model.beginSearchSession(context: contextOrNil)
            searchFocused = true
            if let p = env["JKNOTIFY_PREFILL"] {
                query = p; model.updateSearch(query: p, context: contextOrNil)
            }
        }
        .onDisappear { model.endSearchSession() }
        .onChange(of: model.searchResults) { highlighted = 0 }
    }

    private var header: some View {
        HStack(spacing: 8) {
            JKIcon(kind: .plus, size: 15, color: Theme.signal)
            Text("Add a job to watch").font(.jkTitle).foregroundStyle(Theme.text)
            Spacer()
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text.uppercased()).font(.jkMonoSmall).tracking(1.4).foregroundStyle(Theme.text3)
            .padding(.bottom, 6)
    }

    private var clusterPopup: some View {
        Menu {
            Button("Active (\(model.activeContextName ?? "—"))") { setContext("") }
            ForEach(model.contexts) { ctx in Button(ctx.name) { setContext(ctx.name) } }
        } label: {
            HStack {
                Text(contextChoice.isEmpty ? "Active (\(model.activeContextName ?? "—"))" : contextChoice)
                    .font(.system(size: 13)).foregroundStyle(Theme.text)
                Spacer()
                JKIcon(kind: .chevron, size: 11, color: Theme.text3).rotationEffect(.degrees(90))
            }
            .padding(.horizontal, 11).frame(height: 30)
            .background(Theme.fieldBg, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.hair, lineWidth: 1))
        }
        .buttonStyle(.plain).menuStyle(.borderlessButton).menuIndicator(.hidden).pointerCursor()
    }

    private var searchBox: some View {
        HStack(spacing: 8) {
            JKIcon(kind: .search, size: 14, color: Theme.text3)
            TextField("Type a job name…", text: $query)
                .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.text)
                .focused($searchFocused)
                .onChange(of: query) { model.updateSearch(query: query, context: contextOrNil) }
                .onSubmit { commit() }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .onKeyPress(.escape) { handleEscape(); return .handled }
            if model.searchBusy { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, 11).frame(height: 32)
        .background(Theme.fieldBg, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(searchFocused ? Theme.signalLine : Theme.hair, lineWidth: 1))
        .background(
            RoundedRectangle(cornerRadius: 7).fill(searchFocused ? Theme.signalDim : .clear).blur(radius: 4)
        )
    }

    @ViewBuilder private var resultsArea: some View {
        if let error = model.searchError {
            HStack(spacing: 7) {
                JKIcon(kind: .err, size: 14, color: Theme.error)
                Text(error).font(.system(size: 12)).foregroundStyle(Theme.text2)
                Button("Retry") { Task { await model.beginSearchSession(context: contextOrNil) } }
                    .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.signal).pointerCursor()
                Spacer()
            }
            .frame(minHeight: 44)
        } else if query.trimmingCharacters(in: .whitespaces).count < 2 {
            Text(model.searchBusy ? "Loading jobs…" : "Type at least 2 characters")
                .font(.jkMono).foregroundStyle(Theme.text3).frame(minHeight: 44, alignment: .leading)
        } else if model.searchBusy && model.searchResults.isEmpty {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Searching…").font(.jkMono).foregroundStyle(Theme.text3)
                Spacer()
            }
            .frame(minHeight: 44)
        } else if model.searchResults.isEmpty {
            Text("No jobs match “\(query)”").font(.system(size: 12)).foregroundStyle(Theme.text2)
                .frame(minHeight: 44, alignment: .leading)
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.searchResults.enumerated()), id: \.element.id) { index, job in
                        resultRow(job, index: index)
                        if index < model.searchResults.count - 1 {
                            Rectangle().fill(Theme.hair2).frame(height: 1)
                        }
                    }
                }
            }
            // Give the ScrollView a definite height (it has no intrinsic size, so in the
            // auto-sizing sheet it would otherwise collapse to 0 and hide the rows).
            .frame(height: min(CGFloat(model.searchResults.count) * 45, 270))
        }
    }

    private func resultRow(_ job: JobRef, index: Int) -> some View {
        let (kind, color) = jobIndicator(job)
        return HStack(spacing: 9) {
            if job.isFolder {
                JKIcon(kind: .folder, size: 13, color: Theme.text3).frame(width: 14)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(job.name).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
                if let folder = folderPath(job) {
                    Text(folder).font(.jkMonoSmall).foregroundStyle(Theme.text3)
                        .lineLimit(1).truncationMode(.head)
                }
            }
            Spacer(minLength: 6)
            if job.isFolder {
                JKIcon(kind: .chevron, size: 11, color: Theme.text3)
            } else {
                JKIcon(kind: kind, size: 13, color: color)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .frame(minHeight: 38)
        .background(index == highlighted ? Theme.signalDim : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onHover { if $0 { highlighted = index } }
        .onTapGesture { select(job) }
        .pointerCursor()
    }

    private var hint: some View {
        Text("Searches jobs on \(contextChoice.isEmpty ? (model.activeContextName ?? "the active cluster") : contextChoice) via jk. Type a path like team/app to drill into folders.")
            .font(.jkMonoSmall).foregroundStyle(Theme.text3).lineLimit(2).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: actions

    private func setContext(_ value: String) {
        contextChoice = value
        query = ""; highlighted = 0
        Task { await model.beginSearchSession(context: contextOrNil) }
    }

    private func move(_ delta: Int) {
        guard !model.searchResults.isEmpty else { return }
        let count = model.searchResults.count
        highlighted = (highlighted + delta + count) % count
    }

    private func commit() {
        // Only add a job that actually exists in the results — never add the raw typed
        // text (that would create a "false" job that was never found).
        guard model.searchResults.indices.contains(highlighted) else { return }
        select(model.searchResults[highlighted])
    }

    /// A folder result drills in (lists its children); a job result is added.
    private func select(_ job: JobRef) {
        if job.isFolder { drillInto(job) } else { add(job) }
    }

    private func drillInto(_ job: JobRef) {
        query = job.path + "/"
        highlighted = 0
        model.updateSearch(query: query, context: contextOrNil)
        searchFocused = true
    }

    private func add(_ job: JobRef) {
        model.addWatch(jobPath: job.path, context: contextOrNil)
        dismiss()
    }

    private func handleEscape() {
        if !query.isEmpty { query = ""; model.updateSearch(query: "", context: contextOrNil) }
        else { dismiss() }
    }

    private func folderPath(_ job: JobRef) -> String? {
        guard let slash = job.path.lastIndex(of: "/") else { return nil }
        return String(job.path[..<slash])
    }

    private func jobIndicator(_ job: JobRef) -> (JKIconKind, Color) {
        let color = (job.colorHint ?? "").lowercased()
        if color.contains("anime") { return (.run, Theme.running) }
        switch color {
        case "blue", "green": return (.ok, Theme.success)
        case "red": return (.fail, Theme.fail)
        case "yellow": return (.warn, Theme.unstable)
        case "aborted", "grey", "gray", "disabled", "notbuilt", "not_built":
            return (.queue, Theme.text3)
        case "":
            return (job.isFolder ? .folder : .queue, Theme.text3)
        default:
            return (.queue, Theme.text3)
        }
    }
}

// MARK: - Settings

/// Simple settings sheet. Binds directly to `model.settings`, which persists + applies
/// each change (opacity is live, poll interval / sound / notify on next use).
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.panelGradient
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    JKIcon(kind: .gear, size: 15, color: Theme.signal)
                    Text("Settings").font(.jkTitle).foregroundStyle(Theme.text)
                    Spacer()
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                Rectangle().fill(Theme.hair).frame(height: 1)

                VStack(alignment: .leading, spacing: 14) {
                    settingRow("Opacity") {
                        Slider(value: $model.settings.opacity, in: Settings.minOpacity...Settings.maxOpacity)
                            .frame(width: 150).tint(Theme.signal)
                        Text("\(Int(model.settings.opacity * 100))%")
                            .font(.jkMono).foregroundStyle(Theme.text2).frame(width: 38, alignment: .trailing)
                    }
                    toggle("Fully opaque while hovering", $model.settings.opaqueOnHover)
                    settingRow("Refresh every") {
                        Picker("", selection: $model.settings.pollIntervalSeconds) {
                            ForEach(Settings.pollIntervalChoices, id: \.self) { Text("\($0)s").tag($0) }
                        }
                        .labelsHidden().frame(width: 80).tint(Theme.signal)
                    }
                    Divider().overlay(Theme.hair)
                    toggle("Play sound when a job finishes", $model.settings.soundEnabled)
                    settingRow("Ting sound") {
                        Picker("", selection: $model.settings.soundName) {
                            ForEach(model.availableSounds, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden().frame(width: 130).tint(Theme.signal)
                        .disabled(!model.settings.soundEnabled)
                        Button { model.previewSound(model.settings.soundName) } label: {
                            JKIcon(kind: .bell, size: 13, color: Theme.signal)
                        }
                        .buttonStyle(.plain).pointerCursor().help("Preview")
                    }
                    .onChange(of: model.settings.soundName) { _, name in model.previewSound(name) }
                    toggle("Only notify on failures", $model.settings.notifyOnlyFailures)

                    Divider().overlay(Theme.hair)
                    toggle("Float above other windows at launch", $model.settings.alwaysOnByDefault)
                    toggle("Open at login", Binding(
                        get: { model.launchAtLoginEnabled },
                        set: { model.setLaunchAtLogin($0) }
                    ))
                    if model.launchAtLoginNeedsApproval {
                        Text("Approve jk-notify in System Settings › Login Items.")
                            .font(.jkMonoSmall).foregroundStyle(Theme.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack {
                        Spacer()
                        Button("Done") { dismiss() }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Theme.fieldBg, in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle(Theme.text).pointerCursor()
                    }
                    .padding(.top, 4)
                }
                .padding(16)
            }
        }
        .frame(width: 330)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onAppear { model.refreshLoginItemStatus() }
    }

    private func settingRow<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack {
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.text)
            Spacer()
            content()
        }
    }

    private func toggle(_ label: String, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.text)
        }
        .toggleStyle(.switch).tint(Theme.signal)
    }
}
