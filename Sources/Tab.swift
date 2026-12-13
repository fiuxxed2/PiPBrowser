import UIKit
import WebKit

final class Tab {
    struct FrameEntry {
        let frame: WKFrameInfo
        let videos: Int
        let playing: Int
    }

    let id = UUID()
    var webView: WKWebView?
    var pendingURL: URL?
    var urlString: String
    var title: String
    var snapshot: UIImage?
    var frames: [String: FrameEntry] = [:]
    var observations: [NSKeyValueObservation] = []

    init(urlString: String, title: String = "") {
        self.urlString = urlString
        self.title = title
        self.pendingURL = URL(string: urlString)
    }

    var host: String? {
        if let h = webView?.url?.host { return h }
        return URL(string: urlString)?.host
    }

    var displayTitle: String {
        if !title.isEmpty { return title }
        return host ?? "New Tab"
    }
}
