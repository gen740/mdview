import AppKit
import WebKit

struct Note {
    let line: Int
    let text: String
    let endLine: Int
    let quote: String
    let occurrence: Int
    let startPosition: String
    let endPosition: String
    let anchor: String
}

final class Document: NSWindowController, NSWindowDelegate, WKNavigationDelegate {
    let id = UUID().uuidString
    let url: URL
    var onClose: (() -> Void)?
    private(set) var notes: [Note] = []
    private(set) var lines: [String] = []
    private var fileKey: String?
    private var source: String?
    private var timer: Timer?
    private var restoredScroll: Double = 0
    private var highlighted: Int?
    private var navigation: WKNavigation?
    let web: WKWebView

    init(url: URL) throws {
        self.url = url
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let bridge = LineBridge()
        config.userContentController.add(bridge, name: "addComment")
        config.userContentController.add(bridge, name: "scrollPosition")
        web = WKWebView(frame: .zero, configuration: config)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 890, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        window.title = url.lastPathComponent
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.center()
        web.navigationDelegate = self
        bridge.receive = { [weak self] message in
            guard let self else { return }
            if message.name == "addComment", let payload = message.body as? Object {
                self.addComment(payload)
            } else if message.name == "scrollPosition", let y = message.body as? Double, y.isFinite {
                self.restoredScroll = max(0, y)
            }
        }
        window.contentView = web
        try refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            guard let self else { return }
            // Keep the last valid rendering while an editor replaces the file.
            try? self.refresh()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func focus() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refresh() throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let key = "\(attributes[.systemFileNumber] ?? 0):\(attributes[.size] ?? 0):\((attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0)"
        if fileKey == key { return }
        let newSource = try String(contentsOf: url, encoding: .utf8)
        fileKey = key
        guard source != newSource else { return }
        source = newSource
        let normalized = newSource.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        lines = normalized.components(separatedBy: "\n")
        if let highlighted, highlighted > lines.count { self.highlighted = nil }
        navigation = web.loadHTMLString(Markdown.page(Markdown.render(normalized)), baseURL: nil)
    }

    func highlight(_ line: Int) throws {
        guard (1...lines.count).contains(line) else { throw ViewError("Line must be between 1 and \(lines.count).") }
        highlighted = line
        if navigation == nil { web.evaluateJavaScript("showLine(\(line), true)") }
    }

    func data() -> Object { ["id": id, "path": url.path, "title": url.lastPathComponent, "line_count": lines.count] }

    func commentData(forRendering: Bool = false) -> [Object] {
        notes.map { note in
            let stale = note.line > lines.count || lines[note.line - 1] != note.anchor
            var info: Object = ["line": note.line, "end_line": note.endLine,
                                "text": note.text, "selection": note.quote, "stale": stale]
            if forRendering {
                info["occurrence"] = note.occurrence
                info["start_position"] = note.startPosition
                info["end_position"] = note.endPosition
            }
            return info
        }
    }

    private func addComment(_ payload: Object) {
        guard let line = MCP.positiveInteger(payload["line"]), line <= lines.count,
              let endLine = MCP.positiveInteger(payload["endLine"]), endLine >= line, endLine <= lines.count,
              let occurrence = payload["occurrence"] as? Int, occurrence >= 0,
              let text = (payload["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let quote = payload["quote"] as? String, !text.isEmpty, !quote.isEmpty,
              let start = payload["startPosition"] as? String,
              let end = payload["endPosition"] as? String
        else { return }
        notes.append(Note(line: line, text: text, endLine: endLine, quote: quote,
                          occurrence: occurrence, startPosition: start, endPosition: end,
                          anchor: lines[line - 1]))
        renderComments()
    }

    private func renderComments() {
        web.callAsyncJavaScript("showComments(notes)", arguments: ["notes": commentData(forRendering: true)],
                                in: nil, in: .page, completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFinish nav: WKNavigation!) {
        guard nav === navigation else { return }
        navigation = nil
        renderComments()
        if let highlighted {
            webView.evaluateJavaScript("showLine(\(highlighted), true)")
        } else {
            webView.evaluateJavaScript("window.scrollTo(0, \(restoredScroll))")
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.navigationType == .linkActivated {
            if let url = action.request.url, ["https", "http"].contains(url.scheme ?? "") {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        } else {
            decisionHandler(action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
        }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        notes.removeAll()
        onClose?()
    }
}

private final class LineBridge: NSObject, WKScriptMessageHandler {
    var receive: ((WKScriptMessage) -> Void)?
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.frameInfo.isMainFrame { receive?(message) }
    }
}

final class Viewer: NSObject, NSApplicationDelegate {
    private var documents: [Document] = []
    private var server: SocketServer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let root = NSMenuItem()
        menu.addItem(root)
        NSApp.mainMenu = menu
        let actions = NSMenu()
        root.submenu = actions
        actions.addItem(withTitle: "Open…", action: #selector(openPanel), keyEquivalent: "o").target = self
        actions.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        actions.addItem(withTitle: "Quit mdview", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        do {
            server = try SocketServer { [weak self] request in
                guard let self else { return ["error": "mdview is closing."] }
                do { return try self.handle(request) }
                catch { return ["error": error.localizedDescription] }
            }
        } catch {
            showError(error)
        }
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        for url in urls {
            do { _ = try openDocument(url) }
            catch { showError(error) }
        }
    }

    func applicationShouldSaveSecureApplicationState(_ app: NSApplication) -> Bool { false }
    func applicationShouldRestoreSecureApplicationState(_ app: NSApplication) -> Bool { false }

    @objc private func openPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            if response == .OK { self?.application(NSApp, open: panel.urls) }
        }
    }

    private func showError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.runModal()
    }

    private func openDocument(_ input: URL) throws -> Document {
        let url = input.standardizedFileURL.resolvingSymlinksInPath()
        let extensions = ["md", "markdown", "mdown", "mkd"]
        guard input.isFileURL, extensions.contains(url.pathExtension.lowercased()),
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw ViewError("Open an existing local Markdown file (.md, .markdown, .mdown, .mkd).") }
        if let doc = documents.first(where: { $0.url == url }) { doc.focus(); return doc }
        let doc = try Document(url: url)
        let id = doc.id
        doc.onClose = { [weak self] in self?.documents.removeAll { $0.id == id } }
        documents.append(doc)
        doc.focus()
        return doc
    }

    private func handle(_ request: Object) throws -> Object {
        guard let name = request["name"] as? String, let arguments = request["arguments"] as? Object
        else { throw ViewError("Malformed local tool request.") }
        try MCP.validate(name, arguments)
        if name == "list_documents" { return ["documents": documents.map { $0.data() }] }
        if name == "open_document", let path = arguments["path"] as? String {
            return try openDocument(URL(fileURLWithPath: path)).data()
        }
        guard let id = arguments["document"] as? String,
              let doc = documents.first(where: { $0.id == id })
        else { throw ViewError("That document is not open. Call list_documents to refresh IDs.") }
        switch name {
        case "close_document":
            // NSWindow.close delivers windowWillClose, which removes it from the live list.
            doc.close()
            return ["closed": id]
        case "highlight_line":
            guard let line = MCP.positiveInteger(arguments["line"]) else { throw ViewError("Invalid line.") }
            try doc.highlight(line)
            doc.focus()
            return ["document": id, "line": line]
        case "list_comment": return ["document": id, "comments": doc.commentData()]
        default: throw ViewError("Unknown tool.")
        }
    }
}
