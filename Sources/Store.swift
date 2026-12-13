import Foundation

struct Bookmark: Codable, Equatable {
    var title: String
    var url: String
}

struct HistoryItem: Codable {
    var title: String
    var url: String
    var date: Date
}

struct SavedTab: Codable {
    var url: String
    var title: String
}

struct SavedSession: Codable {
    var tabs: [SavedTab]
    var activeIndex: Int
}

/// Everything the app remembers between launches lives here.
final class Store {
    static let shared = Store()
    private let defaults = UserDefaults.standard

    private func load<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    var bookmarks: [Bookmark] {
        get { load("bookmarks", as: [Bookmark].self) ?? [] }
        set { save(newValue, key: "bookmarks") }
    }

    var history: [HistoryItem] {
        get { load("history", as: [HistoryItem].self) ?? [] }
        set { save(newValue, key: "history") }
    }

    var session: SavedSession? {
        get { load("session", as: SavedSession.self) }
        set { if let v = newValue { save(v, key: "session") } }
    }

    /// Volume boost remembered per website host (1.0 = normal).
    var boostByHost: [String: Double] {
        get { load("boostByHost", as: [String: Double].self) ?? [:] }
        set { save(newValue, key: "boostByHost") }
    }

    var homeURL: String {
        get { defaults.string(forKey: "homeURL") ?? HomePage.address }
        set { defaults.set(newValue, forKey: "homeURL") }
    }

    var adBlockEnabled: Bool {
        get { defaults.object(forKey: "adBlockEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "adBlockEnabled") }
    }

    var autoPiPEnabled: Bool {
        get { defaults.object(forKey: "autoPiPEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "autoPiPEnabled") }
    }

    var muted: Bool {
        get { defaults.bool(forKey: "muted") }
        set { defaults.set(newValue, forKey: "muted") }
    }

    /// 0 = mix with other apps, 1 = make other apps quieter, 2 = iOS default.
    var audioMode: Int {
        get { min(max(defaults.integer(forKey: "audioMode"), 0), 2) }
        set { defaults.set(newValue, forKey: "audioMode") }
    }

    var autoResume: Bool {
        get { defaults.bool(forKey: "autoResume") }
        set { defaults.set(newValue, forKey: "autoResume") }
    }

    func addHistory(title: String, url: String) {
        var items = history
        if let first = items.first, first.url == url { return }
        items.insert(HistoryItem(title: title, url: url, date: Date()), at: 0)
        if items.count > 300 { items = Array(items.prefix(300)) }
        history = items
    }
}
