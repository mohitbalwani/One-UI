import Foundation

// `OneUI --list` prints what the app sees, without opening a window.
if CommandLine.arguments.contains("--list") {
    let providers: [SessionProvider] = [
        ClaudeProvider(), CodexProvider(), CopilotProvider(), CursorProvider(), KiroProvider(),
    ]
    let scan = Scan(processes: .snapshot(), openFolders: OpenWorkspaces().current())
    for session in providers.flatMap({ $0.sessions(scan) }).sorted(by: { $0.updated > $1.updated }) {
        let host = session.host?.rawValue ?? "-"
        print("\(session.status.label)\t\(session.tool.name)\t\(host)\t\(session.projectName)\t\(session.title)\t\(session.target)")
    }
} else {
    OneUIApp.main()
}
