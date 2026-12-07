import Foundation
import cmark_gfm
import cmark_gfm_extensions

enum Markdown {
    private static let register: Void = cmark_gfm_core_extensions_ensure_registered()

    static func render(_ source: String) -> String {
        _ = register
        let options = CMARK_OPT_SOURCEPOS | CMARK_OPT_VALIDATE_UTF8
        guard let parser = cmark_parser_new(options) else { return "" }
        defer { cmark_parser_free(parser) }
        for name in ["table", "strikethrough", "autolink", "tagfilter", "tasklist"] {
            if let extensionType = cmark_find_syntax_extension(name) {
                _ = cmark_parser_attach_syntax_extension(parser, extensionType)
            }
        }
        source.withCString { cmark_parser_feed(parser, $0, source.utf8.count) }
        guard let node = cmark_parser_finish(parser) else { return "" }
        defer { cmark_node_free(node) }
        // Do not enable CMARK_OPT_UNSAFE. Markdown is input, not executable HTML.
        guard let html = cmark_render_html(node, options, cmark_parser_get_syntax_extensions(parser))
        else { return "" }
        defer { free(html) }
        return String(cString: html)
    }

    static func page(_ rendered: String) -> String {
        #"""
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'">
        <style>
        :root{color-scheme:light dark;--bg:#fff;--fg:#1f2328;--muted:#59636e;--line:#d1d9e0;--sub:#f6f8fa;--link:#0969da;--mark:#fff8c5;--edge:#bf8700;--check:#1a7f37}
        @media(prefers-color-scheme:dark){:root{--bg:#0d1117;--fg:#f0f6fc;--muted:#9198a1;--line:#3d444d;--sub:#151b23;--link:#4493f8;--mark:#3b2e0f;--edge:#d29922;--check:#238636}}
        body{background:var(--bg);color:var(--fg);margin:0;font:16px/1.55 -apple-system,BlinkMacSystemFont,sans-serif}
        main{max-width:960px;margin:auto;padding:34px 44px;overflow-wrap:anywhere}
        h1,h2{border-bottom:1px solid var(--line);padding-bottom:.25em}h1{font-size:2em}h2{font-size:1.5em}
        h1,h2,h3,h4,h5,h6{margin:24px 0 16px;line-height:1.25}
        p,ul,ol,pre,blockquote,table{margin:0 0 16px}li+li{margin-top:.2em}
        li:has(>input[type="checkbox"]),li:has(>p:first-child>input[type="checkbox"]){list-style:none}
        main input[type="checkbox"]{appearance:none;display:inline-block;box-sizing:border-box;inline-size:15px;block-size:15px;opacity:1;border:1px solid var(--muted);border-radius:4px;background-color:var(--bg);margin:0 .46em 0 -1.4em;vertical-align:-2px}
        main input[type="checkbox"]:checked{border-color:var(--check);background:var(--check) center/12px 12px no-repeat url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Cpath d='M3.5 8.2 6.5 11.2 12.5 5.2' fill='none' stroke='white' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E")}
        a{color:var(--link)}blockquote{border-left:4px solid var(--line);padding:0 1em;color:var(--muted)}
        code,pre{font:0.88em/1.5 ui-monospace,SFMono-Regular,monospace}
        code,pre{background:var(--sub);border-radius:6px}code{padding:.18em .35em}
        pre{padding:16px;overflow:auto}pre code{padding:0;font-size:inherit}
        table{border-collapse:collapse;display:block;overflow:auto;width:max-content;max-width:100%}
        th,td{border:1px solid var(--line);padding:5px 12px}tr:nth-child(even){background:var(--sub)}
        img{max-width:100%}hr{border:0;border-top:1px solid var(--line);margin:24px 0}
        .mdview-highlight{background:var(--mark);outline:1px solid var(--edge);outline-offset:2px;scroll-margin:28px}
        .mdview-code-line{display:block;min-height:1.5em}
        .annotation{position:absolute;z-index:1;font:13px/1.45 -apple-system,BlinkMacSystemFont,sans-serif;border:1px solid var(--line);border-radius:8px;background:var(--sub);color:var(--fg);box-shadow:0 3px 12px #0002}
        .annotation[hidden]{display:none}
        #suggest{padding:4px 9px;cursor:pointer}
        #composer,.comment{width:min(260px,75vw);padding:10px;overflow-wrap:anywhere}
        .comment{white-space:pre-wrap;border-left:3px solid var(--edge)}
        .comment::before{content:"";position:absolute;left:-7px;top:10px;border-width:5px 7px 5px 0;border-style:solid;border-color:transparent var(--edge) transparent transparent}
        #composer textarea{box-sizing:border-box;width:100%;min-height:68px;resize:vertical;font:inherit;color:inherit;background:var(--bg);border:1px solid var(--line);border-radius:4px;padding:6px}
        #composer .actions{display:flex;justify-content:flex-end;gap:6px;margin-top:4px}
        button{font:inherit;color:var(--fg);cursor:pointer}
        ::highlight(mdview-comments){background-color:var(--mark);text-decoration:underline dotted var(--edge)}
        </style></head><body><main>\#(rendered)</main>
        <aside id="comments" aria-label="Comments"></aside>
        <button id="suggest" class="annotation" hidden type="button">Add comment</button>
        <form id="composer" class="annotation" hidden><textarea aria-label="Comment" placeholder="Comment for the AI" required></textarea><div class="actions"><button type="button" id="cancel">Cancel</button><button type="submit">Add</button></div></form>
        <script>
        const source = e => {
          const m = /^(\d+):\d+-(\d+):\d+$/.exec(e.dataset.sourcepos || '');
          return m ? [+m[1], +m[2]] : null;
        };
        const nodes = Array.from(document.querySelectorAll('[data-sourcepos]'));
        for (const pre of document.querySelectorAll('pre[data-sourcepos]')) {
          const code = pre.querySelector('code');
          if (!code) continue;
          const start = source(pre)?.[0];
          // cmark gives fenced and indented blocks the same HTML shape. Only
          // subdivide blocks whose source span proves there are two fence lines.
          const lines = code.textContent.replace(/\n$/, '').split('\n');
          if (source(pre)?.[1] - start + 1 !== lines.length + 2) continue;
          code.replaceChildren(...lines.map((text, i) => {
            const span = document.createElement('span');
            span.className = 'mdview-code-line';
            span.dataset.sourcepos = (start+i+1)+':1-'+(start+i+1)+':1';
            span.textContent = text;
            nodes.push(span);
            return span;
          }));
        }
        const main = document.querySelector('main');
        const comments = document.querySelector('#comments');
        const suggest = document.querySelector('#suggest');
        const composer = document.querySelector('#composer');
        const editor = composer.querySelector('textarea');
        let draft = null;
        let savedNotes = [];
        const element = n => n.nodeType === Node.ELEMENT_NODE ? n : n.parentElement;
        function selectionAnchor() {
          const selection = getSelection();
          if (!selection.rangeCount || selection.isCollapsed) return null;
          const range = selection.getRangeAt(0);
          const start = element(range.startContainer)?.closest('[data-sourcepos]');
          const end = element(range.endContainer)?.closest('[data-sourcepos]');
          if (!start || !end || !main.contains(start) || !main.contains(end)) return null;
          const quote = range.toString();
          if (!quote.trim()) return null;
          const earlier = range.cloneRange();
          earlier.selectNodeContents(start);
          earlier.setEnd(range.startContainer, range.startOffset);
          const offset = earlier.toString().length;
          const full = start.textContent;
          let occurrence = 0;
          for (let at = full.indexOf(quote); at >= 0 && at < offset; at = full.indexOf(quote, at + quote.length)) occurrence++;
          return {range: range.cloneRange(), quote, line: source(start)[0], endLine: source(end)[0], occurrence, startPosition:start.dataset.sourcepos, endPosition:end.dataset.sourcepos};
        }
        function place(box, rect, below = false) {
          const width = box.getBoundingClientRect().width;
          const side = rect.right + width + 24 <= innerWidth;
          const x = below || !side ? rect.left : rect.right + 14;
          box.style.left = (scrollX + Math.max(16, Math.min(x, innerWidth - width - 16))) + 'px';
          box.style.top = (scrollY + (below || !side ? rect.bottom + 4 : rect.top)) + 'px';
        }
        document.addEventListener('selectionchange', () => {
          if (!composer.hidden) return;
          draft = selectionAnchor();
          suggest.hidden = !draft;
          if (draft) place(suggest, draft.range.getBoundingClientRect(), true);
        });
        suggest.addEventListener('pointerdown', event => event.preventDefault());
        suggest.addEventListener('click', () => {
          if (!draft) return;
          suggest.hidden = true;
          composer.hidden = false;
          place(composer, draft.range.getBoundingClientRect());
          editor.focus();
        });
        function cancelComment() {
          composer.hidden = true;
          suggest.hidden = true;
          editor.value = '';
          draft = null;
          getSelection().removeAllRanges();
        }
        document.querySelector('#cancel').addEventListener('click', cancelComment);
        composer.addEventListener('keydown', event => {
          if (event.key === 'Escape') { event.stopPropagation(); cancelComment(); }
          if (event.key === 'Enter' && (event.metaKey || event.ctrlKey)) { event.preventDefault(); composer.requestSubmit(); }
        });
        composer.addEventListener('submit', event => {
          event.preventDefault();
          if (!draft || !editor.value.trim()) return;
          const {line, endLine, quote, occurrence, startPosition, endPosition} = draft;
          window.webkit.messageHandlers.addComment.postMessage({line, endLine, quote, occurrence, startPosition, endPosition, text: editor.value});
          cancelComment();
        });
        function smallestBlock(line) {
          let best = null, width = Infinity;
          for (const el of nodes) {
            const p = source(el);
            if (p && p[0] <= line && line <= p[1] && p[1]-p[0] <= width) {
              best = el; width = p[1]-p[0];
            }
          }
          return best;
        }
        function matchSelection(note, block) {
          if (!block) return null;
          const end = nodes.find(el => el.dataset.sourcepos === note.end_position) || smallestBlock(note.end_line) || block;
          const span = document.createRange();
          span.setStartBefore(block);
          span.setEndAfter(end);
          const walker = document.createTreeWalker(main, NodeFilter.SHOW_TEXT);
          const pieces = [];
          let text = '', n;
          while ((n = walker.nextNode())) {
            if (span.intersectsNode(n)) {
              pieces.push({node:n, offset:text.length});
              text += n.textContent;
            }
          }
          let at = text.indexOf(note.selection);
          for (let i = 0; at >= 0 && i < note.occurrence; ++i) at = text.indexOf(note.selection, at + note.selection.length);
          if (at < 0) return null;
          const last = at + note.selection.length - 1;
          let start, finish;
          for (const piece of pieces) {
            if (piece.offset <= at) start = piece;
            if (piece.offset <= last) finish = piece;
          }
          if (!start || !finish) return null;
          const range = document.createRange();
          range.setStart(start.node, at - start.offset);
          range.setEnd(finish.node, last - finish.offset + 1);
          return range;
        }
        function showComments(notes) {
          savedNotes = notes;
          comments.replaceChildren();
          const ranges = [];
          for (const note of notes) {
            const block = nodes.find(el => el.dataset.sourcepos === note.start_position) || smallestBlock(note.line) || main;
            const range = matchSelection(note, block);
            if (range) ranges.push(range);
            const bubble = document.createElement('div');
            bubble.className = 'annotation comment';
            bubble.textContent = note.text;
            if (note.stale || !range) bubble.title = 'The source around this selection has changed.';
            comments.append(bubble);
            place(bubble, range ? Array.from(range.getClientRects()).at(-1) || range.getBoundingClientRect() : block.getBoundingClientRect());
            for (const previous of Array.from(comments.children).slice(0, -1)) {
              const a = bubble.getBoundingClientRect(), b = previous.getBoundingClientRect();
              if (a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom) {
                bubble.style.top = (scrollY + b.bottom + 6) + 'px';
              }
            }
          }
          if (globalThis.Highlight && CSS.highlights) CSS.highlights.set('mdview-comments', new Highlight(...ranges));
        }
        addEventListener('resize', () => showComments(savedNotes));
        let pending;
        document.addEventListener('scroll', () => {
          clearTimeout(pending);
          pending = setTimeout(() => window.webkit.messageHandlers.scrollPosition.postMessage(scrollY), 80);
        }, {passive:true});
        function showLine(line, scroll) {
          document.querySelector('.mdview-highlight')?.classList.remove('mdview-highlight');
          const best = smallestBlock(line) || nodes.find(el => source(el)?.[0] > line) || nodes.at(-1);
          if (!best) return;
          best.classList.add('mdview-highlight');
          if (scroll) best.scrollIntoView({block:'center'});
        }
        </script></body></html>
        """#
    }
}
