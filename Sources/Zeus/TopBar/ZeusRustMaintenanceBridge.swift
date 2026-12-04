import CZeusVisual
import Foundation
import ZeusCore

/// Swift bridge to the symlink-safe, home-confined, read-only Rust filesystem scanner in `crates/zeus-utils/src/scanner.rs`.
///
/// Rust only reads file metadata (`symlink_metadata`, never follows symlinks, never deletes or mutates files).
/// All destructive moves go through Swift's `FileManager.trashItem` after explicit user action.
enum ZeusRustMaintenanceBridge {
    private static func decodeOwned<T: Decodable>(_ owned: ZeusOwnedBytes, as type: T.Type) -> T? {
        defer { zeus_utils_bytes_free(owned) }
        guard let ptr = owned.ptr, owned.len > 0 else { return nil }
        let data = Data(bytes: ptr, count: owned.len)
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func dirSizeBytes(path: String, allowedRoot: String) -> UInt64 {
        let pathBytes = Array(path.utf8)
        let rootBytes = Array(allowedRoot.utf8)
        return pathBytes.withUnsafeBufferPointer { pBuf in
            rootBytes.withUnsafeBufferPointer { rBuf in
                zeus_utils_dir_size_bytes(pBuf.baseAddress, pBuf.count, rBuf.baseAddress, rBuf.count)
            }
        }
    }

    static func scanCleaner(
        homeDirectory: String,
        installedBundleIDs: [String],
        minAgeDays: UInt64,
        nowEpochSeconds: UInt64 = 0
    ) -> [MaintenanceModels.CleanerCandidate] {
        let homeBytes = Array(homeDirectory.utf8)
        let joinedIDs = installedBundleIDs.joined(separator: "\0")
        let idBytes = Array(joinedIDs.utf8)
        let owned = homeBytes.withUnsafeBufferPointer { hBuf in
            idBytes.withUnsafeBufferPointer { iBuf in
                zeus_utils_scan_cleaner(
                    hBuf.baseAddress,
                    hBuf.count,
                    iBuf.baseAddress,
                    iBuf.count,
                    minAgeDays,
                    nowEpochSeconds
                )
            }
        }
        return decodeOwned(owned, as: [MaintenanceModels.CleanerCandidate].self) ?? []
    }

    static func scanAppLeftovers(
        homeDirectory: String,
        bundleID: String,
        appName: String,
        nowEpochSeconds: UInt64 = 0
    ) -> [MaintenanceModels.AppLeftoverItem] {
        let homeBytes = Array(homeDirectory.utf8)
        let idBytes = Array(bundleID.utf8)
        let nameBytes = Array(appName.utf8)
        let owned = homeBytes.withUnsafeBufferPointer { hBuf in
            idBytes.withUnsafeBufferPointer { iBuf in
                nameBytes.withUnsafeBufferPointer { nBuf in
                    zeus_utils_scan_app_leftovers(
                        hBuf.baseAddress,
                        hBuf.count,
                        iBuf.baseAddress,
                        iBuf.count,
                        nBuf.baseAddress,
                        nBuf.count,
                        nowEpochSeconds
                    )
                }
            }
        }
        return decodeOwned(owned, as: [MaintenanceModels.AppLeftoverItem].self) ?? []
    }

    static func scanMessagingDownloads(
        homeDirectory: String,
        minAgeDays: UInt64,
        minBytes: UInt64,
        nowEpochSeconds: UInt64 = 0
    ) -> [MaintenanceModels.MessagingDownloadItem] {
        let homeBytes = Array(homeDirectory.utf8)
        let owned = homeBytes.withUnsafeBufferPointer { hBuf in
            zeus_utils_scan_messaging_downloads(
                hBuf.baseAddress,
                hBuf.count,
                minAgeDays,
                minBytes,
                nowEpochSeconds
            )
        }
        return decodeOwned(owned, as: [MaintenanceModels.MessagingDownloadItem].self) ?? []
    }
}
