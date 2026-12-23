import Cocoa

final class TabsSettingsViewController: SettingsPaneViewController {
    override func buildContent() {
        addTitle("Tabs:")

        addCheckbox(title: "Restore tabs on reopen", key: .restoreTabsOnReopen)

        addDescription("Automatically restore all open tabs when reopening the application")
    }
}
