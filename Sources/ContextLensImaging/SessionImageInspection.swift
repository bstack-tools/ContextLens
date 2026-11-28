import Foundation
import ImageIO
import ContextLensCore

/// Bounded, read-only checks. Extra files are kept even if the scan cannot classify them.
package struct SessionImageInspection: Encodable, Sendable {
    package enum State: String, Encodable, Sendable {
        /// ImageIO returned an image with the recorded dimensions. Full raster completeness is unverified.
        case readable
        case missing, corrupt, unreadable, unsupportedReference, dimensionMismatch, unchecked
    }

    package let references: [String: State]
    /// Nil means that the directory or a retained reference could not be fully inventoried.
    package let unreferencedPaths: [String]?

    package func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(references, forKey: .references)
        try values.encode(unreferencedPaths, forKey: .unreferencedPaths)
    }

    private enum CodingKeys: String, CodingKey { case references, unreferencedPaths }

    package var message: String {
        let unavailable = references.values.contains { $0 != .readable && $0 != .unchecked }
        if unavailable { return "Session opened. Some saved images are unavailable or do not match their metadata." }
        if unreferencedPaths?.isEmpty == false { return "Session opened. Extra frame files remain in the session folder." }
        if unreferencedPaths == nil || references.values.contains(.unchecked) {
            return "Session opened. Some images could not be fully checked."
        }
        if references.values.contains(.readable) {
            return "Session opened. Saved images are readable. Full image data was not verified."
        }
        return "Session opened."
    }

    package static func inspect(_ session: Session, in root: URL) -> SessionImageInspection {
        var references = [String: State]()
        var retained = Set<SourceFileIdentity>()
        var inventoryComplete = true
        for (index, frame) in session.frames.enumerated() {
            guard index < 256, !Task.isCancelled else {
                references[frame.id] = .unchecked
                inventoryComplete = false
                continue
            }
            guard let url = try? SessionStore.resolve(frame.imagePath, in: root) else {
                references[frame.id] = .unsupportedReference
                inventoryComplete = false
                continue
            }
            do {
                references[frame.id] = try autoreleasepool {
                    try SourceFileIdentity.withFile(url) { handle, identity in
                        retained.insert(identity)
                        return try inspect(handle, frame: frame)
                    }
                }
            } catch let error as POSIXError where error.code == .ENOENT || error.code == .ENOTDIR {
                references[frame.id] = .missing
                inventoryComplete = false
            } catch is LensError {
                references[frame.id] = .unsupportedReference
                inventoryComplete = false
            } catch {
                references[frame.id] = .unreadable
                inventoryComplete = false
            }
        }

        let extras = inventoryComplete ? unreferenced(in: root, retaining: retained) : nil
        return SessionImageInspection(references: references, unreferencedPaths: extras)
    }

    private static func inspect(_ file: FileHandle, frame: Frame) throws -> State {
        let maxEncodedBytes = 64 * 1024 * 1024
        let maxPixels = 32 * 1024 * 1024
        let length = try file.seekToEnd()
        guard length <= maxEncodedBytes else { return .unchecked }
        try file.seek(toOffset: 0)
        let data = try file.read(upToCount: maxEncodedBytes + 1) ?? Data()
        guard data.count <= maxEncodedBytes else { return .unchecked }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, height > 0 else { return .corrupt }
        guard width <= maxPixels / height else { return .unchecked }
        let decodeOptions = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, decodeOptions),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { return .corrupt }
        return image.width == frame.width && image.height == frame.height ? .readable : .dimensionMismatch
    }

    private static func unreferenced(in root: URL, retaining retained: Set<SourceFileIdentity>) -> [String]? {
        let folder = root.appendingPathComponent("frames", isDirectory: true)
        let manager = FileManager.default
        let attributes: [FileAttributeKey: Any]
        do { attributes = try manager.attributesOfItem(atPath: folder.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return [] }
        catch { return nil }
        guard attributes[.type] as? FileAttributeType == .typeDirectory else { return nil }
        var failed = false
        guard let entries = manager.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                               options: [.skipsSubdirectoryDescendants], errorHandler: { _, _ in
            failed = true
            return false
        }) else { return nil }
        var extras: [String] = []
        for (index, entry) in entries.enumerated() {
            guard index < 4096, !Task.isCancelled, let url = entry as? URL else { return nil }
            let name = url.lastPathComponent
            guard name.hasPrefix("frame-"), url.pathExtension.lowercased() == "png" else { continue }
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey]) else { return nil }
            guard values.isRegularFile == true else { continue }
            guard let identity = try? SourceFileIdentity.inspect(url) else { return nil }
            if !retained.contains(identity) { extras.append("frames/" + name) }
        }
        return failed ? nil : extras.sorted()
    }
}
