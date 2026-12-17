import Foundation

/// Claude Code: sessions in the Claude desktop app and in terminals.
///
/// - `~/.claude/sessions/<pid>.json` lists every running session with its state.
/// - The desktop app keeps a record per session that maps it to a deep link.
/// - `~/.claude/projects/**.jsonl` are the transcripts, used for past sessions.
final class ClaudeProvider: SessionProvider {
    private struct Transcript {
        var title: String?
        var folder: String?
        var fromDesktop = false
    }

    private let transcripts = FileCache<Transcript>()

    func sessions(_ scan: Scan) -> [Session] {
        var result: [Session] = []
        var seen = Set<String>()   // CLI session ids already listed

        // Running sessions, keyed by both of their ids.
        var live: [String: [String: Any]] = [:]
        for path in Files.children(home + "/.claude/sessions") where path.hasSuffix(".json") {
            guard let record = JSON.file(path),
                  let pid = (record["pid"] as? NSNumber)?.int32Value,
                  scan.processes.isAlive(pid) else { continue }
            if let id = record["sessionId"] as? String { live[id] = record }
            if let id = record["hostSessionId"] as? String { live[id] = record }
        }

        // Desktop app sessions: these can always be opened by deep link.
        for account in Files.children(appSupport + "/Claude/claude-code-sessions") {
            for space in Files.children(account) {
                for path in Files.children(space) where path.hasSuffix(".json") {
                    guard let record = JSON.file(path),
                          let localID = record["sessionId"] as? String,
                          record["isArchived"] as? Bool != true,
                          let url = URL(string: "claude://code/continue?session=\(localID)") else { continue }
                    let cliID = record["cliSessionId"] as? String
                    let running = live[localID] ?? cliID.flatMap { live[$0] }
                    let updated = Dates.millis(record["lastActivityAt"]) ?? Dates.millis(record["createdAt"]) ?? .distantPast
                    if let cliID { seen.insert(cliID) }
                    guard running != nil || updated > scan.cutoff else { continue }

                    var status = running.map(Self.status) ?? .past
                    if status.isLive, !(record["interruptedAwaitingPerson"] is NSNull), record["interruptedAwaitingPerson"] != nil {
                        status = .waiting
                    }
                    let folder = record["cwd"] as? String
                    result.append(Session(
                        id: "claude:" + localID, tool: .claude, rawID: cliID ?? localID,
                        title: (record["title"] as? String)?.asTitle ?? Self.fallbackTitle(folder),
                        folder: folder, updated: updated, status: status,
                        host: .claudeDesktop, target: .link(url),
                        files: [path] + Self.transcriptFiles(cliID.flatMap { Self.transcriptPath(id: $0, folder: folder) })))
                }
            }
        }

        // Running sessions outside the desktop app (terminals, editor terminals).
        for record in live.values {
            guard let id = record["sessionId"] as? String, !seen.contains(id),
                  let pid = (record["pid"] as? NSNumber)?.int32Value else { continue }
            seen.insert(id)
            let folder = record["cwd"] as? String
            let host = scan.processes.host(of: pid)
            let target: JumpTarget
            if let host, [.vscode, .cursor, .kiro].contains(host), let folder {
                target = .folder(path: folder, app: host)
            } else if let tty = scan.processes.tty(of: pid) {
                target = .terminalTab(tty: tty, app: host ?? .terminal)
            } else if let host {
                target = .app(host)
            } else {
                target = .resume(command: "claude --resume \(id)", folder: folder)
            }
            let transcript = Self.transcriptPath(id: id, folder: folder).map(parse)
            result.append(Session(
                id: "claude:" + id, tool: .claude, rawID: id,
                title: (record["name"] as? String)?.asTitle ?? transcript?.title ?? Self.fallbackTitle(folder),
                folder: folder,
                updated: Dates.millis(record["statusUpdatedAt"]) ?? Dates.millis(record["updatedAt"]) ?? scan.now,
                status: Self.status(record), host: host, target: target))
        }

        // Past terminal sessions, from their transcripts.
        for project in Files.children(home + "/.claude/projects") {
            for path in Files.children(project) where path.hasSuffix(".jsonl") {
                let id = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                guard !seen.contains(id), let modified = Files.modified(path), modified > scan.cutoff else { continue }
                let transcript = parse(path)
                // Desktop transcripts without a desktop record were archived or deleted there.
                guard !transcript.fromDesktop, let title = transcript.title else { continue }
                result.append(Session(
                    id: "claude:" + id, tool: .claude, rawID: id, title: title,
                    folder: transcript.folder, updated: modified, status: .past, host: nil,
                    target: .resume(command: "claude --resume \(id)", folder: transcript.folder),
                    files: Self.transcriptFiles(path)))
            }
        }
        return result
    }

    private static func status(_ record: [String: Any]) -> Status {
        let text = (record["status"] as? String ?? "").lowercased()
        if text == "busy" || text == "working" { return .working }
        if text.contains("wait") || text.contains("input") || text.contains("permission") || text.contains("blocked") {
            return .waiting
        }
        return .idle
    }

    private static func fallbackTitle(_ folder: String?) -> String {
        folder.map { "Session in " + ($0 as NSString).lastPathComponent } ?? "Untitled session"
    }

    /// A transcript and the folder of side files Claude Code keeps next to it.
    private static func transcriptFiles(_ transcript: String?) -> [String] {
        Files.existing([transcript, transcript.map { ($0 as NSString).deletingPathExtension }])
    }

    private static func transcriptPath(id: String, folder: String?) -> String? {
        guard let folder else { return nil }
        let encoded = String(folder.map { $0.isLetter || $0.isNumber ? $0 : "-" })
        let path = home + "/.claude/projects/\(encoded)/\(id).jsonl"
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }

    private func parse(_ path: String) -> Transcript {
        transcripts.value(for: path) {
            var transcript = Transcript()
            var firstPrompt: String?
            var customTitle: String?
            let (head, tail) = Files.edgeLines(path)
            for line in head + tail {
                let wanted = line.contains("\"custom-title\"") || line.contains("\"cwd\"") || line.contains("\"type\":\"user\"")
                guard wanted, let object = JSON.object(String(line)) else { continue }
                if transcript.folder == nil { transcript.folder = object["cwd"] as? String }
                if (object["entrypoint"] as? String) == "claude-desktop" { transcript.fromDesktop = true }
                switch object["type"] as? String {
                case "custom-title":
                    customTitle = object["customTitle"] as? String ?? customTitle
                case "user" where firstPrompt == nil && object["isSidechain"] as? Bool != true:
                    firstPrompt = Self.promptText(object["message"])
                default: break
                }
            }
            transcript.title = (customTitle ?? firstPrompt)?.asTitle
            return transcript
        }
    }

    /// The text a person typed, ignoring tool results and injected context.
    private static func promptText(_ message: Any?) -> String? {
        guard let content = (message as? [String: Any])?["content"] else { return nil }
        var text: String?
        if let string = content as? String {
            text = string
        } else if let blocks = content as? [[String: Any]] {
            text = blocks.first { $0["type"] as? String == "text" }?["text"] as? String
        }
        guard let text, !text.hasPrefix("<"), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }
}
