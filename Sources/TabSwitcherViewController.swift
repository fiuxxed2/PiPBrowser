import UIKit

protocol TabSwitcherDelegate: AnyObject {
    var switcherTabs: [Tab] { get }
    var switcherActiveIndex: Int { get }
    func switcherDidSelect(_ index: Int)
    func switcherDidClose(_ index: Int)
    func switcherDidRequestNewTab()
}

final class TabCell: UICollectionViewCell {
    static let reuseID = "TabCell"

    let imageView = UIImageView()
    let titleLabel = UILabel()
    let closeButton = UIButton(type: .system)
    var onClose: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)

        contentView.backgroundColor = .secondarySystemBackground
        contentView.layer.cornerRadius = 14
        contentView.clipsToBounds = true

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.backgroundColor = .tertiarySystemBackground

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.lineBreakMode = .byTruncatingTail

        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.tintColor = .white
        closeButton.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        closeButton.layer.cornerRadius = 15
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        [imageView, titleLabel, closeButton].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview($0)
        }

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: titleLabel.topAnchor, constant: -8),

            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            titleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            titleLabel.heightAnchor.constraint(equalToConstant: 18),

            closeButton.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            closeButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -6),
            closeButton.widthAnchor.constraint(equalToConstant: 30),
            closeButton.heightAnchor.constraint(equalToConstant: 30)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func closeTapped() { onClose?() }

    func configure(with tab: Tab, isActive: Bool) {
        titleLabel.text = tab.displayTitle
        imageView.image = tab.snapshot
        contentView.layer.borderWidth = isActive ? 3 : 0
        contentView.layer.borderColor = UIColor.systemBlue.cgColor
    }
}

final class TabSwitcherViewController: UIViewController,
                                       UICollectionViewDataSource,
                                       UICollectionViewDelegate,
                                       UICollectionViewDelegateFlowLayout {

    weak var delegate: TabSwitcherDelegate?
    private var collection: UICollectionView!
    private let toolbar = UIToolbar()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 16
        layout.minimumInteritemSpacing = 16
        layout.sectionInset = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)

        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .systemBackground
        collection.register(TabCell.self, forCellWithReuseIdentifier: TabCell.reuseID)
        collection.dataSource = self
        collection.delegate = self

        let newTab = UIBarButtonItem(title: "+ New Tab", style: .plain,
                                     target: self, action: #selector(newTabTapped))
        let done = UIBarButtonItem(title: "Done", style: .done, target: self, action: #selector(doneTapped))
        let flex = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        toolbar.items = [newTab, flex, done]

        [collection, toolbar].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            collection.topAnchor.constraint(equalTo: g.topAnchor),
            collection.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: toolbar.topAnchor),

            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbar.bottomAnchor.constraint(equalTo: g.bottomAnchor)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let index = delegate?.switcherActiveIndex, (delegate?.switcherTabs.count ?? 0) > index {
            collection.scrollToItem(at: IndexPath(item: index, section: 0),
                                    at: .centeredVertically, animated: false)
        }
    }

    @objc private func doneTapped() { dismiss(animated: true) }

    @objc private func newTabTapped() {
        delegate?.switcherDidRequestNewTab()
        dismiss(animated: true)
    }

    // MARK: Data source

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        delegate?.switcherTabs.count ?? 0
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: TabCell.reuseID,
                                                      for: indexPath) as! TabCell
        if let delegate = delegate, delegate.switcherTabs.indices.contains(indexPath.item) {
            let tab = delegate.switcherTabs[indexPath.item]
            cell.configure(with: tab, isActive: indexPath.item == delegate.switcherActiveIndex)
        }
        cell.onClose = { [weak self] in
            guard let self = self else { return }
            self.delegate?.switcherDidClose(indexPath.item)
            self.collection.reloadData()
        }
        return cell
    }

    // MARK: Delegate

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        delegate?.switcherDidSelect(indexPath.item)
        dismiss(animated: true)
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = floor((collectionView.bounds.width - 16 * 3) / 2)
        return CGSize(width: width, height: width * 1.4)
    }
}
