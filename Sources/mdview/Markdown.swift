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
        :root{color-scheme:light dark;--bg:#fff;--fg:#1f2328;--muted:#59636e;--line:#d1d9e0;--sub:#f6f8fa;--link:#0969da;--mark:#fff8c5;--edge:#bf8700}
        @media(prefers-color-scheme:dark){:root{--bg:#0d1117;--fg:#f0f6fc;--muted:#9198a1;--line:#3d444d;--sub:#151b23;--link:#4493f8;--mark:#3b2e0f;--edge:#d29922}}
        body{background:var(--bg);color:var(--fg);margin:0;font:16px/1.55 -apple-system,BlinkMacSystemFont,sans-serif}
        main{max-width:960px;margin:auto;padding:34px 44px;overflow-wrap:anywhere}
        h1,h2{border-bottom:1px solid var(--line);padding-bottom:.25em}h1{font-size:2em}h2{font-size:1.5em}
        h1,h2,h3,h4,h5,h6{margin:24px 0 16px;line-height:1.25}
        p,ul,ol,pre,blockquote,table{margin:0 0 16px}li+li{margin-top:.2em}
        a{color:var(--link)}blockquote{border-left:4px solid var(--line);padding:0 1em;color:var(--muted)}
        code,pre{font:0.88em/1.5 ui-monospace,SFMono-Regular,monospace}
        code,pre{background:var(--sub);border-radius:6px}code{padding:.18em .35em}
        pre{padding:16px;overflow:auto}pre code{padding:0;font-size:inherit}
        table{border-collapse:collapse;display:block;overflow:auto;width:max-content;max-width:100%}
        th,td{border:1px solid var(--line);padding:5px 12px}tr:nth-child(even){background:var(--sub)}
        img{max-width:100%}hr{border:0;border-top:1px solid var(--line);margin:24px 0}
        .mdview-highlight{background:var(--mark);outline:1px solid var(--edge);outline-offset:2px;scroll-margin:28px}
        .mdview-code-line{display:block;min-height:1.5em}
        </style></head><body><main>\#(rendered)</main>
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
        document.addEventListener('click', event => {
          if (event.target.closest('a')) return;
          const block = event.target.closest('[data-sourcepos]');
          if (block) window.webkit.messageHandlers.pickLine.postMessage(source(block)?.[0]);
        });
        let pending;
        document.addEventListener('scroll', () => {
          clearTimeout(pending);
          pending = setTimeout(() => window.webkit.messageHandlers.scrollPosition.postMessage(scrollY), 80);
        }, {passive:true});
        function showLine(line, scroll) {
          document.querySelector('.mdview-highlight')?.classList.remove('mdview-highlight');
          let best = null, width = Infinity;
          for (const el of nodes) {
            const p = source(el);
            if (p && p[0] <= line && line <= p[1] && p[1]-p[0] <= width) {
              best = el; width = p[1]-p[0];
            }
          }
          if (!best) return;
          best.classList.add('mdview-highlight');
          if (scroll) best.scrollIntoView({block:'center'});
        }
        </script></body></html>
        """#
    }
}
