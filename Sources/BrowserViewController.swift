import UIKit
import WebKit
import AVFoundation

final class BrowserViewController: UIViewController {

    // MARK: - State

    private var tabs: [Tab] = [Tab(urlString: "")]
    private var activeIndex = 0
    private var activeTab: Tab { tabs[activeIndex] }
    private var lastActivatedTab: Tab?

    private let contentController = WKUserContentController()
    private var adRuleList: WKContentRuleList?

    private var muted = Store.shared.muted
    private var lastNoBoostToast = Date.distantPast
    private var lastResume = Date.distantPast

    // MARK: - UI

    private let urlField = UITextField()
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let container = UIView()
    private let toolbar = UIStackView()
    private let backButton = UIButton(type: .system)
    private let forwardButton = UIButton(type: .system)
    private let tabsButton = UIButton(type: .system)
    private let boostButton = UIButton(type: .system)
    private let muteButton = UIButton(type: .system)
    private let pipButton = UIButton(type: .system)
    private let moreButton = UIButton(type: .system)

    private let boostPanel = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let boostSlider = UISlider()
    private let boostLabel = UILabel()

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        contentController.add(self, name: "frameinfo")
        contentController.add(self, name: "debuglog")
        rebuildScripts()
        buildUI()

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(appWillResignActive),
                       name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(appDidEnterBackground),
                       name: UIApplication.didEnterBackgroundNotification, object: nil)

        let extensions = ExtensionManager.shared
        extensions.tabsProvider = { [weak self] in self?.tabs ?? [] }
        extensions.activeTabProvider = { [weak self] in
            guard let self = self, self.tabs.indices.contains(self.activeIndex) else { return nil }
            return self.activeTab
        }

        setupAdBlock {
            extensions.loadAll { [weak self] in
                self?.restoreSession()
            }
        }
    }

    private func rebuildScripts() {
        contentController.removeAllUserScripts()
        contentController.addUserScript(WKUserScript(source: WebScripts.main,
                                                     injectionTime: .atDocumentStart,
                                                     forMainFrameOnly: false))
        contentController.addUserScript(WKUserScript(source: audioModeScript,
                                                     injectionTime: .atDocumentStart,
                                                     forMainFrameOnly: false))
        if Store.shared.adBlockEnabled {
            contentController.addUserScript(WKUserScript(source: WebScripts.popupBlocker,
                                                         injectionTime: .atDocumentStart,
                                                         forMainFrameOnly: false))
            contentController.addUserScript(WKUserScript(source: WebScripts.youtubeAds,
                                                         injectionTime: .atDocumentStart,
                                                         forMainFrameOnly: false))
        }
    }

    private static let audioModes = ["ambient", "transient", "auto"]

    private var audioModeScript: String {
        let type = Self.audioModes[Store.shared.audioMode]
        return "try { if (navigator.audioSession) navigator.audioSession.type = '\(type)'; } catch (e) {}"
    }

    @objc private func audioModeChanged(_ sender: UISegmentedControl) {
        Store.shared.audioMode = sender.selectedSegmentIndex
        rebuildScripts()
        for tab in tabs {
            tab.webView?.evaluateJavaScript(audioModeScript) { _, _ in }
            for entry in tab.frames.values {
                tab.webView?.evaluateJavaScript(audioModeScript, in: entry.frame, in: .page) { _ in }
            }
        }
        toast("Reload the page, then press play")
    }

    private func setupAdBlock(then completion: @escaping () -> Void) {
        guard Store.shared.adBlockEnabled else {
            completion()
            return
        }
        AdBlock.compile { [weak self] list in
            self?.adRuleList = list
            if let list = list { self?.contentController.add(list) }
            completion()
        }
    }

    private func setAdBlock(_ on: Bool) {
        Store.shared.adBlockEnabled = on
        rebuildScripts()
        contentController.removeAllContentRuleLists()
        if on {
            if let list = adRuleList {
                contentController.add(list)
            } else {
                AdBlock.compile { [weak self] list in
                    self?.adRuleList = list
                    if let list = list { self?.contentController.add(list) }
                }
            }
        }
        toast(on ? "Blocker on. Reload the page." : "Blocker off. Reload the page.")
    }

    // MARK: - UI construction

    private func buildUI() {
        // URL field
        urlField.backgroundColor = .secondarySystemBackground
        urlField.layer.cornerRadius = 12
        urlField.font = .systemFont(ofSize: 16)
        urlField.textAlignment = .center
        urlField.placeholder = "Search or enter website"
        urlField.keyboardType = .webSearch
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no
        urlField.returnKeyType = .go
        urlField.clearButtonMode = .whileEditing
        urlField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        urlField.leftViewMode = .always
        urlField.delegate = self

        progressView.isHidden = true

        buildToolbar()

        // Boost panel
        boostPanel.layer.cornerRadius = 16
        boostPanel.clipsToBounds = true
        boostPanel.isHidden = true

        boostLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        boostLabel.text = "Volume boost: 100%"
        boostLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let resetButton = UIButton(type: .system)
        resetButton.setTitle("Reset", for: .normal)
        resetButton.addTarget(self, action: #selector(resetBoost), for: .touchUpInside)

        boostSlider.minimumValue = 0
        boostSlider.maximumValue = 3
        boostSlider.value = 1
        boostSlider.addTarget(self, action: #selector(boostChanged), for: .valueChanged)

        let header = UIStackView(arrangedSubviews: [boostLabel, resetButton])
        header.axis = .horizontal
        header.distribution = .fill

        let modeLabel = UILabel()
        modeLabel.text = "Other apps"
        modeLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        let modeControl = UISegmentedControl(items: ["Mix", "Quieter", "Normal"])
        modeControl.selectedSegmentIndex = Store.shared.audioMode
        modeControl.addTarget(self, action: #selector(audioModeChanged(_:)), for: .valueChanged)

        let stack = UIStackView(arrangedSubviews: [header, boostSlider, modeLabel, modeControl])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        boostPanel.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: boostPanel.contentView.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: boostPanel.contentView.bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: boostPanel.contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: boostPanel.contentView.trailingAnchor, constant: -16)
        ])

        // Layout
        [urlField, progressView, container, toolbar, boostPanel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            urlField.topAnchor.constraint(equalTo: g.topAnchor, constant: 6),
            urlField.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 12),
            urlField.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -12),
            urlField.heightAnchor.constraint(equalToConstant: 40),

            progressView.topAnchor.constraint(equalTo: urlField.bottomAnchor, constant: 4),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressView.heightAnchor.constraint(equalToConstant: 2),

            container.topAnchor.constraint(equalTo: progressView.bottomAnchor),
            container.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: toolbar.topAnchor),

            toolbar.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 8),
            toolbar.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -8),
            toolbar.bottomAnchor.constraint(equalTo: g.bottomAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 52),

            boostPanel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            boostPanel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            boostPanel.bottomAnchor.constraint(equalTo: toolbar.topAnchor, constant: -8)
        ])
    }

    /// Seven buttons that always share the width equally, on any screen or rotation.
    private func buildToolbar() {
        func setUp(_ button: UIButton, _ symbol: String, _ action: Selector) {
            button.setImage(UIImage(systemName: symbol), for: .normal)
            button.addTarget(self, action: action, for: .touchUpInside)
        }
        setUp(backButton, "chevron.backward", #selector(goBack))
        setUp(forwardButton, "chevron.forward", #selector(goForward))
        setUp(tabsButton, "1.square", #selector(showTabs))
        setUp(boostButton, "slider.horizontal.3", #selector(toggleBoostPanel))
        muteButton.setImage(muteImage(), for: .normal)
        muteButton.addTarget(self, action: #selector(toggleMute), for: .touchUpInside)

        pipButton.setTitle("PiP", for: .normal)
        pipButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        pipButton.setTitleColor(.white, for: .normal)
        pipButton.backgroundColor = .systemBlue
        pipButton.layer.cornerRadius = 17
        pipButton.addTarget(self, action: #selector(pipTapped), for: .touchUpInside)

        moreButton.setImage(UIImage(systemName: "ellipsis.circle"), for: .normal)
        moreButton.menu = makeMenu()
        moreButton.showsMenuAsPrimaryAction = true

        toolbar.axis = .horizontal
        toolbar.distribution = .fillEqually
        toolbar.alignment = .center
        toolbar.spacing = 4
        for button in [backButton, forwardButton, tabsButton, boostButton,
                       muteButton, pipButton, moreButton] {
            button.heightAnchor.constraint(equalToConstant: button === pipButton ? 34 : 44).isActive = true
            toolbar.addArrangedSubview(button)
        }
    }

    private func muteImage() -> UIImage? {
        UIImage(systemName: muted ? "speaker.slash.fill" : "speaker.fill")
    }

    // MARK: - More menu

    private func makeMenu() -> UIMenu {
        let deferred = UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.menuElements() ?? [])
        }
        return UIMenu(children: [deferred])
    }

    private func menuElements() -> [UIMenuElement] {
        let url = currentURLString
        let isBookmarked = Store.shared.bookmarks.contains { $0.url == url }

        let bookmark = UIAction(title: isBookmarked ? "Remove Bookmark" : "Add Bookmark",
                                image: UIImage(systemName: isBookmarked ? "bookmark.slash" : "bookmark")) { [weak self] _ in
            self?.toggleBookmark()
        }
        let library = UIAction(title: "Bookmarks & History",
                               image: UIImage(systemName: "book")) { [weak self] _ in
            self?.showLibrary()
        }
        let newTabAction = UIAction(title: "New Tab",
                                    image: UIImage(systemName: "plus.square")) { [weak self] _ in
            self?.newTab()
        }
        let home = UIAction(title: "Go Home",
                            image: UIImage(systemName: "house")) { [weak self] _ in
            self?.navigate(to: Store.shared.homeURL)
        }
        let setHome = UIAction(title: "Set Current Page as Home",
                               image: UIImage(systemName: "house.fill")) { [weak self] _ in
            guard let self = self else { return }
            Store.shared.homeURL = self.currentURLString
            self.toast("Home page saved")
        }
        let embed = UIAction(title: "Open Embedded Player",
                             image: UIImage(systemName: "rectangle.on.rectangle")) { [weak self] _ in
            self?.openEmbed()
        }
        let adBlock = UIAction(title: "Ad & Popup Blocker",
                               state: Store.shared.adBlockEnabled ? .on : .off) { [weak self] _ in
            self?.setAdBlock(!Store.shared.adBlockEnabled)
        }
        let autoPiP = UIAction(title: "Auto-PiP When Leaving App",
                               state: Store.shared.autoPiPEnabled ? .on : .off) { [weak self] _ in
            Store.shared.autoPiPEnabled.toggle()
            self?.toast(Store.shared.autoPiPEnabled ? "Auto-PiP on" : "Auto-PiP off")
        }

        let extensionsItem = UIAction(title: "Extensions",
                                      image: UIImage(systemName: "puzzlepiece.extension")) { [weak self] _ in
            self?.showExtensions()
        }

        let debug = UIAction(title: "Debug Log",
                             image: UIImage(systemName: "ladybug")) { [weak self] _ in
            self?.present(UINavigationController(rootViewController: DebugLogViewController()),
                          animated: true)
        }

        return [
            UIMenu(options: .displayInline, children: [bookmark, library]),
            UIMenu(options: .displayInline, children: [newTabAction, home, setHome]),
            UIMenu(options: .displayInline, children: [embed, adBlock, autoPiP, extensionsItem, debug])
        ]
    }

    private func showExtensions() {
        let lines = ExtensionManager.shared.report
        let alert = UIAlertController(title: "Extensions",
                                      message: lines.isEmpty ? "None loaded." : lines.joined(separator: "\n"),
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    private func toggleBookmark() {
        var list = Store.shared.bookmarks
        let url = currentURLString
        guard !HomePage.isHome(url) else { return }
        if let i = list.firstIndex(where: { $0.url == url }) {
            list.remove(at: i)
            toast("Bookmark removed")
        } else {
            list.insert(Bookmark(title: activeTab.displayTitle, url: url), at: 0)
            toast("Bookmarked")
        }
        Store.shared.bookmarks = list
    }

    private func showLibrary() {
        let vc = BookmarksViewController()
        vc.onOpen = { [weak self] url in self?.navigate(to: url) }
        present(UINavigationController(rootViewController: vc), animated: true)
    }

    // MARK: - Tabs

    private var currentURLString: String {
        activeTab.webView?.url?.absoluteString ?? activeTab.urlString
    }

    private func isActive(_ tab: Tab) -> Bool {
        tabs.indices.contains(activeIndex) && tabs[activeIndex] === tab
    }

    private func restoreSession() {
        if let s = Store.shared.session, !s.tabs.isEmpty {
            tabs = s.tabs.map { Tab(urlString: $0.url.isEmpty ? Store.shared.homeURL : $0.url, title: $0.title) }
            activeIndex = min(max(s.activeIndex, 0), tabs.count - 1)
        } else {
            tabs = [Tab(urlString: Store.shared.homeURL)]
            activeIndex = 0
        }
        showActiveTab()
    }

    private func saveSession() {
        guard !tabs.isEmpty, tabs.contains(where: { !$0.urlString.isEmpty }) else { return }
        let saved = tabs.map {
            SavedTab(url: $0.webView?.url?.absoluteString ?? $0.urlString, title: $0.title)
        }
        Store.shared.session = SavedSession(tabs: saved, activeIndex: activeIndex)
    }

    private func newTab(urlString: String? = nil) {
        let tab = Tab(urlString: urlString ?? Store.shared.homeURL)
        tabs.append(tab)
        activeIndex = tabs.count - 1
        showActiveTab()
    }

    private func makeConfiguration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"
        config.userContentController = contentController
        config.webExtensionController = ExtensionManager.shared.controller
        config.setURLSchemeHandler(HomePage(), forURLScheme: HomePage.scheme)
        return config
    }

    @discardableResult
    private func ensureWebView(for tab: Tab) -> WKWebView {
        if let existing = tab.webView { return existing }
        let wv = WKWebView(frame: .zero, configuration: makeConfiguration())
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        wv.scrollView.refreshControl = refresh

        tab.webView = wv
        observe(tab, wv)
        ExtensionManager.shared.tabOpened(tab)
        if let url = tab.pendingURL {
            wv.load(URLRequest(url: url))
            tab.pendingURL = nil
        }
        return wv
    }

    private func observe(_ tab: Tab, _ wv: WKWebView) {
        let urlObs = wv.observe(\.url) { [weak self, weak tab] webView, _ in
            guard let self = self, let tab = tab else { return }
            if let s = webView.url?.absoluteString { tab.urlString = s }
            if self.isActive(tab) {
                self.updateURLField()
                self.syncBoostUI()
            }
        }
        let titleObs = wv.observe(\.title) { [weak tab] webView, _ in
            tab?.title = webView.title ?? ""
        }
        let progressObs = wv.observe(\.estimatedProgress) { [weak self, weak tab] webView, _ in
            guard let self = self, let tab = tab, self.isActive(tab) else { return }
            let p = Float(webView.estimatedProgress)
            self.progressView.setProgress(p, animated: true)
            self.progressView.isHidden = p >= 1
        }
        let backObs = wv.observe(\.canGoBack) { [weak self, weak tab] _, _ in
            guard let self = self, let tab = tab, self.isActive(tab) else { return }
            self.updateNavButtons()
        }
        let fwdObs = wv.observe(\.canGoForward) { [weak self, weak tab] _, _ in
            guard let self = self, let tab = tab, self.isActive(tab) else { return }
            self.updateNavButtons()
        }
        tab.observations = [urlObs, titleObs, progressObs, backObs, fwdObs]
    }

    private func showActiveTab() {
        container.subviews.forEach { $0.removeFromSuperview() }
        let wv = ensureWebView(for: activeTab)
        let previous = lastActivatedTab.flatMap { p in tabs.contains(where: { $0 === p }) ? p : nil }
        lastActivatedTab = activeTab
        ExtensionManager.shared.tabActivated(activeTab, previous: previous === activeTab ? nil : previous)
        wv.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(wv)
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: container.topAnchor),
            wv.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            wv.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        if !wv.isLoading, HomePage.isHome(wv.url?.absoluteString ?? "") { wv.reload() }
        progressView.isHidden = wv.estimatedProgress >= 1
        progressView.setProgress(Float(wv.estimatedProgress), animated: false)
        boostPanel.isHidden = true
        refreshChrome()
        saveSession()
    }

    private func refreshChrome() {
        let countIcon = UIImage(systemName: "\(tabs.count).square")
            ?? UIImage(systemName: "square.on.square")
        tabsButton.setImage(countIcon, for: .normal)
        updateURLField()
        updateNavButtons()
        syncBoostUI()
        muteButton.setImage(muteImage(), for: .normal)
    }

    private func updateNavButtons() {
        backButton.isEnabled = activeTab.webView?.canGoBack ?? false
        forwardButton.isEnabled = activeTab.webView?.canGoForward ?? false
    }

    private func displayString(for s: String) -> String {
        guard let u = URL(string: s), let host = u.host else { return s }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private func updateURLField() {
        guard !urlField.isEditing else { return }
        let current = currentURLString
        urlField.text = HomePage.isHome(current) ? "" : displayString(for: current)
    }

    // MARK: - Navigation

    private func navigate(to input: String) {
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }

        var url: URL?
        if t.hasPrefix("http://") || t.hasPrefix("https://") || HomePage.isHome(t) {
            url = URL(string: t)
        } else if t.contains(".") && !t.contains(" ") {
            url = URL(string: "https://" + t)
        }
        if url == nil {
            var c = URLComponents(string: "https://www.google.com/search")!
            c.queryItems = [URLQueryItem(name: "q", value: t)]
            url = c.url
        }
        if let url = url {
            let wv = ensureWebView(for: activeTab)
            wv.load(URLRequest(url: url))
        }
    }

    @objc private func goBack() { activeTab.webView?.goBack() }
    @objc private func goForward() { activeTab.webView?.goForward() }
    @objc private func pullToRefresh() { activeTab.webView?.reload() }

    @objc private func showTabs() {
        boostPanel.isHidden = true
        urlField.resignFirstResponder()
        let presentSwitcher: () -> Void = { [weak self] in
            guard let self = self else { return }
            let vc = TabSwitcherViewController()
            vc.delegate = self
            vc.modalPresentationStyle = .fullScreen
            vc.modalTransitionStyle = .crossDissolve
            self.present(vc, animated: true)
        }
        let tab = activeTab
        if let wv = tab.webView {
            wv.takeSnapshot(with: nil) { image, _ in
                tab.snapshot = image
                presentSwitcher()
            }
        } else {
            presentSwitcher()
        }
    }

    /// Fallback: load the biggest embedded player (iframe) as its own page.
    private func openEmbed() {
        let js = """
        (function(){
          var f = [].slice.call(document.querySelectorAll('iframe'))
            .sort(function(a,b){ return b.offsetWidth*b.offsetHeight - a.offsetWidth*a.offsetHeight; })[0];
          return (f && f.src) ? f.src : '';
        })()
        """
        activeTab.webView?.evaluateJavaScript(js) { [weak self] result, _ in
            if let s = result as? String, !s.isEmpty, let url = URL(string: s) {
                self?.activeTab.webView?.load(URLRequest(url: url))
            } else {
                self?.toast("No embedded player found")
            }
        }
    }

    // MARK: - PiP / mute / boost

    @objc private func pipTapped() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !triggerPiP(onlyPlaying: false) {
            toast("No video found. Start playing it first.")
        }
    }

    @discardableResult
    private func triggerPiP(onlyPlaying: Bool) -> Bool {
        guard tabs.indices.contains(activeIndex) else { return false }
        let tab = activeTab
        let entries = Array(tab.frames.values)
        let playing = entries.filter { $0.playing > 0 }
        let targets = onlyPlaying ? playing : (playing.isEmpty ? entries : playing)
        if targets.isEmpty { return false }
        let js = "window.__enterPiP ? window.__enterPiP() : 'no-script'"
        for entry in targets {
            tab.webView?.evaluateJavaScript(js, in: entry.frame, in: .page) { _ in }
        }
        return true
    }

    @objc private func toggleMute() {
        muted.toggle()
        Store.shared.muted = muted
        muteButton.setImage(muteImage(), for: .normal)
        pushState(to: activeTab, reportFailure: false)
        toast(muted ? "Video muted" : "Video unmuted")
    }

    @objc private func toggleBoostPanel() {
        urlField.resignFirstResponder()
        syncBoostUI()
        boostPanel.isHidden.toggle()
    }

    @objc private func boostChanged() {
        var v = Double(boostSlider.value)
        if abs(v - 1.0) < 0.05 {
            v = 1.0
            boostSlider.value = 1.0
        }
        setBoost(v)
    }

    @objc private func resetBoost() {
        boostSlider.value = 1.0
        setBoost(1.0)
    }

    private func boostValue(for tab: Tab) -> Double {
        guard let host = tab.host else { return 1.0 }
        return Store.shared.boostByHost[host] ?? 1.0
    }

    private func setBoost(_ value: Double) {
        boostLabel.text = "Volume boost: \(Int((value * 100).rounded()))%"
        if let host = activeTab.host {
            var map = Store.shared.boostByHost
            if value == 1.0 { map.removeValue(forKey: host) } else { map[host] = value }
            Store.shared.boostByHost = map
        }
        pushState(to: activeTab, reportFailure: true)
    }

    private func syncBoostUI() {
        guard tabs.indices.contains(activeIndex) else { return }
        let v = boostValue(for: activeTab)
        boostSlider.value = Float(v)
        boostLabel.text = "Volume boost: \(Int((v * 100).rounded()))%"
    }

    private func pushState(to tab: Tab, reportFailure: Bool) {
        let b = boostValue(for: tab)
        let js = "window.__setState ? window.__setState(\(b), \(muted)) : 'none'"
        for entry in tab.frames.values {
            tab.webView?.evaluateJavaScript(js, in: entry.frame, in: .page) { [weak self] result in
                guard reportFailure, let self = self else { return }
                if case .success(let value) = result, let s = value as? String, s == "noboost" {
                    if Date().timeIntervalSince(self.lastNoBoostToast) > 3 {
                        self.lastNoBoostToast = Date()
                        self.toast("Boost isn't available for this video")
                    }
                }
            }
        }
    }

    // MARK: - Debug log / auto-resume

    private func handleVideoEvent(_ text: String, from message: WKScriptMessage) {
        DebugLog.add(text)
        if text.hasPrefix("boost-failed") {
            toast("Boost isn't available for this video")
            return
        }
        guard text.hasPrefix("pause"), Store.shared.autoResume,
              UIApplication.shared.applicationState != .active,
              Date().timeIntervalSince(lastResume) > 10,
              let wv = message.webView else { return }
        let frame = message.frameInfo
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak wv] in
            // Only when another app is making sound, and at most once every 10 seconds,
            // so pressing pause a second time still works.
            guard AVAudioSession.sharedInstance().isOtherAudioPlaying else { return }
            self?.lastResume = Date()
            DebugLog.add("auto-resume tried")
            wv?.evaluateJavaScript("window.__resume && window.__resume()", in: frame, in: .page) { _ in }
        }
    }

    // MARK: - App lifecycle

    @objc private func appWillResignActive() {
        guard Store.shared.autoPiPEnabled, presentedViewController == nil else { return }
        triggerPiP(onlyPlaying: true)
    }

    @objc private func appDidEnterBackground() {
        saveSession()
    }

    // MARK: - Toast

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

// MARK: - Text field

extension BrowserViewController: UITextFieldDelegate {
    func textFieldDidBeginEditing(_ textField: UITextField) {
        boostPanel.isHidden = true
        textField.textAlignment = .left
        let current = currentURLString
        textField.text = HomePage.isHome(current) ? "" : current
        DispatchQueue.main.async { textField.selectAll(nil) }
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        textField.textAlignment = .center
        updateURLField()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        // Read the text first: closing the keyboard puts the current page's name back.
        let typed = textField.text ?? ""
        textField.resignFirstResponder()
        navigate(to: typed)
        return true
    }
}

// MARK: - Script messages (video reports from every frame)

extension BrowserViewController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        if message.name == "debuglog", let text = message.body as? String {
            handleVideoEvent(text, from: message)
            return
        }
        guard message.name == "frameinfo",
              let body = message.body as? [String: Any],
              let wv = message.webView,
              let tab = tabs.first(where: { $0.webView === wv }) else { return }

        let videos = body["videos"] as? Int ?? 0
        let playing = body["playing"] as? Int ?? 0
        let frame = message.frameInfo
        let key = "\(frame.isMainFrame)|\(frame.request.url?.absoluteString ?? "")"

        if videos > 0 {
            tab.frames[key] = Tab.FrameEntry(frame: frame, videos: videos, playing: playing)
            let b = boostValue(for: tab)
            if b != 1.0 || muted {
                let js = "window.__setState ? window.__setState(\(b), \(muted)) : 'none'"
                wv.evaluateJavaScript(js, in: frame, in: .page) { _ in }
            }
        } else {
            tab.frames.removeValue(forKey: key)
        }
    }
}

