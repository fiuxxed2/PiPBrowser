import UIKit

final class BookmarksViewController: UITableViewController {

    var onOpen: ((String) -> Void)?

    private let segmented = UISegmentedControl(items: ["Bookmarks", "History"])
    private var bookmarks: [Bookmark] = []
    private var history: [HistoryItem] = []
    private let emptyLabel = UILabel()

    init() {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        segmented.selectedSegmentIndex = 0
        segmented.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)
        navigationItem.titleView = segmented
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done,
                                                            target: self,
                                                            action: #selector(closeTapped))
        emptyLabel.textColor = .secondaryLabel
        emptyLabel.textAlignment = .center
        emptyLabel.font = .systemFont(ofSize: 16)
        reload()
    }

    private var showingBookmarks: Bool { segmented.selectedSegmentIndex == 0 }

    private func reload() {
        bookmarks = Store.shared.bookmarks
        history = Store.shared.history
        navigationItem.leftBarButtonItem = showingBookmarks ? nil :
            UIBarButtonItem(title: "Clear", style: .plain, target: self, action: #selector(clearHistory))
        tableView.reloadData()
        updateEmptyState()
    }

    private func updateEmptyState() {
        let count = showingBookmarks ? bookmarks.count : history.count
        if count == 0 {
            emptyLabel.text = showingBookmarks ? "No bookmarks yet" : "No history yet"
            tableView.backgroundView = emptyLabel
        } else {
            tableView.backgroundView = nil
        }
    }

    @objc private func segmentChanged() { reload() }
    @objc private func closeTapped() { dismiss(animated: true) }

    @objc private func clearHistory() {
        Store.shared.history = []
        reload()
    }

    // MARK: Table

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        showingBookmarks ? bookmarks.count : history.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "cell")
        let title: String
        let url: String
        if showingBookmarks {
            title = bookmarks[indexPath.row].title
            url = bookmarks[indexPath.row].url
        } else {
            title = history[indexPath.row].title
            url = history[indexPath.row].url
        }
        cell.textLabel?.text = title.isEmpty ? url : title
        cell.detailTextLabel?.text = url
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.textLabel?.numberOfLines = 1
        cell.detailTextLabel?.numberOfLines = 1
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let url = showingBookmarks ? bookmarks[indexPath.row].url : history[indexPath.row].url
        dismiss(animated: true) { [weak self] in
            self?.onOpen?(url)
        }
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        true
    }

    override func tableView(_ tableView: UITableView,
                            commit editingStyle: UITableViewCell.EditingStyle,
                            forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        if showingBookmarks {
            bookmarks.remove(at: indexPath.row)
            Store.shared.bookmarks = bookmarks
        } else {
            history.remove(at: indexPath.row)
            Store.shared.history = history
        }
        tableView.deleteRows(at: [indexPath], with: .automatic)
        updateEmptyState()
    }
}
