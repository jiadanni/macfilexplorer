import Cocoa

/// A mounted volume as shown in the sidebar and used by "Eject All".
///
/// Reading volume attributes can block for a long time on a slow disk or an unreachable
/// network share, so `loadAll()` and the eject functions must not be called on the main thread.
struct MountedVolume: Sendable, Equatable {
    let name: String
    let url: URL
    /// Free space caption, or nil when the capacity is unavailable.
    var detail: String?
    var isEjectable = false
    /// Volumes on built-in disks, and the startup volume, are never part of "Eject All".
    var isInternal = false

    private static let resourceKeys: Set<URLResourceKey> = [
        .volumeNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey,
        .volumeIsRootFileSystemKey, .volumeAvailableCapacityForImportantUsageKey
    ]

    static func loadAll() -> [MountedVolume] {
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(resourceKeys),
            options: [.skipHiddenVolumes]
        ) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: resourceKeys) else { return nil }
            return MountedVolume(
                name: values.volumeName ?? url.lastPathComponent,
                url: url,
                detail: freeSpaceDescription(bytes: values.volumeAvailableCapacityForImportantUsage),
                isEjectable: values.volumeIsEjectable == true || values.volumeIsRemovable == true,
                isInternal: values.volumeIsInternal == true || values.volumeIsRootFileSystem == true
            )
        }
    }

    /// "105 GB free", or nil when capacity is unavailable.
    static func freeSpaceDescription(bytes: Int64?) -> String? {
        guard let bytes, bytes > 0 else { return nil }
        let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        return String(format: L10n.text("%@ free"), formatted)
    }

    /// The volumes "Eject All" may touch: external, ejectable and not the system.
    static func ejectAllCandidates(in volumes: [MountedVolume]) -> [MountedVolume] {
        volumes.filter { $0.isEjectable && !$0.isInternal && $0.url.path != "/" }
    }

    /// Ejects each volume and returns a description of every failure.
    static func eject(
        _ volumes: [MountedVolume],
        using ejectDevice: (URL) throws -> Void = { try NSWorkspace.shared.unmountAndEjectDevice(at: $0) },
        isMounted: (URL) -> Bool = isMounted
    ) -> [String] {
        volumes.compactMap { volume in
            // Ejecting a disk also removes its other volumes, which may be later in this list.
            guard isMounted(volume.url) else { return nil }
            do {
                try ejectDevice(volume.url)
                return nil
            } catch {
                return "\(volume.name): \(error.localizedDescription)"
            }
        }
    }

    static func isMounted(_ url: URL) -> Bool {
        let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) ?? []
        return mounted.contains { $0.standardizedFileURL.path == url.standardizedFileURL.path }
    }
}
