import Darwin
import Foundation

/// A snapshot of the running processes, used to tell which sessions are live
/// and which app or terminal tab each one belongs to.
struct ProcessTable {
    struct Entry {
        let pid: Int32
        let parent: Int32
        let tty: String?      // e.g. "ttys004", nil when detached
        let command: String   // full command line
    }

    private(set) var entries: [Int32: Entry] = [:]

    static func snapshot() -> ProcessTable {
        var table = ProcessTable()
        let output = run("/bin/ps", ["-axo", "pid=,ppid=,tty=,command="])
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]), let parent = Int32(parts[1]) else { continue }
            let tty = parts[2] == "??" ? nil : String(parts[2])
            table.entries[pid] = Entry(pid: pid, parent: parent, tty: tty, command: String(parts[3]))
        }
        return table
    }

    func isAlive(_ pid: Int32) -> Bool { entries[pid] != nil }

    func tty(of pid: Int32) -> String? { entries[pid]?.tty }

    /// Walks up the parent chain to find the app that owns this process.
    func host(of pid: Int32) -> Host? {
        let candidates: [Host] = [.iterm, .terminal, .vscode, .cursor, .kiro, .claudeDesktop, .copilotApp]
        var current = pid
        for _ in 0..<32 {
            guard let entry = entries[current] else { return nil }
            if let match = candidates.first(where: { entry.command.contains($0.processMarker) }) {
                return match
            }
            if entry.parent <= 1 { return nil }
            current = entry.parent
        }
        return nil
    }

    func isRunning(_ host: Host) -> Bool {
        entries.values.contains { $0.command.contains(host.processMarker) }
    }

    /// Codex CLI processes attached to a terminal (not the editor's app-server).
    var codexTerminalProcesses: [Entry] {
        entries.values.filter { entry in
            guard entry.tty != nil, !entry.command.contains("app-server") else { return false }
            let words = entry.command.split(separator: " ").prefix(2)
            return words.contains { ($0 as NSString).lastPathComponent == "codex" }
        }
    }

    /// The working directory of a process, if we are allowed to read it.
    static func workingDirectory(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafePointer(to: &info.pvi_cdir.vip_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
    }
}

@discardableResult
func run(_ launchPath: String, _ arguments: [String]) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: launchPath)
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}
