import Foundation

/// Codex: threads from the VS Code extension and from the terminal CLI.
/// Every thread is a rollout file under `~/.codex/sessions/YYYY/MM/DD/`.
final class CodexProvider: SessionProvider {
    private struct Rollout {
        var id: String?
        var folder: String?
        var fromEditor = false
        var isUserThread = true
        var firstPrompt: String?
        var turnOpen = false   // a turn started and has not finished
    }

    private let rollouts = FileCache<Rollout>()

    func sessions(_ scan: Scan) -> [Session] {
        let names = threadNames()
        var result: [Session] = []

        for path in rolloutFiles() {
            guard let modified = Files.modified(path), modified > scan.cutoff else { continue }
            let rollout = parse(path)
            guard rollout.isUserThread, let id = rollout.id else { continue }
            let title = (names[id] ?? rollout.firstPrompt)?.asTitle
                ?? rollout.folder.map { "Thread in " + ($0 as NSString).lastPathComponent } ?? "Untitled thread"
            let busy = rollout.turnOpen && scan.now.timeIntervalSince(modified) < 600

            var session = Session(
                id: "codex:" + id, tool: .codex, rawID: id, title: title,
                folder: rollout.folder, updated: modified, status: .past, host: nil,
                target: .resume(command: "codex resume \(id)", folder: rollout.folder),
                files: [path])

            if rollout.fromEditor, let url = URL(string: "vscode://openai.chatgpt/local/\(id)") {
                session.host = .vscode
                session.target = rollout.folder.map { .folderThenLink(path: $0, app: .vscode, url: url) } ?? .link(url)
                if scan.isCurrent(rollout.folder, in: .vscode, updated: modified) { session.status = busy ? .working : .idle }
            }
            result.append(session)
        }

        // A Codex CLI running in a terminal owns the newest thread in its folder.
        for process in scan.processes.codexTerminalProcesses {
            guard let tty = process.tty, let folder = ProcessTable.workingDirectory(of: process.pid),
                  let index = result.indices
                      .filter({ result[$0].folder == folder && result[$0].host == nil })
                      .max(by: { result[$0].updated < result[$1].updated }) else { continue }
            let host = scan.processes.host(of: process.pid)
            result[index].host = host ?? .terminal
            let turnOpen = pathsByID[result[index].rawID].map { parse($0).turnOpen } ?? false
            result[index].status = turnOpen ? .working : .idle
            if let host, [.vscode, .cursor, .kiro].contains(host) {
                result[index].target = .folder(path: folder, app: host)
            } else {
                result[index].target = .terminalTab(tty: tty, app: host ?? .terminal)
            }
        }
        return result
    }

    private var pathsByID: [String: String] = [:]

    private func rolloutFiles() -> [String] {
        let root = home + "/.codex/sessions"
        guard let walker = FileManager.default.enumerator(atPath: root) else { return [] }
        return walker.compactMap { $0 as? String }.filter { $0.hasSuffix(".jsonl") }.map { root + "/" + $0 }
    }

    /// Thread names Codex generated, newest entry winning.
    private func threadNames() -> [String: String] {
        guard let data = FileManager.default.contents(atPath: home + "/.codex/session_index.jsonl") else { return [:] }
        var names: [String: String] = [:]
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            guard let object = JSON.object(String(line)), let id = object["id"] as? String,
                  let name = object["thread_name"] as? String, !name.isEmpty else { continue }
            names[id] = name
        }
        return names
    }

    private func parse(_ path: String) -> Rollout {
        let rollout = rollouts.value(for: path) {
            var rollout = Rollout()
            let (head, tail) = Files.edgeLines(path)
            if let first = head.first, let meta = JSON.object(String(first))?["payload"] as? [String: Any] {
                rollout.id = meta["id"] as? String
                rollout.folder = meta["cwd"] as? String
                rollout.fromEditor = (meta["originator"] as? String ?? "").contains("vscode")
                if let source = meta["thread_source"] as? String { rollout.isUserThread = source == "user" }
            }
            for line in head + tail {
                if line.contains("\"task_started\"") { rollout.turnOpen = true }
                if line.contains("\"task_complete\"") || line.contains("\"turn_aborted\"") { rollout.turnOpen = false }
                guard rollout.firstPrompt == nil, line.contains("\"role\":\"user\""),
                      let payload = JSON.object(String(line))?["payload"] as? [String: Any],
                      let content = payload["content"] as? [[String: Any]] else { continue }
                let text = content.compactMap { $0["text"] as? String }.first { !$0.hasPrefix("<") && !$0.isEmpty }
                rollout.firstPrompt = text
            }
            return rollout
        }
        if let id = rollout.id { pathsByID[id] = path }
        return rollout
    }
}
