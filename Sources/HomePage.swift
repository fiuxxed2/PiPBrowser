import WebKit

/// The built-in home screen, served at pipbrowser://home.
/// It is rebuilt on every load, so recents and bookmarks stay current.
final class HomePage: NSObject, WKURLSchemeHandler {
    static let scheme = "pipbrowser"
    static let address = "pipbrowser://home"

    static func isHome(_ urlString: String) -> Bool {
        urlString.hasPrefix(scheme + "://")
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else { return }
        let data = Data(HomePage.html().utf8)
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "text/html; charset=utf-8",
                                                      "Cache-Control": "no-store"])!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    // The page is delivered all at once, so there is nothing to cancel.
    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func row(title: String, url: String) -> String {
        let host = URL(string: url)?.host ?? url
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let name = title.isEmpty ? site : title
        let letter = String(site.prefix(1)).uppercased()
        return """
        <a class="row" href="\(escape(url))"><i>\(escape(letter))</i>\
        <span><b>\(escape(name))</b><small>\(escape(site))</small></span></a>
        """
    }

    private static func section(_ heading: String, _ rows: [String], empty: String) -> String {
        let body = rows.isEmpty ? "<p class=\"empty\">\(empty)</p>" : rows.joined()
        return "<h2>\(heading)</h2><div class=\"card\">\(body)</div>"
    }

    static func html() -> String {
        var seen = Set<String>()
        let recent = Store.shared.history
            .filter { seen.insert($0.url).inserted }
            .prefix(4)
            .map { row(title: $0.title, url: $0.url) }
        let saved = Store.shared.bookmarks
            .prefix(6)
            .map { row(title: $0.title, url: $0.url) }

        return template
            .replacingOccurrences(of: "{{SECTIONS}}", with:
                section("Recently visited", Array(recent), empty: "Sites you visit will show up here.")
                + section("Bookmarks", Array(saved), empty: "Add one from the menu at the bottom right."))
    }

    private static let template = #"""
    <!doctype html>
    <html>
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>Home</title>
    <style>
      :root { color-scheme: light dark; --bg: #f6f4fb; --card: #ffffff; --text: #24212e;
              --soft: #777286; --line: #ece8f5; --purple: #7c4dff; }
      @media (prefers-color-scheme: dark) {
        :root { --bg: #121018; --card: #1c1925; --text: #efedf6;
                --soft: #9b96ab; --line: #2a2636; --purple: #a98bff; }
      }
      * { box-sizing: border-box; margin: 0; padding: 0; }
      body { background: var(--bg); color: var(--text); font-family: -apple-system, system-ui, sans-serif;
             padding: 48px 18px 32px; max-width: 560px; margin: 0 auto; }
      h1 { font-family: ui-rounded, -apple-system, system-ui, sans-serif; font-size: 40px; font-weight: 800;
           letter-spacing: -1px; text-align: center; color: var(--purple); }
      .tag { text-align: center; color: var(--soft); font-size: 15px; line-height: 1.45;
             margin: 8px auto 24px; max-width: 300px; }
      input { width: 100%; height: 50px; border-radius: 25px; border: 1px solid var(--line);
              background: var(--card); color: var(--text); font-size: 16px; padding: 0 20px;
              outline: none; -webkit-appearance: none; }
      input:focus { border-color: var(--purple); }
      h2 { font-size: 13px; font-weight: 600; color: var(--soft); margin: 26px 6px 8px; }
      a { color: inherit; text-decoration: none; -webkit-tap-highlight-color: transparent; }
      .card { background: var(--card); border-radius: 18px; overflow: hidden; }
      .row { display: flex; align-items: center; gap: 12px; padding: 11px 14px; }
      .row + .row { border-top: 1px solid var(--line); }
      .row:active { background: var(--line); }
      i { flex: none; width: 34px; height: 34px; border-radius: 11px; display: flex; align-items: center;
          justify-content: center; font-style: normal; font-weight: 700; color: var(--purple);
          background: var(--line); }
      .row span { min-width: 0; }
      b, small { display: block; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
      b { font-size: 15px; font-weight: 500; }
      small { font-size: 12px; color: var(--soft); }
      .empty { color: var(--soft); font-size: 14px; padding: 15px; text-align: center; }
      .apps { display: grid; grid-template-columns: repeat(4, 1fr); gap: 8px; }
      .apps a { text-align: center; font-size: 12px; color: var(--soft); }
      .apps i { width: 54px; height: 54px; border-radius: 18px; margin: 0 auto 6px; font-size: 22px;
                background: var(--card); }
    </style>
    </head>
    <body>
      <h1>PiP Browser</h1>
      <p class="tag">Pop videos into a floating window and keep them playing while you use other apps.</p>
      <form action="https://www.google.com/search" method="get">
        <input type="search" name="q" placeholder="Search Google" autocomplete="off"
               autocapitalize="none" enterkeyhint="search">
      </form>
      {{SECTIONS}}
      <h2>Quick links</h2>
      <div class="apps">
        <a href="https://www.google.com"><i>G</i>Google</a>
        <a href="https://www.bing.com"><i>B</i>Bing</a>
        <a href="https://search.brave.com"><i>B</i>Brave</a>
        <a href="https://www.youtube.com"><i>Y</i>YouTube</a>
      </div>
    </body>
    </html>
    """#
}
