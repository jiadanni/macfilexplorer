import Cocoa

final class AppearanceSettingsViewController: SettingsPaneViewController {
    override var layout: Layout { .scrolling }

    override func buildContent() {
        // Folder color feature is currently disabled because it does not work reliably
        // across all macOS environments (see issue tracker). Hide the UI to avoid
        // confusing users. The underlying ColorManager is a no-op.
        addTitle("Folder Color: (disabled)", size: NSFont.systemFontSize + 2)

        addDescription("Folder color customization is disabled in Appearance Settings.\nConsider using custom icon sets instead.", wrapWidth: 450)

        addSpacer(12)
        addCheckbox(title: "Use grayscale icons", key: .useGrayscaleIcons)
        addCheckbox(title: "Use grayscale window controls (traffic lights)", key: .useGrayscaleWindowControls)
    }
}
