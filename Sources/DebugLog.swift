import UIKit
import AVFoundation

/// A small in-memory log for finding out what pauses the video.
enum DebugLog {
    private(set) static var lines: [String] = []

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static func add(_ text: String) {
        let app: String
        switch UIApplication.shared.applicationState {
        case .active: app = "open"
        case .inactive: app = "leaving"
        default: app = "background"
        }
        let other = AVAudioSession.sharedInstance().isOtherAudioPlaying ? "yes" : "no"
        lines.append("\(clock.string(from: Date())) \(text) | app=\(app) otherAudio=\(other)")
        if lines.count > 300 { lines.removeFirst(lines.count - 300) }
    }

    static func clear() { lines.removeAll() }

    static var report: String {
        let mode = ["Mix", "Quieter", "Normal"][Store.shared.audioMode]
        let header = "build v7 | iOS \(UIDevice.current.systemVersion) | mode=\(mode) | autoResume=\(Store.shared.autoResume)"
        return ([header] + lines).joined(separator: "\n")
    }
}

final class DebugLogViewController: UIViewController {
    private let textView = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Debug Log"
        view.backgroundColor = .systemBackground

        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Copy", style: .done,
                                                            target: self, action: #selector(copyLog))
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Clear", style: .plain,
                                                           target: self, action: #selector(clearLog))

        let label = UILabel()
        label.text = "Auto-resume if another app pauses it"
        label.font = .systemFont(ofSize: 15)
        label.adjustsFontSizeToFitWidth = true
        let toggle = UISwitch()
        toggle.isOn = Store.shared.autoResume
        toggle.addTarget(self, action: #selector(toggled(_:)), for: .valueChanged)
        let row = UIStackView(arrangedSubviews: [label, toggle])
        row.spacing = 8
        row.alignment = .center

        textView.isEditable = false
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.text = DebugLog.report

        [row, textView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            row.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -16),
            textView.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 8),
            textView.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 8),
            textView.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -8),
            textView.bottomAnchor.constraint(equalTo: g.bottomAnchor)
        ])
    }

    @objc private func toggled(_ sender: UISwitch) {
        Store.shared.autoResume = sender.isOn
        textView.text = DebugLog.report
    }

    @objc private func copyLog() {
        UIPasteboard.general.string = DebugLog.report
        navigationItem.rightBarButtonItem?.title = "Copied"
    }

    @objc private func clearLog() {
        DebugLog.clear()
        textView.text = DebugLog.report
    }
}
