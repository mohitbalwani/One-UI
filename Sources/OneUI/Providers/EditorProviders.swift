import Foundation

/// GitHub Copilot: chats in VS Code windows and sessions in the Copilot app.
final class CopilotProvider: SessionProvider {
    func sessions(_ scan: Scan) -> [Session] {
        vscodeChats(scan) + appSessions(scan)
    }

    /// VS Code keeps an index of each window's chats in that workspace's state database.
    private func vscodeChats(_ scan: Scan) -> [Session] {
        var result: [Session] = []
        for directory in Files.children(appSupport + "/Code/User/workspaceStorage") {
            guard let folder = OpenWorkspaces.folder(ofWorkspaceStorage: directory) else { continue }
            let rows = SQLite.query(directory + "/state.vscdb",
                                    "SELECT value FROM ItemTable WHERE key = 'chat.ChatSessionStore.index'")
            guard let text = rows.first?["value"] as? String,
                  let entries = JSON.object(text)?["entries"] as? [String: [String: Any]] else { continue }
            for (id, entry) in entries where entry["isEmpty"] as? Bool != true {
                guard let updated = Dates.millis(entry["lastMessageDate"]), updated > scan.cutoff else { continue }
                let timing = entry["timing"] as? [String: Any] ?? [:]
                let started = (timing["lastRequestStarted"] as? NSNumber)?.doubleValue ?? 0
                let ended = (timing["lastRequestEnded"] as? NSNumber)?.doubleValue ?? 0
                let busy = started > ended && scan.now.timeIntervalSince(updated) < 900
                result.append(Session(
                    id: "copilot:" + id, tool: .copilot, rawID: id,
                    title: (entry["title"] as? String)?.asTitle ?? "Untitled chat",
                    folder: folder, updated: updated,
                    status: scan.isCurrent(folder, in: .vscode, updated: updated) ? (busy ? .working : .idle) : .past,
                    host: .vscode, target: .folder(path: folder, app: .vscode),
                    files: Files.existing([
                        directory + "/chatSessions/\(id).jsonl",
                        directory + "/chatSessions/\(id).json",
                        directory + "/chatEditingSessions/\(id)",
                    ])))
            }
        }
        return result
    }

    private func appSessions(_ scan: Scan) -> [Session] {
        let rows = SQLite.query(home + "/.copilot/data.db", """
            SELECT s.id, s.title, s.is_running, s.updated_at, p.main_repo_path AS folder
            FROM sessions s
            LEFT JOIN session_account_projects sp ON sp.session_id = s.id
            LEFT JOIN projects p ON p.id = sp.project_id
            WHERE s.archived_at IS NULL
            """)
        let appRunning = scan.processes.isRunning(.copilotApp)
        return rows.compactMap { row in
            guard let id = row["id"] as? String, let url = URL(string: "ghapp://sessions/\(id)"),
                  let updated = Dates.iso(row["updated_at"]), updated > scan.cutoff else { return nil }
            let running = (row["is_running"] as? Int64 ?? 0) != 0
            return Session(
                id: "copilot-app:" + id, tool: .copilot, rawID: id,
                title: (row["title"] as? String)?.asTitle ?? "Untitled session",
                folder: row["folder"] as? String, updated: updated,
                status: appRunning ? (running ? .working : .idle) : .past,
                host: .copilotApp, target: .link(url))
        }
    }
}

/// Cursor: agent chats ("composers") listed in its global state database.
final class CursorProvider: SessionProvider {
    func sessions(_ scan: Scan) -> [Session] {
        let rows = SQLite.query(appSupport + "/Cursor/User/globalStorage/state.vscdb", """
            SELECT composerId, workspaceId, createdAt, lastUpdatedAt, value FROM composerHeaders
            WHERE isArchived = 0 AND isSubagent = 0
            """)
        return rows.compactMap { row in
            guard let id = row["composerId"] as? String,
                  let header = (row["value"] as? String).flatMap(JSON.object),
                  header["isDraft"] as? Bool != true,
                  let name = header["name"] as? String, !name.isEmpty else { return nil }
            let stamp = (row["lastUpdatedAt"] ?? row["createdAt"]) as? Int64 ?? 0
            let updated = Date(timeIntervalSince1970: Double(stamp) / 1000)
            guard updated > scan.cutoff else { return nil }

            var folder = ((header["workspaceIdentifier"] as? [String: Any])?["uri"] as? [String: Any])?["fsPath"] as? String
            if folder == nil, let workspace = row["workspaceId"] as? String {
                folder = OpenWorkspaces.folder(ofWorkspaceStorage: appSupport + "/Cursor/User/workspaceStorage/" + workspace)
            }
            return Session(
                id: "cursor:" + id, tool: .cursor, rawID: id, title: name.asTitle,
                folder: folder, updated: updated,
                status: scan.isCurrent(folder, in: .cursor, updated: updated) ? .idle : .past,
                host: .cursor, target: folder.map { .folder(path: $0, app: .cursor) } ?? .app(.cursor))
        }
    }
}

/// Kiro: one folder per session under `~/.kiro/sessions/<workspace>/`.
final class KiroProvider: SessionProvider {
    func sessions(_ scan: Scan) -> [Session] {
        var result: [Session] = []
        for workspace in Files.children(home + "/.kiro/sessions") {
            for directory in Files.children(workspace) {
                guard let record = JSON.file(directory + "/session.json"),
                      let id = record["id"] as? String,
                      let updated = Dates.iso(record["lastModifiedAt"]) ?? Dates.iso(record["createdAt"]),
                      updated > scan.cutoff else { continue }
                let folder = (record["workspacePaths"] as? [String])?.first
                result.append(Session(
                    id: "kiro:" + id, tool: .kiro, rawID: id,
                    title: (record["title"] as? String)?.asTitle ?? "Untitled session",
                    folder: folder, updated: updated,
                    status: scan.isCurrent(folder, in: .kiro, updated: updated) ? .idle : .past,
                    host: .kiro, target: folder.map { .folder(path: $0, app: .kiro) } ?? .app(.kiro),
                    files: [directory]))
            }
        }
        return result
    }
}
