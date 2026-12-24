import Cocoa

/// Borderless rounded tile with an accent icon and a title, used on the Start page.
final class StartTileButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var isHovering = false {
        didSet { needsDisplay = true }
    }

    init(title: String, symbolName: String, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        self.target = target
        self.action = action
        isBordered = false
        setButtonType(.momentaryChange)
        image = Self.icon(named: symbolName)
        imagePosition = .imageLeading
        imageHugsTitle = true
        alignment = .left
        lineBreakMode = .byTruncatingTail
        contentTintColor = .customAccentColor
        attributedTitle = NSAttributedString(string: "  " + title, attributes: [
            .font: AppDesignSystem.Typography.body,
            .foregroundColor: NSColor.labelColor
        ])
        setAccessibilityLabel(title)
        translatesAutoresizingMaskIntoConstraints = false
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        heightAnchor.constraint(equalToConstant: 40).isActive = true
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// Symbols differ in width; centring them in one size lines up the titles beside them.
    private static func icon(named symbolName: String) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        guard let symbol = NSImage.mfeSymbol(named: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return nil }
        let icon = NSImage(size: NSSize(width: 22, height: 20), flipped: false) { bounds in
            symbol.draw(in: NSRect(
                x: bounds.midX - symbol.size.width / 2, y: bounds.midY - symbol.size.height / 2,
                width: symbol.size.width, height: symbol.size.height
            ))
            return true
        }
        icon.isTemplate = true
        return icon
    }

    override static var cellClass: AnyClass? {
        get { TileCell.self }
        set { _ = newValue }
    }

    /// Insets the icon and title from the tile's edge.
    private final class TileCell: NSButtonCell {
        override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
            super.drawInterior(withFrame: cellFrame.insetBy(dx: 12, dy: 0), in: controlView)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovering = true }
    override func mouseExited(with event: NSEvent) { isHovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let fill = isHovering ? AppDesignSystem.Chrome.tabSelectedFill : AppDesignSystem.Chrome.controlFill
        fill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
        super.draw(dirtyRect)
    }

    /// Arranges tiles in rows of two equally wide columns.
    static func grid(of tiles: [NSView]) -> NSStackView {
        let rows = stride(from: 0, to: tiles.count, by: 2).map { index -> NSView in
            let row = NSStackView(views: [tiles[index], index + 1 < tiles.count ? tiles[index + 1] : NSView()])
            row.distribution = .fillEqually
            row.spacing = AppDesignSystem.Spacing.sm
            return row
        }
        let grid = NSStackView(views: rows)
        grid.orientation = .vertical
        grid.spacing = AppDesignSystem.Spacing.sm
        grid.translatesAutoresizingMaskIntoConstraints = false
        rows.forEach { $0.widthAnchor.constraint(equalTo: grid.widthAnchor).isActive = true }
        return grid
    }
}

extension NSView {
    /// Adds `subview` so that it fills this view.
    func addFilling(_ subview: NSView) {
        addSubview(subview)
        NSLayoutConstraint.activate([
            subview.topAnchor.constraint(equalTo: topAnchor),
            subview.leadingAnchor.constraint(equalTo: leadingAnchor),
            subview.trailingAnchor.constraint(equalTo: trailingAnchor),
            subview.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
}
