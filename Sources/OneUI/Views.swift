import SwiftUI

/// Local view state. The command line toolchain ships without the plugin
/// that `@State` needs, so views keep their state in one of these instead.
final class Box<Value>: ObservableObject {
    @Published var value: Value
    init(_ value: Value) { self.value = value }
}

/// What the sidebar has selected.
enum Filter: Hashable {
    case all, tool(Tool), archived
}

enum Layout: String {
    case list, cards, columns
}

struct ContentView: View {
    @EnvironmentObject private var store: SessionStore
    @StateObject private var filterBox = Box(Filter.all)
    @StateObject private var searchBox = Box("")
    @AppStorage("layout") private var layout = Layout.list

    private var filter: Filter { filterBox.value }
    private var tool: Tool? {
        if case .tool(let tool) = filter { return tool }
        return nil
    }
    private var search: String { searchBox.value }

    private var visible: [Session] {
        (filter == .archived ? store.archivedSessions : store.sessions).filter { session in
            guard tool == nil || session.tool == tool else { return false }
            guard !search.isEmpty else { return true }
            return [session.title, session.projectName, session.tool.name, session.host?.rawValue ?? ""]
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        NavigationSplitView {
            Sidebar(selection: $filterBox.value)
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            SessionList(sessions: visible, isSearching: !search.isEmpty, layout: layout)
                .navigationTitle(filter == .archived ? "Archived" : tool?.name ?? "All sessions")
                .navigationSubtitle(subtitle)
                .toolbar {
                    ToolbarItem {
                        Picker("View", selection: $layout) {
                            Label("List", systemImage: "list.bullet").tag(Layout.list)
                            Label("Cards", systemImage: "square.grid.2x2").tag(Layout.cards)
                            Label("Columns", systemImage: "rectangle.split.3x1").tag(Layout.columns)
                        }
                        .pickerStyle(.segmented)
                        .help("Show sessions as a list, as cards, or as one column per agent")
                    }
                }
        }
        .searchable(text: $searchBox.value, placement: .toolbar, prompt: "Search sessions")
        .frame(minWidth: 720, minHeight: 440)
        .onChange(of: store.archivedSessions.isEmpty) { _, isEmpty in
            if isEmpty, filter == .archived { filterBox.value = .all }
        }
        .alert("Couldn’t delete the session", isPresented: Binding(
            get: { store.deleteError != nil },
            set: { if !$0 { store.deleteError = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(store.deleteError ?? "")
        }
        .confirmationDialog(
            deleteTitle,
            isPresented: Binding(
                get: { store.pendingDelete != nil },
                set: { if !$0 { store.pendingDelete = nil } }),
            presenting: store.pendingDelete
        ) { session in
            if session.status.isLive {
                Button("Archive Instead") { store.archive(session) }
                Button("Cancel", role: .cancel) {}
            } else {
                Button(session.files.isEmpty ? "Remove from One UI" : "Move to Trash", role: .destructive) {
                    store.delete(session)
                }
                Button("Cancel", role: .cancel) {}
            }
        } message: { session in
            Text(deleteMessage(session))
        }
    }

    private var deleteTitle: String {
        guard let session = store.pendingDelete else { return "" }
        return session.status.isLive
            ? "“\(session.title)” is still running"
            : "Delete “\(session.title)”?"
    }

    private func deleteMessage(_ session: Session) -> String {
        let client = session.clientName
        if session.status.isLive {
            return "End the session in \(client) first, then delete it. Deleting a session that is in use could corrupt it."
        }
        if session.files.isEmpty {
            return "\(client) keeps this session inside its own database, which One UI can’t safely change. It will be removed from One UI only and stays in \(client)."
        }
        var text = "Its files will be moved to the Trash, so it is deleted from \(session.tool.name) as well as One UI. You can restore it from the Trash."
        if session.host == .claudeDesktop || session.host == .vscode {
            text += " If \(client) is open, it may keep showing the session until you restart it."
        }
        return text
    }

    private var subtitle: String {
        if filter == .archived { return "\(store.archivedSessions.count) archived" }
        let count = store.activeCount(for: tool)
        return count == 0 ? "Nothing running" : "\(count) running"
    }
}

private struct Sidebar: View {
    @EnvironmentObject private var store: SessionStore
    @Binding var selection: Filter

    var body: some View {
        List {
            Section {
                row(.all, name: "All sessions", symbol: "square.stack.3d.up", tint: .accentColor,
                    count: store.activeCount(for: nil), countHelp: "running")
            }
            Section("Tools") {
                ForEach(Tool.allCases.filter(store.hasSessions)) { tool in
                    row(.tool(tool), name: tool.name, symbol: tool.symbol, tint: tool.tint,
                        count: store.activeCount(for: tool), countHelp: "running")
                }
            }
            if !store.archivedSessions.isEmpty {
                Section {
                    row(.archived, name: "Archived", symbol: "archivebox", tint: .secondary,
                        count: store.archivedSessions.count, countHelp: "archived")
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func row(_ filter: Filter, name: String, symbol: String, tint: Color, count: Int, countHelp: String) -> some View {
        Button {
            selection = filter
        } label: {
            HStack {
                Label {
                    Text(name)
                } icon: {
                    Image(systemName: symbol).foregroundStyle(tint)
                }
                Spacer()
                if count > 0 {
                    Text("\(count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help("\(count) \(countHelp)")
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            RoundedRectangle(cornerRadius: 6)
                .fill(selection == filter ? Color.primary.opacity(0.1) : .clear)
                .padding(.horizontal, 8)
        )
    }
}

private struct SessionList: View {
    @EnvironmentObject private var store: SessionStore
    let sessions: [Session]
    let isSearching: Bool
    let layout: Layout

    var body: some View {
        let running = sessions.filter(\.status.isLive)
        let earlier = sessions.filter { !$0.status.isLive }

        if sessions.isEmpty {
            if !store.hasLoaded {
                ProgressView("Looking for sessions…")
            } else if isSearching {
                ContentUnavailableView.search
            } else {
                ContentUnavailableView(
                    "No sessions yet",
                    systemImage: "sparkles",
                    description: Text("Start a session in Claude Code, Codex, Copilot, Cursor or Kiro and it will appear here."))
            }
        } else if layout == .columns {
            // One resizable column per agent; drag the dividers to resize.
            HSplitView {
                ForEach(Tool.allCases.filter { tool in sessions.contains { $0.tool == tool } }) { tool in
                    ToolColumn(tool: tool, sessions: sessions.filter { $0.tool == tool })
                }
            }
        } else if layout == .cards {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    cardSection("Running now", running)
                    cardSection("Earlier", earlier)
                }
                .padding(20)
            }
        } else {
            List {
                if !running.isEmpty {
                    Section("Running now") {
                        ForEach(running) { SessionRow(session: $0) }
                    }
                }
                if !earlier.isEmpty {
                    Section("Earlier") {
                        ForEach(earlier) { SessionRow(session: $0) }
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    @ViewBuilder
    private func cardSection(_ title: String, _ sessions: [Session]) -> some View {
        if !sessions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 340), spacing: 12)], spacing: 12) {
                    ForEach(sessions) { SessionCard(session: $0) }
                }
            }
        }
    }
}

/// One agent's sessions, stacked in a column of the split view.
private struct ToolColumn: View {
    let tool: Tool
    let sessions: [Session]

    var body: some View {
        let running = sessions.filter(\.status.isLive)
        let earlier = sessions.filter { !$0.status.isLive }

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: tool.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(tool.tint.gradient, in: RoundedRectangle(cornerRadius: 6))
                Text(tool.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(running.isEmpty ? "\(sessions.count)" : "\(running.count) running")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    group("Running now", running)
                    group("Earlier", earlier)
                }
                .padding(10)
            }
        }
        .frame(minWidth: 210, maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func group(_ title: String, _ sessions: [Session]) -> some View {
        if !sessions.isEmpty {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            ForEach(sessions) { SessionCard(session: $0, showsTool: false) }
        }
    }
}

struct SessionCard: View {
    let session: Session
    /// Columns already say which agent they hold, so their cards leave it out.
    var showsTool = true
    @StateObject private var hover = Box(false)

    var body: some View {
        Button {
            Jumper.jump(to: session)
        } label: {
            VStack(alignment: .leading, spacing: showsTool ? 10 : 6) {
                if showsTool {
                    HStack(spacing: 8) {
                        ToolGlyph(session: session, size: 24)
                        Text(session.tool.name)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        if session.status.isLive { StatusBadge(status: session.status) }
                    }
                } else if session.status.isLive {
                    StatusBadge(status: session.status)
                }

                Text(session.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(session.status.isLive ? .primary : .secondary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 4) {
                    if hover.value {
                        Label(session.actionLabel, systemImage: "arrow.up.forward")
                            .labelStyle(.titleAndIcon)
                    } else {
                        Text(session.placeLabel)
                        Spacer(minLength: 4)
                        Text(session.updated, format: .relative(presentation: .named))
                            .foregroundStyle(.tertiary)
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color.primary.opacity(hover.value ? 0.09 : 0.05),
                in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                if session.status == .waiting {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Color.orange.opacity(0.6))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
        .sessionActions(session)
    }
}

private struct ToolGlyph: View {
    let session: Session
    let size: CGFloat

    var body: some View {
        Image(systemName: session.tool.symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(session.tool.tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.25))
            .opacity(session.status.isLive ? 1 : 0.55)
    }
}

/// Tooltip and right-click menu shared by rows and cards.
private struct SessionActions: ViewModifier {
    @EnvironmentObject private var store: SessionStore
    let session: Session

    func body(content: Content) -> some View {
        content
            .help(session.folder ?? session.title)
            .contextMenu {
                Button(session.actionLabel) { Jumper.jump(to: session) }
                if let folder = session.folder {
                    Button("Show Folder in Finder") { Jumper.revealInFinder(folder) }
                }
                Button("Copy Session ID") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(session.rawID, forType: .string)
                }
                Divider()
                if store.isArchived(session) {
                    Button("Unarchive") { store.unarchive(session) }
                } else {
                    Button("Archive") { store.archive(session) }
                }
                Button("Delete…", role: .destructive) { store.pendingDelete = session }
            }
    }
}

private extension View {
    func sessionActions(_ session: Session) -> some View {
        modifier(SessionActions(session: session))
    }
}

private extension Session {
    /// "one-ui · in VS Code": the project, and the app when it isn't obvious from the tool.
    var placeLabel: String {
        guard let host, host.rawValue != tool.name else { return projectName }
        return "\(projectName) · in \(host.rawValue)"
    }
}

struct SessionRow: View {
    let session: Session
    @StateObject private var hover = Box(false)

    private var hovering: Bool { hover.value }

    var body: some View {
        Button {
            Jumper.jump(to: session)
        } label: {
            HStack(spacing: 12) {
                ToolGlyph(session: session, size: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title)
                        .lineLimit(1)
                        .foregroundStyle(session.status.isLive ? .primary : .secondary)
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 12)

                if hovering {
                    Label(session.actionLabel, systemImage: "arrow.up.forward")
                        .labelStyle(.titleAndIcon)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else if session.status.isLive {
                    StatusBadge(status: session.status)
                } else {
                    Text(session.updated, format: .relative(presentation: .named))
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.value = $0 }
        .sessionActions(session)
    }

    private var detail: String { "\(session.tool.name) · \(session.placeLabel)" }
}

private struct StatusBadge: View {
    let status: Status

    var body: some View {
        HStack(spacing: 6) {
            if status == .working {
                ProgressView().controlSize(.mini)
            } else {
                Circle().fill(status.color).frame(width: 7, height: 7)
            }
            Text(status.label)
                .font(.callout)
                .foregroundStyle(status == .waiting ? Color.orange : .secondary)
        }
    }
}

/// The menu bar list: running sessions, one click away from anywhere.
struct MenuBarContent: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let running = store.active
        if running.isEmpty {
            Text("Nothing running")
        } else {
            ForEach(running.prefix(15)) { session in
                Button {
                    Jumper.jump(to: session)
                } label: {
                    Text("\(session.status == .idle ? "" : session.status.label + " — ")\(session.title)")
                    Text("\(session.tool.name) · \(session.projectName)")
                }
            }
        }
        Divider()
        Button("Show All Sessions") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Quit One UI") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
