import Foundation
import SwiftUI

/// Holds every session found on this Mac and keeps the list fresh.
final class SessionStore: ObservableObject {
    /// Sessions shown in the app: everything found, minus archived and deleted ones.
    @Published private(set) var sessions: [Session] = []
    /// Sessions the user archived. Hidden from the main views, but restorable.
    @Published private(set) var archivedSessions: [Session] = []
    @Published private(set) var hasLoaded = false
    /// The session waiting for the user to confirm its deletion.
    @Published var pendingDelete: Session?
    /// Set when a delete could not move a session's files to the Trash.
    @Published var deleteError: String?

    private var found: [Session] = []
    private var archivedIDs = Set(UserDefaults.standard.stringArray(forKey: "archivedSessions") ?? [])
    private var deletedIDs = Set(UserDefaults.standard.stringArray(forKey: "deletedSessions") ?? [])

    private let providers: [SessionProvider] = [
        ClaudeProvider(), CodexProvider(), CopilotProvider(), CursorProvider(), KiroProvider(),
    ]
    private let workspaces = OpenWorkspaces()
    private let queue = DispatchQueue(label: "one-ui.scan", qos: .utility)
    private var timer: Timer?
    private var scanning = false

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        guard !scanning else { return }
        scanning = true
        queue.async { [self] in
            let scan = Scan(processes: .snapshot(), openFolders: workspaces.current())
            let found = providers.flatMap { $0.sessions(scan) }.sorted {
                if $0.status.isLive != $1.status.isLive { return $0.status.isLive }
                if $0.status.isLive, $0.status != $1.status { return $0.status < $1.status }
                return $0.updated > $1.updated
            }
            DispatchQueue.main.async {
                self.found = found
                self.publish()
                self.hasLoaded = true
                self.scanning = false
            }
        }
    }

    // MARK: - Hiding sessions
    // Archiving only changes what One UI shows. Deleting also moves the
    // session's own files to the Trash, where the tool keeps it in files.

    func archive(_ session: Session) {
        archivedIDs.insert(session.id)
        save()
    }

    func unarchive(_ session: Session) {
        archivedIDs.remove(session.id)
        save()
    }

    /// Deletes a session: moves its files to the Trash so its own tool loses it
    /// too, then stops showing it. Sessions kept in a tool's database are only
    /// hidden. Running sessions must be ended first; the dialog enforces that.
    func delete(_ session: Session) {
        guard !session.status.isLive else { return }
        for path in session.files where FileManager.default.fileExists(atPath: path) {
            do {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
            } catch {
                deleteError = "“\(session.title)” could not be moved to the Trash: \(error.localizedDescription)"
                return
            }
        }
        deletedIDs.insert(session.id)
        archivedIDs.remove(session.id)
        save()
    }

    func isArchived(_ session: Session) -> Bool { archivedIDs.contains(session.id) }

    private func save() {
        UserDefaults.standard.set(archivedIDs.sorted(), forKey: "archivedSessions")
        UserDefaults.standard.set(deletedIDs.sorted(), forKey: "deletedSessions")
        publish()
    }

    private func publish() {
        let kept = found.filter { !deletedIDs.contains($0.id) }
        let shown = kept.filter { !archivedIDs.contains($0.id) }
        let archived = kept.filter { archivedIDs.contains($0.id) }
        if shown != sessions { sessions = shown }
        if archived != archivedSessions { archivedSessions = archived }
    }

    var active: [Session] { sessions.filter(\.status.isLive) }

    func activeCount(for tool: Tool?) -> Int {
        active.filter { tool == nil || $0.tool == tool }.count
    }

    func hasSessions(for tool: Tool) -> Bool {
        sessions.contains { $0.tool == tool }
    }
}
