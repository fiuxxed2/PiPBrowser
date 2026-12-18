import UIKit
import WebKit

/// Loads the browser extensions bundled in the app (the "Extensions" folder, one
/// sub-folder per unpacked extension) and connects them to the app's tabs.
/// Uses WebKit's web extension support (iOS 18.4+).
@MainActor
final class ExtensionManager: NSObject, WKWebExtensionControllerDelegate {

    static let shared = ExtensionManager()

    let controller: WKWebExtensionController

    /// Plain-English status lines, shown in the "Extensions" menu item.
    private(set) var report: [String] = []

    var tabsProvider: () -> [Tab] = { [] }
    var activeTabProvider: () -> Tab? = { nil }

    private var started = false
    private var tabAdapters: [ObjectIdentifier: ExtensionTab] = [:]
    lazy var windowObject = ExtensionWindow(manager: self)

    private override init() {
        controller = WKWebExtensionController()
        super.init()
        controller.delegate = self
    }

    // MARK: - Loading

    /// Loads every bundled extension, then calls `completion` (always, even on failure).
    func loadAll(completion: @escaping () -> Void) {
        guard !started else {
            completion()
            return
        }
        started = true

        guard let root = Bundle.main.url(forResource: "Extensions", withExtension: nil),
              let items = try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil) else {
            report.append("No extensions are bundled with this build.")
            completion()
            return
        }
        let folders = items.filter { $0.hasDirectoryPath }.sorted { $0.path < $1.path }
        if folders.isEmpty {
            report.append("The Extensions folder is empty.")
            completion()
            return
        }

        Task {
            for folder in folders {
                await self.load(folder)
            }
            completion()
        }
    }

    private func load(_ folder: URL) async {
        let fallbackName = folder.lastPathComponent
        do {
            let webExtension = try await WKWebExtension(resourceBaseURL: folder)
            let name = webExtension.displayName ?? fallbackName
            let context = WKWebExtensionContext(for: webExtension)

            // This is the person's own app and their own extension: allow everything it asks for.
            for permission in webExtension.requestedPermissions {
                context.setPermissionStatus(.grantedExplicitly, for: permission)
            }
            for pattern in webExtension.allRequestedMatchPatterns {
                context.setPermissionStatus(.grantedExplicitly, for: pattern)
            }

            try controller.load(context)
            report.append("\(name): loaded")
            DebugLog.add("extension loaded: \(name)")
        } catch {
            report.append("\(fallbackName): failed to load (\(error.localizedDescription))")
            DebugLog.add("extension failed: \(fallbackName) \(error)")
        }
    }

    // MARK: - Tabs and window

    func adapter(for tab: Tab) -> ExtensionTab {
        if let existing = tabAdapters[ObjectIdentifier(tab)] { return existing }
        let created = ExtensionTab(tab: tab, manager: self)
        tabAdapters[ObjectIdentifier(tab)] = created
        return created
    }

    func tabOpened(_ tab: Tab) {
        controller.didOpenTab(adapter(for: tab))
    }

    func tabActivated(_ tab: Tab, previous: Tab?) {
        let before: ExtensionTab? = previous.map { adapter(for: $0) }
        controller.didActivateTab(adapter(for: tab), previousActiveTab: before)
    }

    func tabClosed(_ tab: Tab) {
        if let adapter = tabAdapters.removeValue(forKey: ObjectIdentifier(tab)) {
            controller.didCloseTab(adapter, windowIsClosing: false)
        }
    }

    // MARK: - WKWebExtensionControllerDelegate

    func webExtensionController(_ controller: WKWebExtensionController,
                                openWindowsFor extensionContext: WKWebExtensionContext) -> [any WKWebExtensionWindow] {
        [windowObject]
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                focusedWindowFor extensionContext: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        windowObject
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                promptForPermissions permissions: Set<WKWebExtension.Permission>,
                                in tab: (any WKWebExtensionTab)?,
                                for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping (Set<WKWebExtension.Permission>, Date?) -> Void) {
        completionHandler(permissions, nil)
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                promptForPermissionMatchPatterns matchPatterns: Set<WKWebExtension.MatchPattern>,
                                in tab: (any WKWebExtensionTab)?,
                                for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping (Set<WKWebExtension.MatchPattern>, Date?) -> Void) {
        completionHandler(matchPatterns, nil)
    }
}

/// Shows one of the app's tabs to the extensions.
@MainActor
final class ExtensionTab: NSObject, WKWebExtensionTab {
    let tab: Tab
    unowned let manager: ExtensionManager

    init(tab: Tab, manager: ExtensionManager) {
        self.tab = tab
        self.manager = manager
        super.init()
    }

    func webView(for context: WKWebExtensionContext) -> WKWebView? {
        tab.webView
    }

    func url(for context: WKWebExtensionContext) -> URL? {
        tab.webView?.url
    }

    func title(for context: WKWebExtensionContext) -> String? {
        tab.webView?.title
    }

    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        manager.windowObject
    }

    func isSelected(for context: WKWebExtensionContext) -> Bool {
        manager.activeTabProvider() === tab
    }
}

/// The app has one window; this shows it and its tabs to the extensions.
@MainActor
final class ExtensionWindow: NSObject, WKWebExtensionWindow {
    unowned let manager: ExtensionManager

    init(manager: ExtensionManager) {
        self.manager = manager
        super.init()
    }

    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] {
        manager.tabsProvider().map { manager.adapter(for: $0) }
    }

    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? {
        manager.activeTabProvider().map { manager.adapter(for: $0) }
    }
}
