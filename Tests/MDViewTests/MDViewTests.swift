import AppKit
import XCTest
@testable import mdview

final class MDViewTests: XCTestCase {
    func testGitHubMarkdown() {
        let html = Markdown.render("# Title\n\n| a | b |\n| - | - |\n| 1 | 2 |\n\n~~gone~~\n\n- [x] done\n\nhttps://example.com\n")
        for fragment in ["<h1", "data-sourcepos=", "<table", "<del>gone</del>", "checkbox", "href=\"https://example.com\""] {
            XCTAssertTrue(html.contains(fragment), "Missing \(fragment): \(html)")
        }
        XCTAssertFalse(Markdown.render("<script>alert(1)</script>").contains("<script>"))
        XCTAssertFalse(Markdown.render("[bad](javascript:alert%281%29)").contains("javascript:"))
    }

    func testMCP() throws {
        XCTAssertEqual(MCP.tools.count, 5)
        XCTAssertNil(MCP.reply(["jsonrpc": "2.0", "method": "notifications/initialized"]))
        let initReply = MCP.reply(["jsonrpc": "2.0", "method": "initialize", "id": 1,
                                   "params": ["protocolVersion": "2025-06-18"]])
        XCTAssertEqual((initReply?["result"] as? Object)?["protocolVersion"] as? String, "2025-06-18")
        XCTAssertThrowsError(try MCP.validate("highlight_line", ["document": "x", "line": true]))
        XCTAssertThrowsError(try MCP.validate("highlight_line", ["document": "x", "line": 0]))
        XCTAssertThrowsError(try MCP.validate("open_document", ["path": "relative.md"]))
        XCTAssertNoThrow(try MCP.validate("close_document", ["document": "x"]))
        let reply = MCP.reply(["jsonrpc": "2.0", "method": "tools/call", "id": 2,
                               "params": ["name": "list_documents"]]) { name, _ in
            XCTAssertEqual(name, "list_documents")
            return ["documents": []]
        }
        XCTAssertNotNil((reply?["result"] as? Object)?["structuredContent"])
    }
}

extension MDViewTests {
    @MainActor
    func testSelectionCreatesACommentBubble() async throws {
        _ = NSApplication.shared
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mdview-test-\(UUID().uuidString).md")
        try "# Heading\n\nSelect **this text** here.\n\n- [x] Done\n- Normal item\n".write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let doc = try Document(url: url)
        defer { doc.close() }
        XCTAssertEqual(doc.window?.standardWindowButton(.closeButton)?.isHidden, false)
        XCTAssertEqual(doc.window?.standardWindowButton(.miniaturizeButton)?.isHidden, false)
        XCTAssertEqual(doc.window?.standardWindowButton(.zoomButton)?.isHidden, false)
        XCTAssertEqual(doc.window?.titleVisibility, .hidden)
        let web = doc.web
        for _ in 0..<60 {
            if (try? await web.evaluateJavaScript("typeof selectionAnchor")) as? String == "function" { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let markers = try await web.evaluateJavaScript(
            "Array.from(document.querySelectorAll('li'), li => getComputedStyle(li).listStyleType)"
        )
        XCTAssertEqual(markers as? [String], ["none", "disc"])
        let checkboxDisabled = try await web.evaluateJavaScript("document.querySelector('input[type=checkbox]').disabled")
        XCTAssertEqual(checkboxDisabled as? Bool, true)
        let checkboxStyle = try await web.evaluateJavaScript(
            "getComputedStyle(document.querySelector('input[type=checkbox]')).appearance"
        )
        XCTAssertEqual(checkboxStyle as? String, "none")
        _ = try await web.evaluateJavaScript("""
          (() => {
            const range = document.createRange();
            range.selectNodeContents(document.querySelector('strong'));
            getSelection().removeAllRanges();
            getSelection().addRange(range);
            document.dispatchEvent(new Event('selectionchange'));
            document.querySelector('#suggest').click();
            document.querySelector('textarea').value = 'Please check this';
            document.querySelector('#composer').requestSubmit();
            return true;
          })()
          """)
        for _ in 0..<60 {
            if !doc.notes.isEmpty { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(doc.commentData().first?["selection"] as? String, "this text")
        XCTAssertEqual(doc.commentData().first?["line"] as? Int, 3)
        let bubble = try await web.evaluateJavaScript("document.querySelector('.comment')?.textContent || ''")
        XCTAssertEqual(bubble as? String, "Please check this")
        try doc.highlight(3)
        let tag = try await web.evaluateJavaScript("document.querySelector('.mdview-highlight')?.tagName || ''")
        XCTAssertEqual(tag as? String, "P")
        doc.close()
        XCTAssertTrue(doc.notes.isEmpty)
    }
}
