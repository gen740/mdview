import AppKit
import Darwin

func launchViewer(_ files: [String]) throws {
    var size: UInt32 = 0
    _ = _NSGetExecutablePath(nil, &size)
    var path = [CChar](repeating: 0, count: Int(size))
    guard _NSGetExecutablePath(&path, &size) == 0 else {
        throw ViewError("Could not locate the mdview executable.")
    }
    let executable = URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath()
    let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard app.pathExtension == "app" else { throw ViewError("Run mdview from its installed app bundle.") }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = ["-a", app.path] + files
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw ViewError("Could not open mdview.app.") }
}

let arguments = Array(CommandLine.arguments.dropFirst()).filter { !$0.hasPrefix("-psn_") }
switch arguments.first {
case "--mcp": MCP.serve()
case "--version": print("mdview 0.1.0")
case "--help", "-h": print("Usage: mdview FILE.md […] | mdview --mcp")
case nil:
    let app = NSApplication.shared
    let viewer = Viewer()
    app.setActivationPolicy(.regular)
    app.delegate = viewer
    app.run()
default:
    do {
        let files = arguments.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        try launchViewer(files)
    } catch {
        fputs("mdview: \(error.localizedDescription)\n", stderr)
        exit(1)
    }
}
