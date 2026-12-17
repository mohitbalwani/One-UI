import SwiftUI

/// The AI tools One UI knows how to read sessions from.
enum Tool: String, CaseIterable, Identifiable {
    case claude, codex, copilot, cursor, kiro

    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .copilot: "GitHub Copilot"
        case .cursor: "Cursor"
        case .kiro: "Kiro"
        }
    }

    var symbol: String {
        switch self {
        case .claude: "asterisk"
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .copilot: "eyeglasses"
        case .cursor: "cursorarrow"
        case .kiro: "wand.and.stars"
        }
    }

    var tint: Color {
        switch self {
        case .claude: Color(red: 0.85, green: 0.47, blue: 0.34)
        case .codex: Color(red: 0.06, green: 0.64, blue: 0.50)
        case .copilot: Color(red: 0.44, green: 0.36, blue: 0.90)
        case .cursor: Color(red: 0.35, green: 0.40, blue: 0.47)
        case .kiro: Color(red: 0.58, green: 0.33, blue: 0.93)
        }
    }
}

enum Status: Int, Comparable {
    case waiting = 0   // needs the user's input
    case working = 1   // the agent is busy
    case idle = 2      // open somewhere, nothing happening
    case past = 3      // not running any more

    static func < (a: Status, b: Status) -> Bool { a.rawValue < b.rawValue }

    var isLive: Bool { self != .past }

    var label: String {
        switch self {
        case .waiting: "Needs you"
        case .working: "Working"
        case .idle: "Idle"
        case .past: "Ended"
        }
    }

    var color: Color {
        switch self {
        case .waiting: .orange
        case .working: .green
        case .idle: .secondary
        case .past: .clear
        }
    }
}

/// The app a session lives in — where a click takes you.
enum Host: String {
    case claudeDesktop = "Claude"
    case iterm = "iTerm"
    case terminal = "Terminal"
    case vscode = "VS Code"
    case cursor = "Cursor"
    case kiro = "Kiro"
    case copilotApp = "GitHub Copilot"

    /// Path fragment that identifies this app in a process's executable path.
    var processMarker: String {
        switch self {
        case .claudeDesktop: "/Claude.app/"
        case .iterm: "/iTerm.app/"
        case .terminal: "/Terminal.app/"
        case .vscode: "/Visual Studio Code.app/"
        case .cursor: "/Cursor.app/"
        case .kiro: "/Kiro.app/"
        case .copilotApp: "/GitHub Copilot.app/"
        }
    }

    var bundleID: String {
        switch self {
        case .claudeDesktop: "com.anthropic.claudefordesktop"
        case .iterm: "com.googlecode.iterm2"
        case .terminal: "com.apple.Terminal"
        case .vscode: "com.microsoft.VSCode"
        case .cursor: "com.todesktop.230313mzl4w4u92"
        case .kiro: "dev.kiro.desktop"
        case .copilotApp: "com.github.githubapp"
        }
    }
}

/// What a click on a session does.
enum JumpTarget: Hashable {
    /// Open a deep link the owning app understands.
    case link(URL)
    /// Bring forward the terminal tab that owns this tty.
    case terminalTab(tty: String, app: Host)
    /// Bring forward the editor window that has this folder open.
    case folder(path: String, app: Host)
    /// Bring the folder's editor window forward, then open a deep link in it.
    case folderThenLink(path: String, app: Host, url: URL)
    /// Not running anywhere: start it again in a terminal.
    case resume(command: String, folder: String?)
    /// Nothing better known than bringing the app forward.
    case app(Host)
}

struct Session: Identifiable, Hashable {
    let id: String
    let tool: Tool
    let rawID: String
    var title: String
    var folder: String?
    var updated: Date
    var status: Status
    var host: Host?
    var target: JumpTarget
    /// The files and folders that hold this session in its own tool. Deleting a
    /// session moves these to the Trash. Empty when the tool keeps the session
    /// inside a database One UI must not write to.
    var files: [String] = []

    /// The app the user thinks of this session as living in.
    var clientName: String { host?.rawValue ?? tool.name }

    var projectName: String {
        guard let folder else { return "No folder" }
        return (folder as NSString).lastPathComponent
    }

    /// Short phrase for what a click does, shown on hover.
    var actionLabel: String {
        switch target {
        case .resume: "Resume in terminal"
        case .link, .terminalTab, .folder, .folderThenLink, .app:
            "Go to \(host?.rawValue ?? "session")"
        }
    }
}
