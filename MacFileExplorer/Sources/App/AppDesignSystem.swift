//
//  AppDesignSystem.swift
//  MacFileExplorer
//
//  Shared design system constants used across the app's chrome
//  (sidebar, toolbar, status bar, terminal, Start Page).
//

import Cocoa

/// App-wide design system. Members under `StartPage` are scoped to the
/// Start Page widget grid; everything else is shared chrome styling.
struct AppDesignSystem {

    // MARK: - Colors

    struct Colors {
        /// Primary accent color for interactive elements
        static var accent: NSColor {
            return NSColor.customAccentColor
        }

        /// Widget/panel background color
        static let widgetBackground = NSColor.controlBackgroundColor

        /// Success/granted permission color
        static let success = NSColor.systemGreen

        /// Warning/partial permission color
        static let warning = NSColor.systemOrange

        /// Error/denied permission color
        static let error = NSColor.systemRed

        /// Inactive/placeholder color
        static let inactive = NSColor.secondaryLabelColor

        /// Stronger hover/pressed overlay (e.g. toolbar icon buttons)
        static var hoverOverlayStrong: NSColor {
            return NSColor.customAccentColor.withAlphaComponent(0.2)
        }

        /// Selection highlight fill (e.g. sidebar row selection)
        static var selectionOverlay: NSColor {
            return NSColor.customAccentColor.withAlphaComponent(0.3)
        }
    }

    // MARK: - Window Chrome

