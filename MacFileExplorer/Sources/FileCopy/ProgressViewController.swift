import Cocoa

class ProgressViewController: NSViewController {

    private var progressIndicator: NSProgressIndicator!
    private var statusLabel: NSTextField!
    private var cancelButton: NSButton!
    private var totalBytes: Int64 = 0
    /// Stops the operation. The sheet stays up until the operation has cleaned up.
    var onCancel: (() -> Void)?

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        setupUI()
    }

    private func setupUI() {
        progressIndicator = NSProgressIndicator()
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        progressIndicator.isIndeterminate = false
        progressIndicator.minValue = 0
        progressIndicator.maxValue = 100
        view.addSubview(progressIndicator)

        statusLabel = NSTextField(labelWithString: "Starting...")
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.alignment = .center
        view.addSubview(statusLabel)

        cancelButton = NSButton(title: L10n.text("Cancel"), target: self, action: #selector(cancelClicked))
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.isHidden = onCancel == nil
        view.addSubview(cancelButton)

        NSLayoutConstraint.activate([
            progressIndicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            progressIndicator.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -24),
            progressIndicator.widthAnchor.constraint(equalToConstant: 250),

            statusLabel.topAnchor.constraint(equalTo: progressIndicator.bottomAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            cancelButton.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 12),
            cancelButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cancelButton.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -12)
        ])
    }

    func updateProgress(percent: Double, status: String) {
        _ = view // may be called before the sheet is on screen
        progressIndicator.doubleValue = percent
        statusLabel.stringValue = status
    }

    @objc private func cancelClicked() {
        cancelButton.isEnabled = false
        statusLabel.stringValue = L10n.text("Cancelling…")
        onCancel?()
    }
}

// MARK: - FileOperationDelegate

extension ProgressViewController: FileOperationDelegate {
    func fileOperationDidStart(totalBytes: Int64, fileCount: Int) {
        Task { @MainActor in self.totalBytes = totalBytes }
    }

    func fileOperationDidProgress(currentFile: String, bytesProcessed: Int64, totalBytes: Int64) {
        Task { @MainActor in
            guard totalBytes > 0, !currentFile.isEmpty else { return }
            self.updateProgress(percent: Double(bytesProcessed) / Double(totalBytes) * 100, status: "Processing: \(currentFile)")
        }
    }

    func fileOperationDidFinishItem(index: Int, total: Int) {
        Task { @MainActor in
            guard self.totalBytes == 0, total > 0 else { return }
            self.updateProgress(percent: Double(index) / Double(total) * 100, status: "\(index) of \(total)")
        }
    }

    // The manager dismisses the sheet and reports the result.
    func fileOperationDidComplete() {}
    func fileOperationDidFail(error: String) {}
    func fileOperationDidUpdateQueue(files: [String]) {}
}
