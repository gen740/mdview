import AppKit
import WebKit

struct Note {
    let line: Int
    let text: String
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
    private var status = NSTextField(labelWithString: "")
    private let sourceLine = NSTextField(labelWithString: "")
    private let input = NSTextField(string: "1")
    private let noteButton = NSButton(title: "Comments (0)", target: nil, action: nil)
    private let web: WKWebView

    init(url: URL) throws {
        self.url = url
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let bridge = LineBridge()
        config.userContentController.add(bridge, name: "pickLine")
        config.userContentController.add(bridge, name: "scrollPosition")
        web = WKWebView(frame: .zero, configuration: config)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 890, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.delegate = self
        window.title = url.lastPathComponent
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.center()
        web.navigationDelegate = self
        bridge.receive = { [weak self] message in
            guard let self else { return }
            if message.name == "pickLine", let line = message.body as? Int {
                self.input.stringValue = String(line)
            } else if message.name == "scrollPosition", let y = message.body as? Double, y.isFinite {
                self.restoredScroll = max(0, y)
            }
        }

        let jump = NSButton(title: "Go", target: self, action: #selector(go))
        let add = NSButton(title: "Add comment…", target: self, action: #selector(addComment))
        noteButton.target = self
        noteButton.action = #selector(showComments)
        input.alignment = .right
        input.widthAnchor.constraint(equalToConstant: 62).isActive = true
        input.target = self
        input.action = #selector(go)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [NSTextField(labelWithString: "Source line"), input, jump, add, noteButton, status])
        bar.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        bar.spacing = 8
        bar.alignment = .centerY
        sourceLine.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        sourceLine.drawsBackground = true
        sourceLine.backgroundColor = .selectedTextBackgroundColor
        sourceLine.isSelectable = true
        sourceLine.lineBreakMode = .byTruncatingTail
        sourceLine.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        sourceLine.isHidden = true
        let root = NSStackView(views: [bar, sourceLine, web])
        root.orientation = .vertical
        root.alignment = .width
        root.spacing = 0
        window.contentView = root
        try refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            guard let self else { return }
            do { try self.refresh() }
            catch { self.status.stringValue = "Waiting for the file to be readable" }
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
        guard source != newSource else {
            updateStatus()
            return
        }
        source = newSource
        let normalized = newSource.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        lines = normalized.components(separatedBy: "\n")
        if let highlighted, highlighted > lines.count { self.highlighted = nil }
        updateStatus()
        navigation = web.loadHTMLString(Markdown.page(Markdown.render(normalized)), baseURL: nil)
    }

    private func updateStatus() {
        sourceLine.isHidden = highlighted == nil
        if let highlighted {
            let text = lines[highlighted - 1]
            sourceLine.stringValue = "  \(highlighted)  \(text.isEmpty ? "(blank line)" : text)"
        }
        status.stringValue = highlighted.map { "Line \($0) of \(lines.count)" } ?? "\(lines.count) source lines"
    }

    func highlight(_ line: Int) throws {
        guard (1...lines.count).contains(line) else { throw ViewError("Line must be between 1 and \(lines.count).") }
        highlighted = line
        input.stringValue = String(line)
        updateStatus()
        if navigation == nil {
            web.evaluateJavaScript("showLine(\(line), true)")
        }
    }

    func data() -> Object { ["id": id, "path": url.path, "title": url.lastPathComponent, "line_count": lines.count] }

    func commentData() -> [Object] {
        notes.map { note in
            let stale = note.line > lines.count || lines[note.line - 1] != note.anchor
            return ["line": note.line, "text": note.text, "stale": stale]
        }
    }

    private func lineNumber() throws -> Int {
        guard let line = Int(input.stringValue), line > 0, line <= lines.count
        else { throw ViewError("Enter a source line from 1 to \(lines.count).") }
        return line
    }

    @objc private func go() {
        do { try highlight(lineNumber()) }
        catch { status.stringValue = error.localizedDescription }
    }

    @objc private func addComment() {
        do {
            let line = try lineNumber()
            guard let window else { return }
            let editor = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 25))
            editor.placeholderString = "Comment for the AI"
            let sheet = NSAlert()
            sheet.messageText = "Comment on line \(line)"
            sheet.accessoryView = editor
            sheet.addButton(withTitle: "Add")
            sheet.addButton(withTitle: "Cancel")
            sheet.window.initialFirstResponder = editor
            let anchor = lines[line - 1]
            sheet.beginSheetModal(for: window) { [weak self] response in
                guard let self, response == NSApplication.ModalResponse(rawValue: 1000) else { return }
                let text = editor.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                self.notes.append(Note(line: line, text: text, anchor: anchor))
                self.noteButton.title = "Comments (\(self.notes.count))"
            }
        } catch { status.stringValue = error.localizedDescription }
    }

    @objc private func showComments() {
        guard let window else { return }
        let sheet = NSAlert()
        sheet.messageText = "Comments"
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 425, height: 180))
        scroll.hasVerticalScroller = true
        let view = NSTextView(frame: scroll.bounds)
        view.isEditable = false
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.textContainerInset = NSSize(width: 6, height: 6)
        view.font = NSFont.systemFont(ofSize: 13)
        view.string = commentData().map {
            let stale = $0["stale"] as? Bool == true ? " (source changed)" : ""
            return "Line \($0["line"] ?? 0)\(stale): \($0["text"] ?? "")"
        }.joined(separator: "\n\n")
        if view.string.isEmpty { view.string = "No comments on this document." }
        scroll.documentView = view
        sheet.accessoryView = scroll
        sheet.addButton(withTitle: "Done")
        sheet.beginSheetModal(for: window)
    }

    func webView(_ webView: WKWebView, didFinish nav: WKNavigation!) {
        guard nav === navigation else { return }
        navigation = nil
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
