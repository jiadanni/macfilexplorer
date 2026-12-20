//
//  NetworkMountService.swift
//  MacFileExplorer
//
//  Service for managing network volume mounting (NetFS)
//

import Cocoa
import NetFS

enum NetworkMountError: LocalizedError {
    case invalidURL
    case unsupportedScheme
    case cancelled
    case alreadyMounted(URL?)
    case authenticationFailed
    case netFSError(Int32)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return L10n.text("Invalid server address. Please use format: smb://server/share or afp://server/share")
        case .unsupportedScheme:
            return L10n.text("Unsupported server type. Use smb://, afp://, nfs://, or ftp://.")
        case .cancelled:
            return L10n.text("Connection was cancelled.")
        case .alreadyMounted:
            return L10n.text("This server is already mounted.")
        case .authenticationFailed:
            return L10n.text("Authentication failed. Please check your credentials.")
        case .netFSError(let code):
            if code == -6600 {
                return L10n.text("Invalid server address format.")
            }
            return L10n.text("Unable to connect to server. Error code: \(code)")
        }
    }
}

@MainActor
final class NetworkMountService {
    static let shared = NetworkMountService()

    private static let allowedNetworkSchemes: Set<String> = ["smb", "afp", "nfs", "ftp", "ftps", "cifs", "webdav", "http", "https"]
    private static let unencryptedSchemes: Set<String> = ["http", "ftp", "webdav"]

    private init() {}

    func mount(urlString: String, parentWindow: NSWindow?, completion: @escaping @MainActor (Result<URL, NetworkMountError>) -> Void) {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased() else {
            completion(.failure(.invalidURL))
            return
        }

        guard Self.allowedNetworkSchemes.contains(scheme) else {
            completion(.failure(.unsupportedScheme))
            return
        }

        // Security check for unencrypted schemes
        if Self.unencryptedSchemes.contains(scheme) {
            let warnAlert = NSAlert()
            warnAlert.messageText = L10n.text("Unencrypted Connection")
            warnAlert.informativeText = String(
                format: L10n.text("Connecting via '%@' is unencrypted. Credentials and transferred data may be intercepted. Do you want to continue?"),
                scheme.uppercased()
            )
            warnAlert.alertStyle = .warning
            warnAlert.addButton(withTitle: L10n.text("Connect Anyway"))
            warnAlert.addButton(withTitle: L10n.text("Cancel"))

            let proceed = { [weak self] in
                self?.performMount(url: url, parentWindow: parentWindow, completion: completion)
            }

            if let parent = parentWindow {
                warnAlert.beginSheetModal(for: parent) { response in
                    if response == .alertFirstButtonReturn {
                        proceed()
                    } else {
                        completion(.failure(.cancelled))
                    }
                }
            } else {
                if warnAlert.runModal() == .alertFirstButtonReturn {
                    proceed()
                } else {
                    completion(.failure(.cancelled))
                }
            }
            return
        }

        performMount(url: url, parentWindow: parentWindow, completion: completion)
    }

    private func performMount(url: URL, parentWindow: NSWindow?, completion: @escaping @MainActor (Result<URL, NetworkMountError>) -> Void) {
        let progressAlert = NSAlert()
        progressAlert.messageText = L10n.text("Connecting to Server")
        progressAlert.informativeText = url.host ?? url.absoluteString
        progressAlert.addButton(withTitle: L10n.text("Cancel"))

        let spinner = NSProgressIndicator(frame: NSRect(x: 0, y: 0, width: 280, height: 20))
        spinner.style = .bar
        spinner.isIndeterminate = true
        spinner.startAnimation(nil)
        progressAlert.accessoryView = spinner

        var requestID: AsyncRequestID?
        let mountQueue = DispatchQueue(label: "com.macfileexplorer.netfs-mount")

        let openOptions = NSMutableDictionary()
        openOptions[kNetFSAllowSubMountsKey] = true
        openOptions[kNetFSSoftMountKey] = true

        var hasFinished = false
        var sheetWindow: NSWindow?

        let finish: @MainActor (Result<URL, NetworkMountError>) -> Void = { result in
            guard !hasFinished else { return }
            hasFinished = true
            if let sheet = sheetWindow, let parent = parentWindow {
                parent.endSheet(sheet)
            } else {
                progressAlert.window.orderOut(nil)
            }
            completion(result)
        }

        let status = NetFSMountURLAsync(
            url as CFURL,
            nil,
            nil,
            nil,
            openOptions as CFMutableDictionary,
            nil,
            &requestID,
            mountQueue
        ) { [weak self] mountStatus, _, mountPoints in
            let mountArray = mountPoints as? [String]
            DispatchQueue.main.async {
                guard let self = self else { return }
                if mountStatus == 0, let mountPath = mountArray?.first {
                    finish(.success(URL(fileURLWithPath: mountPath)))
                    return
                }

                switch mountStatus {
                case -6600:
                    finish(.failure(.netFSError(-6600)))
                case -6602:
                    let existing = self.findExistingMountPoint(for: url)
                    finish(.failure(.alreadyMounted(existing)))
                case -6003:
                    finish(.failure(.authenticationFailed))
                case ECANCELED:
                    finish(.failure(.cancelled))
                default:
                    finish(.failure(.netFSError(mountStatus)))
                }
            }
        }

        guard status == 0 else {
            completion(.failure(.netFSError(status)))
            return
        }

        if let parent = parentWindow {
            progressAlert.beginSheetModal(for: parent) { response in
                if response == .alertFirstButtonReturn, let reqID = requestID {
                    NetFSMountURLCancel(reqID)
                    finish(.failure(.cancelled))
                }
            }
            sheetWindow = progressAlert.window
        } else {
            // Non-sheet window presentation (avoiding runModal/stopModal race)
            progressAlert.window.center()
            progressAlert.window.makeKeyAndOrderFront(nil)
            sheetWindow = progressAlert.window
        }
    }

    private func findExistingMountPoint(for serverURL: URL) -> URL? {
        let volumesURL = URL(fileURLWithPath: "/Volumes")
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: volumesURL,
            includingPropertiesForKeys: [.volumeURLForRemountingKey],
            options: []
        ) else {
            return nil
        }

        for volume in contents {
            if let remountURL = try? volume.resourceValues(forKeys: [.volumeURLForRemountingKey]).volumeURLForRemounting,
               remountURL.host == serverURL.host {
                return volume
            }
        }
        return nil
    }
}
