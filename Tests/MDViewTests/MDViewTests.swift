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
