import Cocoa

/// Builds a preview in two steps, so that slow or damaged files never block the interface.
protocol PreviewHandler {
    /// Returns true if this handler can create a preview for the given file
    func canHandle(_ file: FileItem) -> Bool

    /// Whether the preview reads the file. Such previews are only made for regular files.
    var readsFile: Bool { get }

    /// Reads and decodes whatever `makeView` needs. Called on a background thread.
    func loadContent(for file: FileItem) -> Any?

    /// Creates the view for content returned by `loadContent`. Called on the main thread.
    func makeView(for file: FileItem, content: Any?) -> NSView

    /// Returns whether this content supports specific actions
    var supportsRotation: Bool { get }

    /// Rotates the content if supported
    func rotate()
}

extension PreviewHandler {
    var readsFile: Bool { true }
    func loadContent(for file: FileItem) -> Any? { nil }
    var supportsRotation: Bool { false }
    func rotate() {}

    /// Loads and builds in one step.
    func createView(for file: FileItem) -> NSView {
        makeView(for: file, content: loadContent(for: file))
    }
}
