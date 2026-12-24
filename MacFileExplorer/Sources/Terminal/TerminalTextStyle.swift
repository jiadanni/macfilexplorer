import Cocoa

/// The text style selected by SGR escape sequences (`ESC [ … m`).
/// Unset colours follow the terminal's defaults, so they adapt to light and dark mode.
struct TerminalTextStyle {
    var foreground: NSColor?
    var background: NSColor?
    var isBold = false
    var isDim = false
    var isItalic = false
    var isUnderlined = false
    var isStruckThrough = false
    var isInverse = false

    /// Applies the numbers of one SGR sequence, left to right.
    mutating func apply(_ codes: [Int]) {
        var index = 0
        while index < codes.count {
            let code = codes[index]
            switch code {
            case 38, 48:
                let (color, consumed) = Self.extendedColor(codes[(index + 1)...])
                if let color {
                    if code == 38 { foreground = color } else { background = color }
                }
                // Skip the parameters so they are not misread as codes (e.g. the 31 in 38;5;31).
                index += consumed
            case 30...37: foreground = AppDesignSystem.TerminalANSI.palette[code - 30]
            case 90...97: foreground = AppDesignSystem.TerminalANSI.palette[code - 90 + 8]
            case 40...47: background = AppDesignSystem.TerminalANSI.palette[code - 40]
            case 100...107: background = AppDesignSystem.TerminalANSI.palette[code - 100 + 8]
            case 39: foreground = nil
            case 49: background = nil
            default: applyAttribute(code)
            }
            index += 1
        }
    }

    private mutating func applyAttribute(_ code: Int) {
        switch code {
        case 0: self = TerminalTextStyle()
        case 1: isBold = true
        case 2: isDim = true
        case 3: isItalic = true
        case 4: isUnderlined = true
        case 7: isInverse = true
        case 9: isStruckThrough = true
        case 22: (isBold, isDim) = (false, false)
        case 23: isItalic = false
        case 24: isUnderlined = false
        case 27: isInverse = false
        case 29: isStruckThrough = false
        default: break
        }
    }

    var attributes: [NSAttributedString.Key: Any] {
        var textColor = foreground ?? AppDesignSystem.Terminal.foreground
        var fillColor = background
        if let background, !isInverse, foreground.map({ Self.neutralColors.contains($0) }) ?? true {
            textColor = Self.readableColor(on: background)
        }
        if isInverse {
            (textColor, fillColor) = (background ?? AppDesignSystem.Terminal.background, textColor)
        }
        if isDim { textColor = textColor.withAlphaComponent(0.6) }

        var result = Self.baseAttributes
        result[.foregroundColor] = textColor
        if isBold || isItalic { result[.font] = Self.font(bold: isBold, italic: isItalic) }
        if let fillColor { result[.backgroundColor] = fillColor }
        if isUnderlined { result[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if isStruckThrough { result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return result
    }

    // MARK: - Contrast

    private static let neutralColors: [NSColor] = [
        AppDesignSystem.TerminalANSI.black, AppDesignSystem.TerminalANSI.white, AppDesignSystem.TerminalANSI.brightWhite
    ]

    /// Black, white or no text colour on a fill: whichever of the two reads better.
    private static func readableColor(on fill: NSColor) -> NSColor {
        AppDesignSystem.Chrome.contrasting(with: fill)
    }

    // MARK: - Metrics

    private static let lineHeightMultiple: CGFloat = 1.15

    /// Size of one character cell, used to report the window size to the shell.
    static let cellSize: NSSize = {
        let font = AppDesignSystem.Typography.monospace()
        let width = ("0" as NSString).size(withAttributes: [.font: font]).width
        return NSSize(width: width, height: NSLayoutManager().defaultLineHeight(for: font) * lineHeightMultiple)
    }()

    /// Plain text. Tab stops sit every eight characters, which is what `ls` and friends assume.
    static let baseAttributes: [NSAttributedString.Key: Any] = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = lineHeightMultiple
        paragraph.lineBreakMode = .byCharWrapping
        paragraph.tabStops = []
        paragraph.defaultTabInterval = cellSize.width * 8
        return [
            .font: AppDesignSystem.Typography.monospace(),
            .foregroundColor: AppDesignSystem.Terminal.foreground,
            .paragraphStyle: paragraph
        ]
    }()

    private static func font(bold: Bool, italic: Bool) -> NSFont {
        let font = AppDesignSystem.Typography.monospace(weight: bold ? .semibold : .regular)
        guard italic else { return font }
        return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: font.pointSize) ?? font
    }

    // MARK: - Extended colours

    /// Parses what follows a 38 or 48: `5;<n>` or `2;<r>;<g>;<b>`.
    private static func extendedColor(_ parameters: ArraySlice<Int>) -> (color: NSColor?, consumed: Int) {
        let values = Array(parameters)
        switch values.first {
        case 5:
            return (values.count > 1 ? xterm256Color(values[1]) : nil, 2)
        case 2:
            guard values.count > 3 else { return (nil, 4) }
            func component(_ value: Int) -> CGFloat { CGFloat(min(max(value, 0), 255)) / 255 }
            return (NSColor(srgbRed: component(values[1]), green: component(values[2]), blue: component(values[3]), alpha: 1), 4)
        default:
            return (nil, 0)
        }
    }

    private static func xterm256Color(_ number: Int) -> NSColor? {
        switch number {
        case 0..<16:
            return AppDesignSystem.TerminalANSI.palette[number]
        case 16..<232:
            let value = number - 16
            func component(_ step: Int) -> CGFloat { step == 0 ? 0 : CGFloat(55 + 40 * step) / 255 }
            return NSColor(srgbRed: component(value / 36), green: component((value / 6) % 6), blue: component(value % 6), alpha: 1)
        case 232..<256:
            let gray = CGFloat(8 + 10 * (number - 232)) / 255
            return NSColor(srgbRed: gray, green: gray, blue: gray, alpha: 1)
        default:
            return nil
        }
    }
}
