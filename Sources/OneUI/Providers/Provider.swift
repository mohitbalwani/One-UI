import Foundation

/// Shared facts gathered once per refresh and handed to every provider.
struct Scan {
    let processes: ProcessTable
    /// Folders currently open in an editor window, per editor.
    let openFolders: [Host: Set<String>]
    let now = Date()

    /// Sessions older than this are left out to keep the list manageable.
    var cutoff: Date { now.addingTimeInterval(-30 * 24 * 3600) }

    func isOpen(_ folder: String?, in host: Host) -> Bool {
        guard let folder else { return false }
        return openFolders[host]?.contains(folder) ?? false
    }

    /// Editors keep every old chat of an open folder around, so a chat only
    /// counts as running when its window is open and it was used in the last day.
    func isCurrent(_ folder: String?, in host: Host, updated: Date) -> Bool {
        isOpen(folder, in: host) && now.timeIntervalSince(updated) < 24 * 3600
    }
}

protocol SessionProvider {
    func sessions(_ scan: Scan) -> [Session]
}

/// Finds the folders that VS Code, Cursor and Kiro have open right now.
/// Each open window keeps its workspace's state database open, which `lsof`
/// can see without any special permission. It is slow, so results are reused.
final class OpenWorkspaces {
    private var cached: [Host: Set<String>] = [:]
    private var stamp = Date.distantPast

    private let roots: [(Host, String)] = [
        (.vscode, appSupport + "/Code/User/workspaceStorage/"),
        (.cursor, appSupport + "/Cursor/User/workspaceStorage/"),
        (.kiro, appSupport + "/Kiro/User/workspaceStorage/"),
    ]

    func current() -> [Host: Set<String>] {
        guard Date().timeIntervalSince(stamp) > 20 else { return cached }
        var result: [Host: Set<String>] = [:]
        let output = run("/usr/sbin/lsof", ["-Fn", "-c", "Code", "-c", "Cursor", "-c", "Kiro", "-c", "Electron"])
        for line in output.split(separator: "\n") where line.hasSuffix("/state.vscdb") {
            let path = String(line.dropFirst())
            for (host, root) in roots where path.hasPrefix(root) {
                let directory = (path as NSString).deletingLastPathComponent
                if let folder = Self.folder(ofWorkspaceStorage: directory) {
                    result[host, default: []].insert(folder)
                }
            }
        }
        cached = result
        stamp = Date()
        return result
    }

    /// Reads the folder a workspace-storage directory belongs to.
    static func folder(ofWorkspaceStorage directory: String) -> String? {
        guard let text = JSON.file(directory + "/workspace.json")?["folder"] as? String,
              let url = URL(string: text), url.isFileURL else { return nil }
        return url.path
    }
}
