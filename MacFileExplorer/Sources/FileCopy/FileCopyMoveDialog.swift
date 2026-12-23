import Cocoa
import Foundation

class FileCopyMoveDialog: NSWindowController {

    private var progressIndicator: NSProgressIndicator!
    private var speedLabel: NSTextField!
    private var fileQueueTextView: NSTextView!
    private var pauseButton: NSButton!
    private var cancelButton: NSButton!
    private var statusLabel: NSTextField!
    private var titleLabel: NSTextField!

    private var isPaused = false
    private var isCancelling = false
    private(set) var operation: FileOperation?

    private var startTime: Date?
    private var totalBytesProcessed: Int64 = 0
    private var totalBytesToProcess: Int64 = 0
    /// Called once with the result, whether the operation completed, failed or was cancelled.
    var onCompletion: ((FileOperationService.OperationResult) -> Void)?
    /// Called once when the dialog is dismissed so the owner can release it.
    var onClose: (() -> Void)?

    /// Shows the progress of `operation` and starts it.
    init(operation: FileOperation) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 400),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = operation.type == .copy ? L10n.text("Copying Files") : L10n.text("Moving Files")
        window.center()

        super.init(window: window)

        setupUI()

        self.operation = operation
        operation.delegate = self
        startTime = Date()
        operation.start()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    private func setupUI() {
        guard let window = window, let contentView = window.contentView else { return }

        // Main stack view
        let stackView = NSStackView()
        stackView.translatesAutoresizingMaskIntoConstraints = false
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 10
        contentView.addSubview(stackView)

        // Title label
        titleLabel = NSTextField(labelWithString: L10n.text("Preparing files..."))
        titleLabel.font = NSFont.boldSystemFont(ofSize: 14)
        stackView.addArrangedSubview(titleLabel)

        // Status label
        statusLabel = NSTextField(labelWithString: L10n.text("Calculating size..."))
        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        stackView.addArrangedSubview(statusLabel)

        // Progress indicator
        progressIndicator = NSProgressIndicator()
        progressIndicator.translatesAutoresizingMaskIntoConstraints = false
        progressIndicator.style = .bar
        progressIndicator.isIndeterminate = false
        progressIndicator.minValue = 0
        progressIndicator.maxValue = 100
        progressIndicator.doubleValue = 0
        progressIndicator.setAccessibilityLabel(L10n.text("Operation progress"))
        stackView.addArrangedSubview(progressIndicator)

        // Speed label
        speedLabel = NSTextField(labelWithString: "Speed: --")
        speedLabel.font = NSFont.systemFont(ofSize: 11)
        speedLabel.textColor = .secondaryLabelColor
        stackView.addArrangedSubview(speedLabel)

        // File queue section
        let queueLabel = NSTextField(labelWithString: L10n.text("File Queue:"))
        queueLabel.font = NSFont.boldSystemFont(ofSize: 12)
        stackView.addArrangedSubview(queueLabel)

        // Scroll view for file queue
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.autohidesScrollers = true
        stackView.addArrangedSubview(scrollView)

        fileQueueTextView = NSTextView()
        fileQueueTextView.isEditable = false
        fileQueueTextView.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        fileQueueTextView.setAccessibilityLabel(L10n.text("Queued files"))
        scrollView.documentView = fileQueueTextView

        // Buttons
        let buttonStack = NSStackView()
        buttonStack.orientation = .horizontal
        buttonStack.spacing = 10
        stackView.addArrangedSubview(buttonStack)

        pauseButton = NSButton(title: L10n.text("Pause"), target: self, action: #selector(pauseButtonClicked(_:)))
        pauseButton.bezelStyle = .rounded
        pauseButton.setAccessibilityLabel(L10n.text("Pause"))
        buttonStack.addArrangedSubview(pauseButton)

        cancelButton = NSButton(title: L10n.text("Cancel"), target: self, action: #selector(cancelButtonClicked(_:)))
        cancelButton.bezelStyle = .rounded
        cancelButton.setAccessibilityLabel(L10n.text("Cancel"))
        buttonStack.addArrangedSubview(cancelButton)

        // Constraints
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            stackView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            stackView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            stackView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20),

            progressIndicator.widthAnchor.constraint(equalTo: stackView.widthAnchor),
            scrollView.widthAnchor.constraint(equalTo: stackView.widthAnchor),
            scrollView.heightAnchor.constraint(equalToConstant: 150)
        ])
    }

    @objc private func pauseButtonClicked(_ sender: NSButton) {
        isPaused.toggle()
        if isPaused {
            pauseButton.title = L10n.text("Resume")
            pauseButton.setAccessibilityLabel(L10n.text("Resume"))
            operation?.pause()
        } else {
            pauseButton.title = L10n.text("Pause")
            pauseButton.setAccessibilityLabel(L10n.text("Pause"))
            operation?.resume()
        }
    }

    @objc private func cancelButtonClicked(_ sender: NSButton) {
        let alert = NSAlert()
        alert.messageText = L10n.text("Cancel Operation")
        alert.informativeText = L10n.text("Are you sure you want to cancel this operation?")
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.text("Cancel Operation Button"))
        alert.addButton(withTitle: L10n.text("Continue"))

        guard let window = window else { return }
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn {
                self?.cancelOperation()
            }
        }
    }

    private func cancelOperation() {
        guard !isCancelling, let operation else { return }
        isCancelling = true
        pauseButton.isEnabled = false
        cancelButton.isEnabled = false
        titleLabel.stringValue = L10n.text("Cancelling…")
        operation.cancel()
        Task { @MainActor in
            // Items finished before the cancellation stay, and can be undone.
            await operation.waitUntilFinished()
            self.finish()
            self.closeWindow()
        }
    }

    /// Hands the result to the owner once.
    private func finish() {
        guard let operation, let handler = onCompletion else { return }
        onCompletion = nil
        handler(operation.result)
    }

    private func closeWindow() {
        if let window = window, let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            close()
        }
        let handler = onClose
        onClose = nil
        handler?()
    }

    private func updateSpeed() {
        guard let startTime = startTime else { return }

        let elapsed = Date().timeIntervalSince(startTime)
        if elapsed > 0 && totalBytesProcessed > 0 {
            let bytesPerSecond = Double(totalBytesProcessed) / elapsed
            let speedString = ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file)
            speedLabel.stringValue = "Speed: \(speedString)/s"
        }
    }
}

