import Darwin
import Foundation
import ContextLensCore

/// Identity and contents are read from the same open regular file.
struct SourceFileIdentity: Hashable, Sendable {
    let device: dev_t
    let inode: ino_t

    static func inspect(_ url: URL) throws -> SourceFileIdentity {
        try withFile(url) { _, identity in identity }
    }

    static func withFile<T>(_ url: URL, _ body: (FileHandle, SourceFileIdentity) throws -> T) throws -> T {
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard info.st_mode & S_IFMT == S_IFREG else { throw LensError.invalid("Source image is not a regular file.") }
        return try body(handle, SourceFileIdentity(device: info.st_dev, inode: info.st_ino))
    }
}

/// Redactions on any session frame constrain how its source can be used in an output.
struct RedactionSources: Sendable {
    private let owners: [SourceFileIdentity: Set<String>]
    private let references: [Frame]

    init(_ session: Session, in root: URL) throws {
        let masked = Set(session.annotations.filter { $0.kind == .redaction }.map(\.frameID))
        references = session.frames.filter { masked.contains($0.id) }
        var owners = [SourceFileIdentity: Set<String>]()
        for frame in references {
            try Task.checkCancellation()
            do {
                let identity = try Self.identity(for: frame, in: root)
                owners[identity, default: []].insert(frame.id)
            } catch {
                throw LensError.invalid("Cannot verify the source image for a redacted state. Restore the image and try again.")
            }
        }
        self.owners = owners
    }

    var isEmpty: Bool { references.isEmpty }

    func requireUnambiguous(_ frameID: String, identity: SourceFileIdentity) throws {
        if let frameIDs = owners[identity], frameIDs != Set([frameID]) {
            throw LensError.invalid("States share an image with a redacted state. Select only the redacted state or use independent source images before continuing.")
        }
    }

    func verify(in root: URL) throws {
        for frame in references {
            try Task.checkCancellation()
            let identity = try Self.identity(for: frame, in: root)
            guard owners[identity]?.contains(frame.id) == true else {
                throw LensError.invalid("A redacted source image changed. Refresh Hand Off and try again.")
            }
        }
    }

    static func identity(for frame: Frame, in root: URL) throws -> SourceFileIdentity {
        try SourceFileIdentity.inspect(SessionStore.resolve(frame.imagePath, in: root))
    }
}

extension Images {
    package static func validateLocalRedactionSources(_ session: Session, in root: URL) throws {
        try session.validate()
        let sources = try RedactionSources(session, in: root)
        guard !sources.isEmpty else { return }
        for frame in session.frames {
            try sources.requireUnambiguous(frame.id, identity: RedactionSources.identity(for: frame, in: root))
        }
    }
}
