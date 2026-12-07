# mdview

A small, read-only macOS viewer for local Markdown files. Run `mdview report.md`; the open window follows saves from your editor or AI agent. It uses AppKit, WebKit, and GitHub's cmark-gfm parser, not an Electron runtime.

## Install

macOS 13+ and Swift 5.9+ (Xcode Command Line Tools):

```sh
git clone https://github.com/gen740/mdview.git
cd mdview
./scripts/install.sh
mdview report.md
```

The installer puts the app in `~/Applications` and links the executable in `~/.local/bin`. Add the latter to your PATH if needed. Check with `swift test`.

## MCP

Configure your MCP client to run `~/.local/bin/mdview --mcp` over stdio. For Codex, for example:

```sh
codex mcp add mdview -- "$HOME/.local/bin/mdview" --mcp
```

| Tool | Arguments | Effect |
| --- | --- | --- |
| `list_documents` | none | List open windows with their IDs, paths, and line counts. |
| `open_document` | `path` | Open or focus an absolute local Markdown path. Returns its ID. |
| `close_document` | `document` | Close by ID. Does not modify the file. |
| `highlight_line` | `document`, `line` | Show the exact source line and scroll to its rendered block. Lines are 1-based. |
| `list_comment` | `document` | Read comments entered in the viewer, with source line and `stale` if that line changed. |

Click a rendered block to select its source line or enter a line number, then choose **Add comment…**. Close the window to discard its comments and highlight. Nothing is written to the Markdown file. There are no app preferences, document history, or saved annotations. The local MCP bridge uses a private temporary Unix socket and serves no HTTP. Configure it only in clients you trust to open local Markdown and read the comments you add.

Supports CommonMark, tables, task lists, strikethrough, and autolinks with light and dark GitHub-style themes. Raw HTML and automatic fetching of linked images are disabled. GitHub-specific services such as issue expansion, math and Mermaid rendering are outside this initial version.
