import UIKit
import WebKit

final class BrowserViewController: UIViewController,
                                   WKNavigationDelegate,
                                   WKUIDelegate,
                                   WKScriptMessageHandler,
                                   UITextFieldDelegate {

    private struct FrameEntry {
        let frame: WKFrameInfo
        let videos: Int
        let playing: Int
    }

    private var webView: WKWebView!
    private let urlField = UITextField()
    private let toolbar = UIToolbar()
    private var frames: [String: FrameEntry] = [:]
    private var urlObservation: NSKeyValueObservation?

    // MARK: - Injected into EVERY frame (including cross-origin embeds)

    private static let injectedJS = #"""
    (function () {
      if (window.__pipInstalled) return;
      window.__pipInstalled = true;

      try {
        Object.defineProperty(HTMLVideoElement.prototype, 'disablePictureInPicture', {
          get: function () { return false; },
          set: function () {},
          configurable: true
        });
      } catch (e) {}

      function fix(v) {
        try {
          v.removeAttribute('disablepictureinpicture');
          v.removeAttribute('disableremoteplayback');
        } catch (e) {}
      }

      function videos() {
        return Array.prototype.slice.call(document.querySelectorAll('video'));
      }

      var lastSig = '';
      function report() {
        var vs = videos();
        vs.forEach(fix);
        var playing = vs.filter(function (v) { return !v.paused && !v.ended; }).length;
        var sig = vs.length + ':' + playing;
        if (sig === lastSig) return;
        lastSig = sig;
        try {
          window.webkit.messageHandlers.frameinfo.postMessage({ videos: vs.length, playing: playing });
        } catch (e) {}
      }

      window.__enterPiP = function () {
        var vs = videos();
        if (!vs.length) return 'none';
        function score(v) { return (v.paused ? 0 : 1e9) + v.offsetWidth * v.offsetHeight; }
        vs.sort(function (a, b) { return score(b) - score(a); });
        var v = vs[0];
        fix(v);
        try {
          if (v.webkitSetPresentationMode) {
            v.webkitSetPresentationMode('picture-in-picture');
            return 'ok';
          }
          if (v.requestPictureInPicture) {
            v.requestPictureInPicture();
            return 'ok';
          }
        } catch (e) {
          return 'error: ' + e;
        }
        return 'unsupported';
      };

      setInterval(report, 1000);
      document.addEventListener('play', report, true);
      document.addEventListener('pause', report, true);
      document.addEventListener('DOMContentLoaded', report);
    })();
    """#

    // MARK: - Setup

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"

        let ucc = WKUserContentController()
        ucc.add(self, name: "frameinfo")
        ucc.addUserScript(WKUserScript(source: BrowserViewController.injectedJS,
                                       injectionTime: .atDocumentStart,
                                       forMainFrameOnly: false))
        config.userContentController = ucc

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true

        urlField.borderStyle = .roundedRect
        urlField.placeholder = "Search or enter website"
        urlField.keyboardType = .webSearch
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no
        urlField.returnKeyType = .go
        urlField.clearButtonMode = .whileEditing
        urlField.delegate = self

        let back = UIBarButtonItem(image: UIImage(systemName: "chevron.backward"),
                                   style: .plain, target: self, action: #selector(goBack))
        let forward = UIBarButtonItem(image: UIImage(systemName: "chevron.forward"),
                                      style: .plain, target: self, action: #selector(goForward))
        let reload = UIBarButtonItem(barButtonSystemItem: .refresh,
                                     target: self, action: #selector(reloadPage))
        let flex = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let embed = UIBarButtonItem(title: "Embed", style: .plain,
                                    target: self, action: #selector(openEmbed))
        let pip = UIBarButtonItem(title: "PiP", style: .done,
                                  target: self, action: #selector(enterPiP))
        toolbar.items = [back, forward, reload, flex, embed, pip]

        [urlField, webView, toolbar].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }

        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            urlField.topAnchor.constraint(equalTo: g.topAnchor, constant: 6),
            urlField.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 10),
            urlField.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -10),
            urlField.heightAnchor.constraint(equalToConstant: 38),

            webView.topAnchor.constraint(equalTo: urlField.bottomAnchor, constant: 6),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: toolbar.topAnchor),

            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbar.bottomAnchor.constraint(equalTo: g.bottomAnchor)
        ])

        urlObservation = webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
            guard let self = self, !self.urlField.isFirstResponder else { return }
            self.urlField.text = wv.url?.absoluteString
        }

        load("https://www.google.com")
    }

    // MARK: - Actions

    @objc private func goBack() { webView.goBack() }
    @objc private func goForward() { webView.goForward() }
    @objc private func reloadPage() { webView.reload() }

    @objc private func enterPiP() {
        let entries = Array(frames.values)
        if entries.isEmpty {
            toast("No video found. Start playing it first.")
            return
        }
        let active = entries.filter { $0.playing > 0 }
        let targets = active.isEmpty ? entries : active
        let js = "window.__enterPiP ? window.__enterPiP() : 'no-script'"
        for entry in targets {
            webView.evaluateJavaScript(js, in: entry.frame, in: .page) { _ in }
        }
    }

    /// Fallback: load the biggest embedded player (iframe) as its own page.
    @objc private func openEmbed() {
        let js = """
        (function(){
          var f = [].slice.call(document.querySelectorAll('iframe'))
            .sort(function(a,b){ return b.offsetWidth*b.offsetHeight - a.offsetWidth*a.offsetHeight; })[0];
          return (f && f.src) ? f.src : '';
        })()
        """
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            if let s = result as? String, !s.isEmpty, let url = URL(string: s) {
                self?.webView.load(URLRequest(url: url))
            } else {
                self?.toast("No embedded player found")
            }
        }
    }

    // MARK: - Loading

    private func load(_ input: String) {
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }

        var url: URL?
        if t.hasPrefix("http://") || t.hasPrefix("https://") {
            url = URL(string: t)
        } else if t.contains(".") && !t.contains(" ") {
            url = URL(string: "https://" + t)
        }
        if url == nil {
            var c = URLComponents(string: "https://duckduckgo.com/")!
            c.queryItems = [URLQueryItem(name: "q", value: t)]
            url = c.url
        }
        if let url = url {
            webView.load(URLRequest(url: url))
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        load(textField.text ?? "")
        return true
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "frameinfo",
              let body = message.body as? [String: Any] else { return }
        let videos = body["videos"] as? Int ?? 0
        let playing = body["playing"] as? Int ?? 0
        let frame = message.frameInfo
        let key = "\(frame.isMainFrame)|\(frame.request.url?.absoluteString ?? "")"
        if videos > 0 {
            frames[key] = FrameEntry(frame: frame, videos: videos, playing: playing)
        } else {
            frames.removeValue(forKey: key)
        }
    }

    // MARK: - WKNavigationDelegate / WKUIDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        frames.removeAll()
    }

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Only follow real link taps; ignore script-opened popups/ads.
        if navigationAction.targetFrame == nil,
           navigationAction.navigationType == .linkActivated {
            webView.load(navigationAction.request)
        }
        return nil
    }

    // MARK: - Tiny toast

    private func toast(_ text: String) {
        let label = UILabel()
        label.text = "  \(text)  "
        label.backgroundColor = UIColor.black.withAlphaComponent(0.8)
        label.textColor = .white
        label.font = .systemFont(ofSize: 14)
        label.layer.cornerRadius = 10
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: toolbar.topAnchor, constant: -16),
            label.heightAnchor.constraint(equalToConstant: 34)
        ])
        UIView.animate(withDuration: 0.3, delay: 2.0, options: [], animations: {
            label.alpha = 0
        }, completion: { _ in
            label.removeFromSuperview()
        })
    }
}
