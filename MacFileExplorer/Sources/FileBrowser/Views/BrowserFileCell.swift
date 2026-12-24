import Cocoa

/// Cell for the columns view: icon and name on one centre line, like the other views.
/// `NSBrowser` draws the selection behind it and the arrow of a folder beside it.
final class BrowserFileCell: NSBrowserCell {
    private static let iconSize: CGFloat = 16

    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        var textLeading = cellFrame.minX + 6
        if let image {
            let iconRect = NSRect(
                x: textLeading, y: cellFrame.midY - Self.iconSize / 2,
                width: Self.iconSize, height: Self.iconSize
            )
            image.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            textLeading = iconRect.maxX + 7
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let isEmphasized = backgroundStyle == .emphasized
        let text = NSAttributedString(string: title, attributes: [
            .font: AppDesignSystem.Typography.body,
            .foregroundColor: isEmphasized ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor,
            .paragraphStyle: paragraph
        ])
        let height = ceil(text.size().height)
        text.draw(in: NSRect(
            x: textLeading, y: cellFrame.midY - height / 2,
            width: max(0, cellFrame.maxX - textLeading - 4), height: height
        ))
    }
}
