import Cocoa

class SettingsSidebarViewController: NSViewController, NSTableViewDelegate, NSTableViewDataSource {

    weak var delegate: SettingsSidebarDelegate?

    private let sections: [SettingsSection] = SettingsSection.allCases
    private var tableView: NSTableView!
    private var scrollView: NSScrollView!

    override func loadView() {
        view = ChromeSurfaceView(fillColor: AppDesignSystem.Chrome.contentBackground)

        setupTableView()
        setupConstraints()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        if let firstSection = sections.safe(at: 0) {
            delegate?.settingsSidebarDidSelectSection(firstSection)
        }
    }

    private func setupTableView() {
        tableView = NSTableView()
        tableView.delegate = self
        tableView.dataSource = self
        tableView.headerView = nil
        tableView.backgroundColor = .clear
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.style = .plain
        tableView.allowsEmptySelection = false
        tableView.allowsMultipleSelection = false
        tableView.rowHeight = 28
        // Ensure the table view can expand to fill and scroll properly
        tableView.translatesAutoresizingMaskIntoConstraints = true
        tableView.autoresizingMask = [.width]

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SectionColumn"))
        column.width = 200
        tableView.addTableColumn(column)

        scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = tableView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // The visible width excludes a permanent scroll bar; the rows must not run under it.
        scrollView.tile()
        tableView.setFrameSize(NSSize(width: scrollView.contentSize.width, height: tableView.frame.height))
        tableView.sizeLastColumnToFit()
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    // MARK: - NSTableViewDataSource

    func numberOfRows(in tableView: NSTableView) -> Int {
        return sections.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cellIdentifier = NSUserInterfaceItemIdentifier("SettingsSidebarCellView")
        var cellView = tableView.makeView(withIdentifier: cellIdentifier, owner: self) as? SettingsSidebarCellView

        if cellView == nil {
            cellView = SettingsSidebarCellView()
            cellView?.identifier = cellIdentifier
        }

        if let textField = cellView?.textField, let section = sections.safe(at: row) {
            textField.stringValue = section.rawValue
            textField.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        }

        return cellView
    }

    // MARK: - NSTableViewDelegate

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        SidebarMetrics.makeRowView()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let selectedRow = tableView.selectedRow
        if selectedRow >= 0, let selectedSection = sections.safe(at: selectedRow) {
            delegate?.settingsSidebarDidSelectSection(selectedSection)
        }
    }
}
