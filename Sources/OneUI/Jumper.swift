import AppKit

/// Takes the user to the place a session is running.
enum Jumper {
    static func jump(to session: Session) {
        switch session.target {
        case .link(let url):
            NSWorkspace.shared.open(url)

        case .folder(let path, let app):
            openFolder(path, in: app)

        case .folderThenLink(let path, let app, let url):
            // The editor routes a link to its frontmost window, so bring the
            // right window forward first.
            openFolder(path, in: app)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { NSWorkspace.shared.open(url) }

        case .terminalTab(let tty, let app):
            let device = "/dev/" + tty
            let order: [Host] = app == .iterm ? [.iterm, .terminal] : [.terminal, .iterm]
            for candidate in order where isRunning(candidate) {
                if selectTab(device, in: candidate) { return }
            }
            activate(app)

        case .resume(let command, let folder):
            var line = command
            if let folder { line = "cd \(shellQuoted(folder)) && " + command }
            runInTerminal(line)

        case .app(let host):
            activate(host)
        }
    }

    static func revealInFinder(_ folder: String) {
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: folder)
    }

    // MARK: - Apps

    private static func appURL(_ host: Host) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: host.bundleID)
    }

    private static func isRunning(_ host: Host) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: host.bundleID).isEmpty
    }

    private static func activate(_ host: Host) {
        guard let url = appURL(host) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private static func openFolder(_ path: String, in host: Host) {
        guard let url = appURL(host) else { return }
        NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Terminals

    /// Selects the tab whose shell is attached to `device`. Returns false if no tab matched.
    private static func selectTab(_ device: String, in host: Host) -> Bool {
        let source: String
        switch host {
        case .iterm:
            source = """
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if tty of s is "\(device)" then
                                select w
                                select t
                                select s
                                activate
                                return true
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            return false
            """
        case .terminal:
            source = """
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is "\(device)" then
                            set selected of t to true
                            set index of w to 1
                            activate
                            return true
                        end if
                    end repeat
                end repeat
            end tell
            return false
            """
        default:
            return false
        }
        return runAppleScript(source)?.booleanValue ?? false
    }

    private static func runInTerminal(_ line: String) {
        let text = line.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        if appURL(.iterm) != nil, isRunning(.iterm) {
            runAppleScript("""
            tell application id "com.googlecode.iterm2"
                activate
                set w to (create window with default profile)
                tell current session of w to write text "\(text)"
            end tell
            """)
        } else {
            runAppleScript("""
            tell application id "com.apple.Terminal"
                activate
                do script "\(text)"
            end tell
            """)
        }
    }

    @discardableResult
    private static func runAppleScript(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { NSLog("One UI: AppleScript failed: %@", error) }
        return result
    }

    private static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