// MARK: - FileOperationDelegate

extension FileCopyMoveDialog: FileOperationDelegate {
    func fileOperationDidStart(totalBytes: Int64, fileCount: Int) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.totalBytesToProcess = totalBytes
            self.statusLabel.stringValue = "\(fileCount) file(s) to process"
        }
    }

    func fileOperationDidProgress(currentFile: String, bytesProcessed: Int64, totalBytes: Int64) {
        Task { @MainActor [weak self] in
            guard let self else { return }

            self.totalBytesProcessed = bytesProcessed
            self.titleLabel.stringValue = "Processing: \(currentFile)"

            if totalBytes > 0 {
                let percentage = Double(bytesProcessed) / Double(totalBytes) * 100
                self.progressIndicator.doubleValue = percentage
            }

            self.updateSpeed()
        }
    }

    func fileOperationDidFinishItem(index: Int, total: Int) {
        Task { @MainActor [weak self] in
            // Renames and clones stream no bytes, so progress is counted in items.
            guard let self, self.totalBytesToProcess == 0, total > 0 else { return }
            self.progressIndicator.doubleValue = Double(index) / Double(total) * 100
        }
    }

    func fileOperationDidComplete() {
        Task { @MainActor [weak self] in
            guard let self, !self.isCancelling else { return }

            self.titleLabel.stringValue = L10n.text("Complete!")
            self.statusLabel.stringValue = L10n.text("All files processed successfully")
            self.progressIndicator.doubleValue = 100
            self.pauseButton.isEnabled = false

            self.cancelButton.isEnabled = false
            self.finish()

            // Auto-close after 2 seconds
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            self.closeWindow()
        }
    }

    func fileOperationDidFail(error: String) {
        Task { @MainActor [weak self] in
            guard let self, !self.isCancelling, let window = self.window else { return }

            let alert = NSAlert()
            alert.messageText = L10n.text("Operation Failed")
            alert.informativeText = error
            alert.alertStyle = .critical
            alert.addButton(withTitle: "OK")
            
            alert.beginSheetModal(for: window) { [weak self] _ in
                // Items handled before the failure may already have been copied or moved.
                self?.finish()
                self?.closeWindow()
            }
        }
    }

    func fileOperationDidUpdateQueue(files: [String]) {
        Task { @MainActor [weak self] in
            guard let self else { return }

            // Using joined for efficient string creation now that the count is limited
            let queueText = files.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n")
            self.fileQueueTextView.string = queueText
        }
    }
}
