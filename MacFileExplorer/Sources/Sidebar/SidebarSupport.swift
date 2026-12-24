import Cocoa

protocol SidebarDelegate: AnyObject {
    func sidebarDidSelectLocation(_ url: URL)
}

struct SidebarItem {
    let name: String
    let url: URL
    let icon: NSImage?
    /// Optional trailing caption, e.g. free space for a volume
    var detail: String?
    /// Whether the row offers an eject button
    var isEjectable = false
}

/// The sidebar sections the user can hide and reorder. Folders always comes last.
enum SidebarSection: CaseIterable {
    case favorites
    case locations

    /// Sections to show, top to bottom.
    static func visible(in settings: SettingsStoreProtocol) -> [SidebarSection] {
        // sidebarOrder 0: Favorites, Recents, Locations. 1: Locations, Favorites, Recents.
        let order: [SidebarSection] = settings.sidebarOrder == 1 ? [.locations, .favorites] : [.favorites, .locations]
        return order.filter { section in
            switch section {
            case .favorites: return settings.showFavorites
            case .locations: return settings.showLocations
            }
        }
    }
}

/// Shared row metrics for the sidebar sections so Favorites, Locations and
/// Folders line up on the same icon/text columns.
enum SidebarMetrics {
    static let rowHeight: CGFloat = 28
    static let headerHeight: CGFloat = 26
    static let sectionSpacing: CGFloat = 14
    /// Inset of the rounded selection from the sidebar edges
    static let rowInset: CGFloat = 10
    /// Icon leading offset inside a flat (non-outline) row
    static let iconLeading: CGFloat = 20

    static func makeRowView() -> NSTableRowView {
        RoundedSelectionRowView(selectionStyle: .neutral, horizontalInset: rowInset)
    }

    static func iconAndLabelConstraints(imageView: NSView, textField: NSView, in cellView: NSView, leading: CGFloat = iconLeading, trailingTo trailingAnchor: NSLayoutXAxisAnchor? = nil) -> [NSLayoutConstraint] {
        [
            imageView.leadingAnchor.constraint(equalTo: cellView.leadingAnchor, constant: leading),
            imageView.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
            imageView.widthAnchor.constraint(equalToConstant: 16),
            imageView.heightAnchor.constraint(equalToConstant: 16),

            textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 8),
            textField.centerYAnchor.constraint(equalTo: cellView.centerYAnchor),
            textField.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor ?? cellView.trailingAnchor, constant: trailingAnchor == nil ? -iconLeading : -6)
        ]
    }
}

/// Holds one sidebar list at its full height. The sidebar itself scrolls, so that its
/// sections read as one continuous list instead of separate scrolling boxes.
final class SidebarListView: NSScrollView {
    private var lastHeight: CGFloat = -1

    init(list: NSTableView) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        hasVerticalScroller = false
        hasHorizontalScroller = false
        verticalScrollElasticity = .none
        horizontalScrollElasticity = .none
        automaticallyAdjustsContentInsets = false
        borderType = .noBorder
        drawsBackground = false
        documentView = list
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    private var contentHeight: CGFloat {
        guard let list = documentView as? NSTableView, list.numberOfRows > 0 else { return 0 }
        return list.rect(ofRow: list.numberOfRows - 1).maxY
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: contentHeight)
    }

    func rowsDidChange() {
        guard contentHeight != lastHeight else { return }
        lastHeight = contentHeight
        invalidateIntrinsicContentSize()
    }

    override func scrollWheel(with event: NSEvent) {
        nextResponder?.scrollWheel(with: event)
    }

    /// Scrolls the sidebar so that `rect`, in the list's coordinates, is visible.
    func revealInSidebar(_ rect: NSRect) {
        guard let list = documentView, let sidebar = superview?.enclosingScrollView, let content = sidebar.documentView else { return }
        sidebar.layoutSubtreeIfNeeded()
        content.scrollToVisible(content.convert(rect, from: list))
    }
}

extension NSTableView {
    var enclosingSidebarList: SidebarListView? { enclosingScrollView as? SidebarListView }
}

/// Table for a flat sidebar section inside a `SidebarListView`.
final class SidebarTableView: NSTableView {
    override func tile() {
        super.tile()
        enclosingSidebarList?.rowsDidChange()
    }

    override func scrollRowToVisible(_ row: Int) {
        super.scrollRowToVisible(row)
        enclosingSidebarList?.revealInSidebar(rect(ofRow: row))
    }
}

// Custom button with hover effect
class HoverButton: NSButton {
    private var trackingArea: NSTrackingArea?
    private var isHovering = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingArea = trackingArea {
            removeTrackingArea(trackingArea)
        }

        let options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways]
        trackingArea = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(trackingArea!)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isHovering = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isHovering = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // Draw circular background on hover
        if isHovering {
            let circlePath = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2))
            AppDesignSystem.Colors.hoverOverlayStrong.setFill()
            circlePath.fill()
        }

        super.draw(dirtyRect)
    }
}
