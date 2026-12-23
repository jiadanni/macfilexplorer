import Cocoa

// MARK: - ToolbarDelegate

extension FileBrowserViewController: ToolbarDelegate {

    // MARK: - Navigation
    
    func toolbarDidRequestBack() {
        fileBrowserDidBecomeActive()
        navigationCoordinator.goBack()
    }

    func toolbarDidRequestForward() {
        fileBrowserDidBecomeActive()
        navigationCoordinator.goForward()
    }

    func toolbarDidRequestNavigate(to url: URL) {
        fileBrowserDidBecomeActive()
        navigationCoordinator.loadDirectory(url)
    }

    func toolbarDidRequestNavigateToHistoryIndex(_ index: Int) {
        fileBrowserDidBecomeActive()
        navigationCoordinator.navigateToHistoryIndex(index)
    }

    // MARK: - View Options

    func toolbarDidChangeViewMode(_ viewMode: ViewMode) {
        currentViewMode = viewMode
        toolbarViewController?.updateViewModeDisplay(for: viewMode)
        updateZoomControlVisibility()
        viewModeCoordinator.displayFiles(for: viewMode)
    }

    func toolbarDidChangeSortColumn(_ column: String, ascending: Bool) {
        dataSource.setSort(column: column, ascending: ascending)
        dataSource.persistSortPreferences()
        syncSortDisplay()
    }

    func toolbarDidToggleHiddenFiles(show: Bool) {
        // Route through coordinator as SSOT - coordinator will notify observer
        hiddenFilesCoordinator.setVisibility(show)
    }

    func toolbarDidTogglePreviewPane() {
        previewPaneCoordinator.togglePreviewPane()
    }

    // MARK: - Actions

    func toolbarDidRequestNewFolder() {
        contextMenuNewFolder(self)
    }

    func toolbarDidRequestOpenInTerminal() {
        delegate?.toolbarDidRequestOpenInTerminal(from: self)
    }

    // MARK: - Search & Filter

    func toolbarDidSearchTextChange(_ searchText: String) {
        searchFilter = searchText
    }

    func toolbarDidRequestShowFilter() {
        showFilterPanel()
    }

    // MARK: - Layout

    func toolbarDidRequestSplitVertically() {
        delegate?.fileBrowserDidRequestSplit(self, orientation: .vertical)
    }

    func toolbarDidRequestSplitHorizontally() {
        delegate?.fileBrowserDidRequestSplit(self, orientation: .horizontal)
    }

    func toolbarDidRequestClosePane() {
        delegate?.fileBrowserDidRequestClosePane(self)
    }
}

// MARK: - Toolbar Helpers
extension FileBrowserViewController {
    func setClosePaneButtonVisible(_ visible: Bool) {
        toolbarViewController?.setClosePaneButtonVisible(visible)
    }

    func updateSplitButtonsState(_ canAddMore: Bool) {
        toolbarViewController?.updateSplitButtonsState(canAddMore: canAddMore)
    }

    /// Mirrors the current sort in the toolbar menu and the list column headers.
    func syncSortDisplay() {
        toolbarViewController?.updateSortDisplay(column: sortColumn, ascending: sortAscending)
        guard let outlineView else { return }
        for column in outlineView.tableColumns {
            guard let headerCell = column.headerCell as? ChromeTableHeaderCell else { continue }
            headerCell.sortAscending = column.identifier.rawValue == sortColumn ? sortAscending : nil
        }
        outlineView.headerView?.needsDisplay = true
    }

    /// Edit ▸ Find (⌘F). Reached through the responder chain from the focused pane.
    @objc func focusSearchField(_ sender: Any?) {
        toolbarViewController?.focusSearchField()
    }
}
