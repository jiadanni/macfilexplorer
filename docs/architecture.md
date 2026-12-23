# Communication & State Architecture

## Communication rules
- Use delegates for 1:1 parent→child (or owner→owned view controller) communication.
- Use `NotificationCenter` only for cross-tree/global events (theme change, permission revocation, app-wide setting changes). Add new notifications to `NotificationNames.swift` with a short comment explaining scope.
- Avoid direct controller references except for ownership (presented/pushed controllers or injected services).

## Current delegate surface (sampling)
- SplitViewControllerDelegate, SplitPaneViewControllerDelegate, TabBarControllerDelegate, FileBrowserDelegate, SidebarDelegate, TerminalViewControllerDelegate, ToolbarDelegate, StartViewControllerDelegate, StorageListViewDelegate.
- Prefer a single delegate per view controller.

## File browser
`FileBrowserViewController` owns the pane and delegates to focused parts: listing and filtering in `FileBrowserDataSource`, selection in `FileBrowserSelectionManager`, drag and drop in `FileBrowserDragDropHandler`, context menus in `FileBrowserContextMenuProvider`, and UI state in the coordinators under `FileBrowser/Coordinators/`. See [ADR-001](ADR-001-CoordinatorPattern.md).

## Terminal
- `PTYSession` owns the pseudo-terminal descriptor. It reads with backpressure (a slow view pauses the program instead of losing output), writes in order on its own queue, and closes the descriptor only after queued writes have run.
- `TerminalViewController` drains a bounded amount per main-thread pass, so the interface stays responsive during a flood. It holds the line being typed; the shell receives it on Return.
- The managed `mfe-integration.zsh` reports prompt state through OSC 133 markers that carry a per-session secret, and provides the Tab-completion widget. Completion and folder sync during later prompts need zsh; other shells run commands but do not report their state.
- `TerminalVisibilityCoordinator` owns panel visibility. A folder passed by "Open in Terminal" is used once; otherwise the terminal follows the active tab.

## State management
- `SettingsStore` wraps `UserDefaults` with typed accessors and is the single source of truth for preferences.
- Conventions for injection, ownership and naming are in [CONVENTIONS.md](CONVENTIONS.md).
