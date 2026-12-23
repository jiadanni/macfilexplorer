//
//  StorageOverviewWidgetView.swift
//  MacFileExplorer
//
//  Storage overview widget for Start Page
//

import Cocoa

class StorageOverviewWidgetView: StartWidgetView {

    private var statusLabel: NSTextField!
    private var actionButton: NSButton!
    /// What the content view shows at the moment.
    private enum Content { case none, placeholder, loading, overview, unavailable }
    private var content = Content.none

    private let hasFullDiskAccess: () -> Bool
    private let scan: @Sendable () -> StorageOverviewScanner.Overview?
    private let cache: Cache
    private var scanTask: Task<Void, Never>?

    /// The last result, shared by all Start pages so that switching tabs does not scan again.
    @MainActor
    final class Cache {
        static let shared = Cache()
        private static let validity: TimeInterval = 300
        private var entry: (overview: StorageOverviewScanner.Overview, date: Date)?

        var overview: StorageOverviewScanner.Overview? {
            get {
                guard let entry, Date().timeIntervalSince(entry.date) < Self.validity else { return nil }
                return entry.overview
            }
            set { entry = newValue.map { ($0, Date()) } }
        }
    }

    /// - Parameter scan: called off the main thread, in a task that is cancelled when the widget goes away.
    init(hasFullDiskAccess: @escaping () -> Bool = StorageOverviewWidgetView.checkFullDiskAccess,
         scan: @escaping @Sendable () -> StorageOverviewScanner.Overview? = { StorageOverviewScanner().run() },
         cache: Cache? = nil) {
        self.hasFullDiskAccess = hasFullDiskAccess
        self.scan = scan
        self.cache = cache ?? .shared
        super.init(title: "Storage Overview", icon: AppDesignSystem.Icons.storage, dismissible: false)
        setupContent()
    }

    required init?(coder: NSCoder) {
        self.hasFullDiskAccess = Self.checkFullDiskAccess
        self.scan = { StorageOverviewScanner().run() }
        self.cache = .shared
        super.init(coder: coder)
        setupContent()
    }

    deinit {
        scanTask?.cancel()
    }

    static func checkFullDiskAccess() -> Bool {
        PermissionsManager.shared.checkPermissionStatus(for: .fullDiskAccess) == .granted
    }

    /// Shows whatever the current permission and cache allow. Never starts a second scan.
    override func setupContent() {
        guard hasFullDiskAccess() else {
            cancelScan()
            if content != .placeholder {
                clearContent()
                content = .placeholder
                setupPlaceholderView()
            }
            return
        }
        if let overview = cache.overview {
            cancelScan()
            show(overview)
        } else if scanTask == nil {
            startScan()
        }
    }

    override func refresh() {
        setupContent()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Another tab was selected or the window closed. refresh() starts over on return.
        if window == nil { cancelScan() }
    }

    private func clearContent() {
        contentView.subviews.forEach { $0.removeFromSuperview() }
    }

