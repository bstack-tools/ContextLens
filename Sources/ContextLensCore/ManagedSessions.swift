import Foundation

/// Whole-session removal is available only through explicit storage actions.
package enum ManagedSessions {
    package static func canDelete(_ folder: URL, id: String, in storage: URL) -> Bool {
        guard Session.safeName(id), folder.lastPathComponent == id,
              let base = try? identity(storage.resolvingSymlinksInPath()),
              let parent = try? identity(folder.deletingLastPathComponent().resolvingSymlinksInPath()),
              base == parent else { return false }
        return (try? identity(folder)) != nil
    }

    package static func delete(_ folder: URL, id: String, in storage: URL) throws {
        guard canDelete(folder, id: id, in: storage) else {
            throw LensError.invalid("Only sessions in the configured storage folder can be deleted here.")
        }
        try FileManager.default.removeItem(at: folder)
    }

    package static func removeExpired(in storage: URL, active: URL?, before cutoff: Date) throws -> Int {
        let base = storage.resolvingSymlinksInPath().standardizedFileURL
        let activeIdentity = try active.map { try identity($0.resolvingSymlinksInPath()) }
        let manager = FileManager.default
        let children = try manager.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)
        var removed = 0
        for folder in children {
            let name = folder.lastPathComponent
            guard Session.safeName(name), let observed = try? identity(folder), observed != activeIdentity,
                  let session = try? SessionStore.load(from: folder), session.id == name,
                  session.createdAt < cutoff, (try? identity(folder)) == observed else { continue }
            try delete(folder, id: name, in: base)
            removed += 1
        }
        return removed
    }

    private struct Identity: Equatable {
        let device: UInt64
        let inode: UInt64
    }

    private static func identity(_ folder: URL) throws -> Identity {
        let values = try FileManager.default.attributesOfItem(atPath: folder.path)
        guard values[.type] as? FileAttributeType == .typeDirectory,
              let device = values[.systemNumber] as? NSNumber,
              let inode = values[.systemFileNumber] as? NSNumber else {
            throw LensError.invalid("Cannot establish a local session directory identity.")
        }
        return Identity(device: device.uint64Value, inode: inode.uint64Value)
    }
}
