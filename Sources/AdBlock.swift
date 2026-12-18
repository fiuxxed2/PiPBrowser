import WebKit

/// Blocks requests to well-known ad / popup networks and hides common ad slots.
enum AdBlock {
    static let domains: [String] = [
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "adservice.google.com", "pagead2.googlesyndication.com",
        "adnxs.com", "adsrvr.org", "taboola.com", "outbrain.com",
        "popads.net", "popcash.net", "propellerads.com", "exoclick.com",
        "exosrv.com", "exdynsrv.com", "juicyads.com", "trafficjunky.com",
        "adsterra.com", "hilltopads.net", "clickadu.com", "onclickads.net",
        "bidvertiser.com", "revcontent.com", "mgid.com", "media.net",
        "pubmatic.com", "rubiconproject.com", "openx.net", "criteo.com",
        "criteo.net", "amazon-adsystem.com", "moatads.com", "adform.net",
        "smartadserver.com", "yieldmo.com", "33across.com", "casalemedia.com",
        "indexww.com", "sharethrough.com", "teads.tv", "a-ads.com",
        "adskeeper.com", "adcash.com", "richpush.co", "pushame.com",
        "mondiad.com", "monetag.com", "profitablegatecpm.com",
        "highperformanceformat.com", "effectivegatecpm.com",
        "trafficstars.com", "tsyndicate.com", "adtng.com", "realsrv.com",
        "go.oclasrv.com", "ad-maven.com", "admaven.com", "betteradsystem.com"
    ]

    /// YouTube's own ad requests (the ads themselves are removed by WebScripts.youtubeAds).
    static let youtubeAdPaths: [String] = [
        "youtube\\.com/pagead/", "youtube\\.com/api/stats/ads",
        "youtube\\.com/ptracking", "youtube\\.com/get_midroll"
    ]

    static let hideSelectors: [String] = [
        ".adsbygoogle", "ins.adsbygoogle", "[id^='google_ads']",
        "[id^='div-gpt-ad']", ".ad-slot", ".ad-banner", ".advertisement",
        "iframe[src*='doubleclick.net']", "iframe[src*='googlesyndication']"
    ]

    static func rulesJSON() -> String {
        var rules: [[String: Any]] = []
        for domain in domains {
            let escaped = domain.replacingOccurrences(of: ".", with: "\\.")
            rules.append([
                "trigger": ["url-filter": "^[^:]+://+([^:/]+\\.)?\(escaped)[/:]"],
                "action": ["type": "block"]
            ])
        }
        for path in youtubeAdPaths {
            rules.append([
                "trigger": ["url-filter": path],
                "action": ["type": "block"]
            ])
        }
        rules.append([
            "trigger": ["url-filter": ".*"],
            "action": ["type": "css-display-none",
                       "selector": hideSelectors.joined(separator: ",")]
        ])
        let data = (try? JSONSerialization.data(withJSONObject: rules)) ?? Data("[]".utf8)
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    static func compile(completion: @escaping (WKContentRuleList?) -> Void) {
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "PiPBrowserAdBlock",
            encodedContentRuleList: rulesJSON()
        ) { list, error in
            if let error = error { print("AdBlock compile error: \(error)") }
            completion(list)
        }
    }
}
