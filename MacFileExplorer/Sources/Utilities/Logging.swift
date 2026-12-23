import Foundation
import os

extension Logger {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.macfileexplorer"
    static let general = Logger(subsystem: subsystem, category: "general")
    static let fileOperations = Logger(subsystem: subsystem, category: "fileOperations")
    static let storage = Logger(subsystem: subsystem, category: "storage")
    static let terminal = Logger(subsystem: subsystem, category: "terminal")
}

/// Records a failure in the system log, in release builds too.
/// `event` is public; `detail` may hold paths, so it is redacted unless a developer opts in.
func logError(_ event: StaticString, detail: @autoclosure () -> String = "", to logger: Logger = .general) {
    let text = detail()
    logger.error("\(event.description, privacy: .public): \(text, privacy: .private)")
    debugLog("\(event): \(text)")
}

/// Simple debug logger that avoids argument evaluation in release builds.
#if DEBUG
func debugLog(_ message: @autoclosure () -> Any, separator: String = " ", terminator: String = "\n") {
    let msg = "\(message())"
    print("DEBUG: \(sanitizeLogMessage(msg))", terminator: terminator)
}

func debugLog(_ items: Any..., separator: String = " ", terminator: String = "\n") {
    let message = items.map { "\($0)" }.joined(separator: separator)
    print("DEBUG: \(sanitizeLogMessage(message))", terminator: terminator)
}
#else
func debugLog(_ message: @autoclosure () -> Any, separator: String = " ", terminator: String = "\n") {
}

func debugLog(_ items: Any..., separator: String = " ", terminator: String = "\n") {
}
#endif

func sanitizePath(_ path: String) -> String {
    let home = NSHomeDirectory()
    return path.replacingOccurrences(of: home, with: "~")
}

func sanitizeLogMessage(_ message: String) -> String {
    sanitizePath(message)
}

/// Measure the execution time of a block of code (for profiling)
func measureTime<T>(_ label: String, block: () -> T) -> T {
    let start = CFAbsoluteTimeGetCurrent()
    let result = block()
    let diff = CFAbsoluteTimeGetCurrent() - start
    debugLog("⏱️ \(label) took \(String(format: "%.4f", diff))s")
    return result
}

/// Safe localized comparison helper.
/// Use this instead of direct localizedStandardCompare calls.
extension String {
    func safeLocalizedCompare(_ other: String) -> ComparisonResult {
        self.localizedStandardCompare(other)
    }
    
    func safeLocalizedCaseInsensitiveCompare(_ other: String) -> ComparisonResult {
        self.localizedCaseInsensitiveCompare(other)
    }
}
