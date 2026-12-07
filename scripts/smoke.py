#!/usr/bin/env python3
"""Exercise the installed CLI and all MCP tools against real macOS windows."""
import json
import pathlib
import select
import subprocess
import sys
import tempfile
import time

exe = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "~/.local/bin/mdview").expanduser()
with tempfile.TemporaryDirectory(prefix="mdview-smoke-") as directory:
    path = pathlib.Path(directory) / "a.md"
    path.write_text("# Test\n\n| A | B |\n| - | - |\n| 2 | 3 |\n", encoding="utf-8")
    subprocess.run([exe, path], check=True)
    server = subprocess.Popen([exe, "--mcp"], text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    counter = 0

    def rpc(method, params=None):
        global counter
        counter += 1
        server.stdin.write(json.dumps(dict(jsonrpc="2.0", method=method, params=params or {}, id=counter)) + "\n")
        server.stdin.flush()
        assert select.select([server.stdout], [], [], 6)[0], f"No reply to {method}"
        reply = json.loads(server.stdout.readline())
        assert reply["id"] == counter, reply
        return reply["result"]

    def call(name, **args):
        return rpc("tools/call", dict(name=name, arguments=args))

    def content(name, **args):
        response = call(name, **args)
        assert not response.get("isError"), response
        return response["structuredContent"]

    try:
        assert rpc("initialize", dict(protocolVersion="2025-11-25"))["protocolVersion"] == "2025-11-25"
        tools = {tool["name"] for tool in rpc("tools/list")["tools"]}
        assert tools == {"list_documents", "open_document", "close_document", "highlight_line", "list_comment"}
        for _ in range(80):
            entries = content("list_documents")["documents"]
            first = next((doc for doc in entries if pathlib.Path(doc["path"]).resolve() == path.resolve()), None)
            if first:
                break
            time.sleep(0.1)
        assert first, "mdview FILE.md did not open its document"
        doc = content("open_document", path=str(path.resolve()))["id"]
        assert doc == first["id"], "opening the existing document duplicated its window"
        assert content("highlight_line", document=doc, line=4)["line"] == 4
        assert content("list_comment", document=doc)["comments"] == []
        assert call("highlight_line", document=doc, line=999).get("isError")
        replaced = path.with_suffix(".tmp")
        replaced.write_text("# Updated\n\nExtra\n", encoding="utf-8")
        replaced.replace(path)
        for _ in range(30):
            entry = next(item for item in content("list_documents")["documents"] if item["id"] == doc)
            if entry["line_count"] == 4:
                break
            time.sleep(0.1)
        assert entry["line_count"] == 4, "atomic file replacement was not detected"
        assert content("close_document", document=doc)["closed"] == doc
        assert all(item["id"] != doc for item in content("list_documents")["documents"])
        assert call("list_comment", document=doc).get("isError")
        assert path.read_text() == "# Updated\n\nExtra\n"
    finally:
        server.stdin.close()
        server.wait(timeout=6)
print("CLI launch, five MCP tools, and live reload passed.")
