import Cocoa

final class SidebarSettingsViewController: SettingsPaneViewController {
    override func buildContent() {
        addTitle("Folder Explorer:")

        addCheckbox(title: "Expand to current directory by default", key: .expandSidebarToCurrentDirectory)

        addDescription("Automatically expand the folder explorer to the currently active directory.")

        addTitle("Visibility:")

        addCheckbox(title: "Show Favorites", key: .showFavorites)
        addCheckbox(title: "Show Recents", key: .showRecents)
        addCheckbox(title: "Show Locations", key: .showLocations)

        addTitle("Order:")

        let segmentedControl = NSSegmentedControl(labels: ["Favorites, Recents, Locations", "Locations, Favorites, Recents"], trackingMode: .selectOne, target: self, action: #selector(sidebarOrderChanged(_:)))
        let order = pending.int(for: .sidebarOrder) ?? 0
        segmentedControl.selectedSegment = (0..<segmentedControl.segmentCount).contains(order) ? order : 0
        stackView.addArrangedSubview(segmentedControl)
    }

    @objc func sidebarOrderChanged(_ sender: NSSegmentedControl) {
        pending.setValue(sender.selectedSegment, forKey: UserDefaults.Keys.sidebarOrder.rawValue)
    }
}