    private func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
    }

    private func startScan() {
        // Keep showing an outdated overview while the new one is being calculated.
        if content != .overview {
            clearContent()
            content = .loading
            setupMessageView("Calculating storage...")
        }

        let scan = self.scan
        scanTask = Task.detached(priority: .utility) { [weak self] in
            let overview = scan()
            await MainActor.run { [weak self] in
                // cancelScan() runs on the main actor too, so a cancelled scan never gets past this.
                guard let self, !Task.isCancelled else { return }
                self.scanTask = nil
                if let overview {
                    self.cache.overview = overview
                    self.show(overview)
                } else {
                    self.clearContent()
                    self.content = .unavailable
                    self.setupMessageView("Unable to read disk info")
                }
            }
        }
    }

    private func show(_ overview: StorageOverviewScanner.Overview) {
        clearContent()
        content = .overview
        buildStorageUI(with: StorageInfo(overview))
    }

    private func setupPlaceholderView() {
        // Placeholder icon
        let iconView = NSImageView()
        iconView.image = NSImage.mfeSymbol(named: AppDesignSystem.Icons.storage, accessibilityDescription: "Storage")
        iconView.contentTintColor = AppDesignSystem.Colors.inactive
        iconView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(iconView)

        // Status message
        statusLabel = AppDesignSystem.createLabel(
            text: "Enable Full Disk Access to see a detailed breakdown of your storage",
            style: .body
        )
        statusLabel.alignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        contentView.addSubview(statusLabel)

        // Grant access button
        actionButton = AppDesignSystem.createButton(title: "Enable Full Disk Access", style: .primary)
        actionButton.target = self
        actionButton.action = #selector(grantAccessTapped)
        actionButton.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(actionButton)

        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: contentView.topAnchor),
            iconView.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 48),
            iconView.heightAnchor.constraint(equalToConstant: 48),

            statusLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: AppDesignSystem.Spacing.md),
            statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            actionButton.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: AppDesignSystem.Spacing.lg),
            actionButton.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            actionButton.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
    }

    private func setupMessageView(_ text: String) {
        let label = AppDesignSystem.createLabel(text: text, style: .body)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        label.textColor = .secondaryLabelColor
        contentView.addSubview(label)

        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            label.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20)
        ])
    }

    private func buildStorageUI(with storageInfo: StorageInfo) {
        // Title and usage label
        let titleLabel = AppDesignSystem.createLabel(
            text: storageInfo.volumeName,
            style: .title
        )
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)

        let usageLabel = AppDesignSystem.createLabel(
            text: storageInfo.usageText,
            style: .body
        )
        usageLabel.textColor = .secondaryLabelColor
        usageLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(usageLabel)

        // Storage bar
        let storageBar = createStorageBar(categories: storageInfo.categories, totalSize: storageInfo.totalSize)
        storageBar.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(storageBar)

        // Legend
        let legend = createLegend(categories: storageInfo.categories)
        legend.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(legend)

        // Free space label (in gray box)
        let freeSpaceBox = createFreeSpaceBox(text: storageInfo.freeSpaceText)
        freeSpaceBox.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(freeSpaceBox)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),

            usageLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            usageLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            storageBar.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: AppDesignSystem.Spacing.md),
            storageBar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            storageBar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            storageBar.heightAnchor.constraint(equalToConstant: 28),

            legend.topAnchor.constraint(equalTo: storageBar.bottomAnchor, constant: AppDesignSystem.Spacing.sm),
            legend.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),

            freeSpaceBox.centerYAnchor.constraint(equalTo: legend.centerYAnchor),
            freeSpaceBox.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            legend.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])
    }

    @objc private func grantAccessTapped() {
        // Show explanation alert
        let alert = NSAlert()
        alert.messageText = "Full Disk Access Required"
        alert.informativeText = "The Storage Analyzer works by scanning your entire disk to find what's taking up space. This requires the 'Full Disk Access' permission.\n\nClick 'Open System Preferences' to grant this permission."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Open System Preferences")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            PermissionsManager.shared.openSystemPreferences(for: .fullDiskAccess)
        }
    }

    @objc private func openAnalyzerTapped() {
        delegate?.widgetDidRequestAction(.openStorageAnalyzer, widget: self)
    }

    // MARK: - Storage Data

    struct StorageCategory {
        let name: String
        let size: Int64
        let isEstimate: Bool
        let color: NSColor

        /// Legend text. An estimate is a lower bound, because the scan stopped early.
        var caption: String { isEstimate ? "\(name) (estimate)" : name }
        var toolTip: String { (isEstimate ? "At least " : "") + StorageInfo.formatBytes(size) }
    }

    struct StorageInfo {
        let volumeName: String
        let usageText: String
        let freeSpaceText: String
        let categories: [StorageCategory]
        let totalSize: Int64

        private static let colors: [String: NSColor] = [
            "Documents": .systemRed, "Applications": .systemOrange, "Developer": .systemYellow,
            "System Data": .systemGray, "macOS": .darkGray
        ]

        private static let byteFormatter: ByteCountFormatter = {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            formatter.allowedUnits = [.useGB, .useTB]
            return formatter
        }()

        static func formatBytes(_ bytes: Int64) -> String {
            byteFormatter.string(fromByteCount: bytes)
        }

        init(_ overview: StorageOverviewScanner.Overview) {
            let used = overview.totalCapacity - overview.availableCapacity
            volumeName = overview.volumeName
            usageText = "\(Self.formatBytes(used)) of \(Self.formatBytes(overview.totalCapacity)) used"
            freeSpaceText = Self.formatBytes(overview.availableCapacity)
            totalSize = overview.totalCapacity
            categories = overview.categories.map {
                StorageCategory(name: $0.name, size: $0.size, isEstimate: $0.isEstimate, color: Self.colors[$0.name] ?? .systemBlue)
            }
        }
    }

    // MARK: - UI Components

    private func createStorageBar(categories: [StorageCategory], totalSize: Int64) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 4
        container.layer?.masksToBounds = true

        var previousAnchor: NSLayoutXAxisAnchor?

        for category in categories {
            let segment = NSView()
            segment.wantsLayer = true
            segment.layer?.backgroundColor = category.color.cgColor
            segment.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(segment)

            let widthMultiplier = totalSize > 0 ? CGFloat(category.size) / CGFloat(totalSize) : 0

            NSLayoutConstraint.activate([
                segment.topAnchor.constraint(equalTo: container.topAnchor),
                segment.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                segment.widthAnchor.constraint(equalTo: container.widthAnchor, multiplier: widthMultiplier)
            ])

            if let previous = previousAnchor {
                segment.leadingAnchor.constraint(equalTo: previous).isActive = true
            } else {
                segment.leadingAnchor.constraint(equalTo: container.leadingAnchor).isActive = true
            }

            previousAnchor = segment.trailingAnchor
        }

        return container
    }

    private func createLegend(categories: [StorageCategory]) -> NSView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 12
        stack.alignment = .centerY

        for category in categories {
            let item = createLegendItem(name: category.caption, color: category.color)
            item.toolTip = category.toolTip
            stack.addArrangedSubview(item)
        }

        return stack
    }

    private func createLegendItem(name: String, color: NSColor) -> NSView {
        let container = NSView()

        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.backgroundColor = color.cgColor
        dot.layer?.cornerRadius = 4
        dot.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(dot)

        let label = AppDesignSystem.createLabel(text: name, style: .caption)
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            dot.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            dot.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 8),
            dot.heightAnchor.constraint(equalToConstant: 8),

            label.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            label.topAnchor.constraint(equalTo: container.topAnchor),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        return container
    }

    private func createFreeSpaceBox(text: String) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.3).cgColor
        container.layer?.cornerRadius = 4

        let label = AppDesignSystem.createLabel(text: text, style: .body)
        label.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4)
        ])

        return container
    }
}
