//
//  QuickActionsWidgetView.swift
//  MacFileExplorer
//
//  Quick actions widget for Start Page
//

import Cocoa

class QuickActionsWidgetView: StartWidgetView {

    init() {
        super.init(title: L10n.text("Quick Actions"), icon: AppDesignSystem.Icons.settings, dismissible: false)
        setupContent()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupContent()
    }

    override func setupContent() {
        struct QuickActionEntry {
            let title: String
            let icon: String
            let action: Selector
        }

        // Action buttons
        let actions: [QuickActionEntry] = [
            QuickActionEntry(title: L10n.text("New Folder"), icon: AppDesignSystem.Icons.newFolder, action: #selector(newFolderTapped)),
            QuickActionEntry(title: L10n.text("Open Terminal"), icon: AppDesignSystem.Icons.terminal, action: #selector(openTerminalTapped)),
            QuickActionEntry(title: L10n.text("Storage Analyzer"), icon: AppDesignSystem.Icons.storage, action: #selector(storageAnalyzerTapped)),
            QuickActionEntry(title: L10n.text("Eject All Drives"), icon: AppDesignSystem.Icons.eject, action: #selector(ejectAllTapped))
        ]

        contentView.addFilling(StartTileButton.grid(of: actions.map {
            StartTileButton(title: $0.title, symbolName: $0.icon, target: self, action: $0.action)
        }))
    }

    @objc private func newFolderTapped() {
        delegate?.widgetDidRequestAction(.newFolder, widget: self)
    }

    @objc private func openTerminalTapped() {
        delegate?.widgetDidRequestAction(.openTerminal, widget: self)
    }

    @objc private func storageAnalyzerTapped() {
        delegate?.widgetDidRequestAction(.openStorageAnalyzer, widget: self)
    }

    @objc private func ejectAllTapped() {
        delegate?.widgetDidRequestAction(.ejectAll, widget: self)
    }
}
