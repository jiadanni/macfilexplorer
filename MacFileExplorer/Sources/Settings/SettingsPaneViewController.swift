import Cocoa

/// Base class for the Preferences panes: a vertical stack of titles, descriptions and controls.
///
/// Controls show the value the setting will have after Apply (staged, else stored, else default)
/// and only stage edits. Opening a pane never writes to the store.
class SettingsPaneViewController: NSViewController {
    enum Layout {
        case plain
        case scrolling
    }

    let pending: PendingSettings
    private(set) var stackView = NSStackView()

    // MARK: Overridable configuration

    var layout: Layout { .plain }
    var topInset: CGFloat { 20 }
    var paneBackgroundColor: NSColor? { .controlBackgroundColor }
    /// Whether `addCheckbox` uses `AccentCheckbox` (no focus ring) or the stock checkbox.
    var usesAccentCheckboxes: Bool { true }

    /// Adds the pane's controls to `stackView`.
    func buildContent() {}

    // MARK: Lifecycle

    init(pending: PendingSettings = PendingSettings()) {
        self.pending = pending
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 10

        switch layout {
        case .plain: loadPlainView()
        case .scrolling: loadScrollingView()
        }
        buildContent()
    }

    private func loadPlainView() {
        let root = NSView()
        applyBackground(to: root)
        view = root
        embedStackView(in: root)
        stackView.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -20).isActive = true
    }

    private func loadScrollingView() {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .controlBackgroundColor
        view = scrollView

        let content = SettingsContentView()
        applyBackground(to: content)
        content.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = content
        embedStackView(in: content)

        // Anchor to the clip view so the content stays pinned to the top.
        let clipView = scrollView.contentView
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: clipView.topAnchor),
            content.leadingAnchor.constraint(equalTo: clipView.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: clipView.trailingAnchor),
            content.widthAnchor.constraint(equalTo: clipView.widthAnchor),
            stackView.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20)
        ])
    }

    private func applyBackground(to view: NSView) {
        guard let color = paneBackgroundColor else { return }
        view.wantsLayer = true
        view.layer?.backgroundColor = color.cgColor
    }

    private func embedStackView(in container: NSView) {
        container.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: container.topAnchor, constant: topInset),
            stackView.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            stackView.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -20)
        ])
    }

    // MARK: Building blocks

    func addTitle(_ text: String, size: CGFloat = NSFont.systemFontSize) {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: size)
        stackView.addArrangedSubview(label)
    }

    /// Adds small secondary text. Pass `wrapWidth` to wrap it onto as many lines as it needs.
    @discardableResult
    func addDescription(_ text: String, wrapWidth: CGFloat? = nil) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        if let wrapWidth {
            label.lineBreakMode = .byWordWrapping
            label.maximumNumberOfLines = 0
            label.preferredMaxLayoutWidth = wrapWidth
        }
        stackView.addArrangedSubview(label)
        return label
    }

    func addSpacer(_ height: CGFloat) {
        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.heightAnchor.constraint(equalToConstant: height).isActive = true
        stackView.addArrangedSubview(spacer)
    }

    func addButton(_ title: String, action: Selector) {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(button)
    }

    /// Adds a checkbox bound to `key`, whose raw value becomes the control's identifier.
    func addCheckbox(title: String, key: UserDefaults.Keys) {
        let action = #selector(checkboxChanged(_:))
        let checkbox = usesAccentCheckboxes
            ? AccentCheckbox(title: title, target: self, action: action)
            : NSButton(checkboxWithTitle: title, target: self, action: action)
        checkbox.translatesAutoresizingMaskIntoConstraints = false
        checkbox.identifier = NSUserInterfaceItemIdentifier(key.rawValue)
        checkbox.state = pending.bool(for: key) ? .on : .off
        stackView.addArrangedSubview(checkbox)
    }

    @objc func checkboxChanged(_ sender: NSButton) {
        guard let key = sender.identifier.flatMap({ UserDefaults.Keys(rawValue: $0.rawValue) }) else { return }
        pending.setValue(sender.state == .on, forKey: key.rawValue)
    }
}