    /// Surface colors for the main window. There are only two surfaces: the translucent
    /// sidebar (`SidebarMaterialView`) and one content surface shared by the tab strip,
    /// toolbar, file list, preview, terminal and status bar.
    struct Chrome {
        static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
            NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            }
        }

        /// Near-black or near-white, whichever contrasts more with `fill` in the current appearance.
        static func contrasting(with fill: NSColor) -> NSColor {
            NSColor(name: nil) { appearance in
                var luminance: CGFloat = 0
                appearance.performAsCurrentDrawingAppearance {
                    guard let color = fill.usingColorSpace(.sRGB) else { return }
                    func linear(_ value: CGFloat) -> CGFloat { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
                    luminance = 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
                }
                return NSColor(white: luminance > 0.18 ? 0.08 : 0.97, alpha: 1)
            }
        }

        /// Everything right of the sidebar (#1E1E1E in dark mode)
        static let contentBackground = dynamic(light: .white, dark: NSColor(white: 0.118, alpha: 1))

        /// Cards on the Start page
        static let cardFill = dynamic(light: NSColor(white: 0, alpha: 0.035), dark: NSColor(white: 1, alpha: 0.045))

        /// Hairline inside content areas (column header, status bar, preview edge)
        static let hairline = dynamic(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.06))

        /// Background of grouped controls such as the view-mode pill and search field
        static let controlFill = dynamic(light: NSColor(white: 0, alpha: 0.05), dark: NSColor(white: 1, alpha: 0.06))

        /// Corner radius of 28 pt toolbar controls: capsules on macOS 26 and later, like the
        /// system search field beside them, rounded rectangles before.
        static let controlRadius: CGFloat = {
            if #available(macOS 26, *) { return 14 }
            return 7
        }()

        /// Selected segment inside the view-mode pill
        static let controlSelectedFill = dynamic(light: .white, dark: NSColor(white: 1, alpha: 0.14))

        /// Selected tab in the tab strip
        static let tabSelectedFill = dynamic(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.12))

        /// Hover fill for borderless toolbar buttons
        static let controlHoverFill = dynamic(light: NSColor(white: 0, alpha: 0.06), dark: NSColor(white: 1, alpha: 0.08))

        /// Alternate-row stripe in the file list
        static let rowStripe = dynamic(light: NSColor(white: 0, alpha: 0.03), dark: NSColor(white: 1, alpha: 0.025))

        /// Neutral sidebar row selection
        static let sidebarSelection = dynamic(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.1))

        /// Tint for folder glyphs in the sidebar (#5AC8FA)
        static let folderTint = dynamic(
            light: NSColor(srgbRed: 0.10, green: 0.60, blue: 0.85, alpha: 1),
            dark: NSColor(srgbRed: 0.353, green: 0.784, blue: 0.980, alpha: 1)
        )

        /// Fill behind an "on" toggle button (accent @ 18%)
        static var toggleOnFill: NSColor {
            NSColor.customAccentColor.withAlphaComponent(0.18)
        }
    }

    // MARK: - Typography

    struct Typography {
        /// Large title for page header
        static let largeTitle = NSFont.systemFont(ofSize: 28, weight: .bold)

        /// Widget title
        static let widgetTitle = NSFont.systemFont(ofSize: 13, weight: .semibold)

        /// Widget subtitle
        static let widgetSubtitle = NSFont.systemFont(ofSize: 13, weight: .regular)

        /// Body text
        static let body = NSFont.systemFont(ofSize: 13, weight: .regular)

        /// Small caption text
        static let caption = NSFont.systemFont(ofSize: 11, weight: .regular)

        /// Button text
        static let button = NSFont.systemFont(ofSize: 13, weight: .medium)

        /// Sidebar section header ("FAVORITES", "LOCATIONS", ...)
        static let sidebarHeader = NSFont.systemFont(ofSize: 11, weight: .semibold)

        /// Sidebar row label (Favorites, Locations, Folder Explorer rows)
        static let sidebarRow = NSFont.systemFont(ofSize: 13, weight: .regular)

        /// Title of a panel header (Terminal, Preview)
        static let panelTitle = NSFont.systemFont(ofSize: 11, weight: .semibold)

        /// Current folder name in the toolbar
        static let toolbarTitle = NSFont.systemFont(ofSize: 15, weight: .semibold)

        /// Breadcrumb path under the toolbar title
        static let toolbarSubtitle = NSFont.systemFont(ofSize: 11, weight: .regular)

        /// Numeric caption (status bar, free-space labels) with aligned digits
        static let captionMonospacedDigits = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)

        /// Monospaced text (terminal output/input)
        static func monospace(weight: NSFont.Weight = .regular) -> NSFont {
            return NSFont.monospacedSystemFont(ofSize: 12, weight: weight)
        }
    }

    // MARK: - Spacing

    struct Spacing {
        /// Extra small spacing (4pt)
        static let xs: CGFloat = 4

        /// Small spacing (8pt)
        static let sm: CGFloat = 8

        /// Medium spacing (12pt)
        static let md: CGFloat = 12

        /// Large spacing (16pt)
        static let lg: CGFloat = 16

        /// Extra large spacing (24pt)
        static let xl: CGFloat = 24

        /// Extra extra large spacing (32pt)
        static let xxl: CGFloat = 32

        /// Widget padding (internal content padding)
        static let widgetPadding: CGFloat = 16

        /// Grid spacing between widgets
        static let gridSpacing: CGFloat = 16
    }

    // MARK: - Layout

    struct Layout {
        /// Widget corner radius
        static let cornerRadius: CGFloat = 12

        /// Small control corner radius (address bar, banners, chips)
        static let controlCornerRadius: CGFloat = 6

        /// Maximum content width for Start Page
        static let maxContentWidth: CGFloat = 760

        /// Minimum widget height
        static let minWidgetHeight: CGFloat = 100

        /// Maximum widget height (before scrolling)
        static let maxWidgetHeight: CGFloat = 400
    }

    // MARK: - Terminal

    /// Colors for the Terminal panel. It shares the content surface and follows the
    /// system appearance like the rest of the window.
    struct Terminal {
        static let background = Chrome.contentBackground
        static let foreground = Chrome.dynamic(light: NSColor(white: 0.13, alpha: 1), dark: NSColor(white: 0.9, alpha: 1))
        static let dimForeground = Chrome.dynamic(light: NSColor(white: 0, alpha: 0.55), dark: NSColor(white: 1, alpha: 0.55))
    }

    /// ANSI 16-color palette (SGR codes 30-37, 90-97), tuned to stay readable on the
    /// content surface in both appearances.
    enum TerminalANSI {
        static let black = color(light: 0x1D1D1F, dark: 0x6B6B70)
        static let red = color(light: 0xC4262E, dark: 0xFF7B72)
        static let green = color(light: 0x1F7A3D, dark: 0x7BCB8B)
        static let yellow = color(light: 0x8A6100, dark: 0xE5C07B)
        static let blue = color(light: 0x1D5FD0, dark: 0x74B0FF)
        static let magenta = color(light: 0x8B3FC2, dark: 0xD0A0F5)
        static let cyan = color(light: 0x0F7480, dark: 0x6FCAD6)
        static let white = color(light: 0x5E5E63, dark: 0xCFCFD4)
        static let brightBlack = color(light: 0x6E6E73, dark: 0x8E8E93)
        static let brightRed = color(light: 0xD93A40, dark: 0xFF9A92)
        static let brightGreen = color(light: 0x2A8A49, dark: 0x98DDA5)
        static let brightYellow = color(light: 0x996D00, dark: 0xF2D399)
        static let brightBlue = color(light: 0x2F70E0, dark: 0x9AC6FF)
        static let brightMagenta = color(light: 0x9C52D1, dark: 0xE0BDFA)
        static let brightCyan = color(light: 0x18818E, dark: 0x93DCE5)
        static let brightWhite = color(light: 0x3A3A3C, dark: 0xF5F5F7)

        /// Indexed by ANSI color number (0-15).
        static let palette: [NSColor] = [
            black, red, green, yellow, blue, magenta, cyan, white,
            brightBlack, brightRed, brightGreen, brightYellow, brightBlue, brightMagenta, brightCyan, brightWhite
        ]

        private static func color(light: UInt32, dark: UInt32) -> NSColor {
            Chrome.dynamic(light: rgb(light), dark: rgb(dark))
        }

        private static func rgb(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }

    // MARK: - Animation

    struct Animation {
        /// Default animation duration
        static let duration: TimeInterval = 0.25

        /// Fast animation duration
        static let fastDuration: TimeInterval = 0.15

        /// Slow animation duration
        static let slowDuration: TimeInterval = 0.4

        /// Spring animation response
        static let springResponse: CGFloat = 0.3

        /// Spring animation damping
        static let springDamping: CGFloat = 0.75
    }

    // MARK: - Icons

    struct Icons {
        /// System icon names used throughout Start Page
        static let start = "star.fill"
        static let folder = "folder.fill"
        static let addFolder = "folder.badge.plus"
        static let document = "doc.fill"
        static let download = "arrow.down.circle.fill"
        static let desktop = "desktopcomputer"
        static let pictures = "photo.fill"
        static let music = "music.note"
        static let applications = "app.fill"
        static let storage = "chart.pie.fill"
        static let checkmark = "checkmark.circle.fill"
        static let warning = "exclamationmark.triangle.fill"
        static let lock = "lock.fill"
        static let unlock = "lock.open.fill"
        static let settings = "gearshape.fill"
        static let terminal = "terminal.fill"
        static let eject = "eject.fill"
        static let newFolder = "folder.badge.plus"
        static let search = "magnifyingglass"
        static let info = "info.circle.fill"
    }

    // MARK: - Widget Sizes

    enum WidgetSize {
        case small   // 1 column
        case medium  // 2 columns
        case large   // Full width

        var columns: Int {
            switch self {
            case .small: return 1
            case .medium: return 2
            case .large: return 3
            }
        }
    }

    // MARK: - Helper Methods

    /// Creates a styled widget container view
    static func createWidgetContainer() -> NSView {
        let container = ChromeSurfaceView(fillColor: Chrome.cardFill)
        container.cornerRadius = Layout.cornerRadius
        return container
    }

    /// Creates a styled button
    static func createButton(title: String, style: ButtonStyle = .primary) -> NSButton {
        let button = NSButton()
        button.title = title
        button.bezelStyle = .rounded
        button.font = Typography.button

        switch style {
        case .primary:
            button.keyEquivalent = "\r"
        case .secondary:
            button.bezelStyle = .texturedRounded
        case .text:
            button.bezelStyle = .inline
            button.isBordered = false
        }

        return button
    }

    enum ButtonStyle {
        case primary
        case secondary
        case text
    }

    /// Creates a styled label
    static func createLabel(text: String, style: LabelStyle = .body) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 0

        switch style {
        case .largeTitle:
            label.font = Typography.largeTitle
        case .title:
            label.font = Typography.widgetTitle
        case .subtitle:
            label.font = Typography.widgetSubtitle
            label.textColor = .secondaryLabelColor
        case .body:
            label.font = Typography.body
        case .caption:
            label.font = Typography.caption
            label.textColor = .tertiaryLabelColor
        }

        return label
    }

    enum LabelStyle {
        case largeTitle
        case title
        case subtitle
        case body
        case caption
    }

    /// Creates a permission status indicator
    static func createStatusIndicator(granted: Bool) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 4

        let icon = NSImageView()
        if let sysImage = NSImage.mfeSymbol(named: granted ? Icons.checkmark : Icons.lock, accessibilityDescription: nil) {
            let useGrayscale = SettingsStore.shared.useGrayscaleIcons
            icon.image = useGrayscale ? sysImage.grayscale() : sysImage
        }
        icon.contentTintColor = .white
        icon.translatesAutoresizingMaskIntoConstraints = false

        container.layer?.backgroundColor = (granted ? Colors.success : Colors.inactive).cgColor
        container.addSubview(icon)

        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 12),
            icon.heightAnchor.constraint(equalToConstant: 12),
            container.widthAnchor.constraint(equalToConstant: 24),
            container.heightAnchor.constraint(equalToConstant: 24)
        ])

        return container
    }
}
