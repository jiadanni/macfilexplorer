import Cocoa

extension FileBrowserViewController: FileBrowserNavigationCoordinatorDelegate {
    func navigationCoordinator(_ coordinator: FileBrowserNavigationCoordinator, didRequestLoad url: URL) {
        // The data source drops its search when the folder changes; keep the field in step.
        toolbarViewController?.clearSearchField()
        dataSource.navigate(to: url)
    }

    func navigationCoordinator(_ coordinator: FileBrowserNavigationCoordinator, didUpdateState state: NavigationState) {
        toolbarViewController?.updatePath(
            state.currentURL,
            canGoBack: state.canGoBack,
            canGoForward: state.canGoForward,
            history: state.history,
            currentIndex: state.currentIndex
        )
        // Folders can carry their own stored sort; reflect it in the header indicator.
        syncSortDisplay()
    }
}