// MARK: - Navigation & UI delegates

extension BrowserViewController: WKNavigationDelegate, WKUIDelegate {

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        tabs.first(where: { $0.webView === webView })?.frames.removeAll()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webView.scrollView.refreshControl?.endRefreshing()
        guard let tab = tabs.first(where: { $0.webView === webView }) else { return }
        if let url = webView.url?.absoluteString, url.hasPrefix("http") {
            Store.shared.addHistory(title: webView.title ?? url, url: url)
        }
        if isActive(tab) { syncBoostUI() }
        saveSession()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        let code = (error as NSError).code
        // -999 = cancelled, 102 = interrupted on purpose. Neither is a real failure.
        if code != NSURLErrorCancelled && code != 102 { toast("Couldn't open that page") }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }
        if ["http", "https"].contains(scheme) {
            // "allow" + 2 is WebKit's unlisted "load here, don't hand off to another app".
            // Fine for a sideloaded app; the App Store might reject it.
            let stayInApp = WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2)
            decisionHandler(stayInApp ?? .allow)
            return
        }
        if [HomePage.scheme, "about", "blob", "data", "file", "javascript"].contains(scheme) {
            decisionHandler(.allow)
            return
        }
        // Block app-store / deep-link hijacks; allow only real taps on tel/mail/sms.
        if navigationAction.navigationType == .linkActivated,
           ["tel", "mailto", "sms"].contains(scheme) {
            UIApplication.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Real link taps (target=_blank) open in a new tab; script popups are dropped.
        if navigationAction.targetFrame == nil,
           navigationAction.navigationType == .linkActivated,
           let url = navigationAction.request.url {
            newTab(urlString: url.absoluteString)
        }
        return nil
    }
}

// MARK: - Tab switcher

extension BrowserViewController: TabSwitcherDelegate {
    var switcherTabs: [Tab] { tabs }
    var switcherActiveIndex: Int { activeIndex }

    func switcherDidSelect(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        activeIndex = index
        showActiveTab()
    }

    func switcherDidClose(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        let closed = tabs.remove(at: index)
        ExtensionManager.shared.tabClosed(closed)
        closed.webView?.stopLoading()
        closed.webView?.removeFromSuperview()
        closed.observations.removeAll()

        if tabs.isEmpty {
            tabs = [Tab(urlString: Store.shared.homeURL)]
            activeIndex = 0
        } else if index < activeIndex {
            activeIndex -= 1
        } else if index == activeIndex {
            activeIndex = min(activeIndex, tabs.count - 1)
        }
        showActiveTab()
    }

    func switcherDidRequestNewTab() {
        newTab()
    }
}
