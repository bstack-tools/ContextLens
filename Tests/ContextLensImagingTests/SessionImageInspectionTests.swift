import XCTest
import ContextLensCore
@testable import ContextLensImaging

final class SessionImageInspectionTests: XCTestCase {
    func testReferenceErrorsAreDistinguishedAndInventoryAdmitsUncertainty() throws {
        var (session, root, _) = try ExportTests().fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        session.frames[0].width += 1
        var corrupt = session.frames[0]
        corrupt.id = "corrupt"
        corrupt.imagePath = "frames/frame-corrupt.png"
        try Data("not an image".utf8).write(to: root.appendingPathComponent(corrupt.imagePath))
        var missing = corrupt
        missing.id = "missing"
        missing.imagePath = "frames/frame-missing.png"
        var directory = corrupt
        directory.id = "directory"
        directory.imagePath = "frames/frame-directory.png"
        try FileManager.default.createDirectory(at: root.appendingPathComponent(directory.imagePath), withIntermediateDirectories: false)
        session.frames += [corrupt, missing, directory]
        let result = SessionImageInspection.inspect(session, in: root)
        XCTAssertEqual(result.references, ["frame-001": .dimensionMismatch, "corrupt": .corrupt,
                                           "missing": .missing, "directory": .unsupportedReference])
        XCTAssertNil(result.unreferencedPaths)
        XCTAssertTrue(result.message.contains("unavailable"))
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(result)) as? [String: Any]
        XCTAssertTrue(body?["unreferencedPaths"] is NSNull)
    }

    func testMetadataOnlyQuitPreservesFilesAddedAfterReopenAndSupportsUndo() throws {
        let (session, root, image) = try ExportTests().fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        try SessionStore.save(session, to: root)
        var opened = try SessionStore.load(from: root)
        XCTAssertEqual(SessionImageInspection.inspect(opened, in: root).unreferencedPaths, [])
        let unexpected = root.appendingPathComponent("frames/frame-interrupted.png")
        try Images.png(image, to: unexpected)
        var history = SessionHistory()
        history.checkpoint(opened)
        opened.frames.removeAll()
        try SessionStore.save(opened, to: root)
        let restored = try XCTUnwrap(history.undo(opened))
        for _ in 0..<2 {
            try SessionStore.save(restored, to: root)
            let reopened = try SessionStore.load(from: root)
            let result = SessionImageInspection.inspect(reopened, in: root)
            XCTAssertEqual(result.references, ["frame-001": .valid])
            XCTAssertEqual(result.unreferencedPaths, ["frames/frame-interrupted.png"])
            XCTAssertNoThrow(try Images.load(unexpected))
        }
    }

    func testLinkedFramesDirectoryIsNeverEnumeratedForExtras() throws {
        let (session, root, _) = try ExportTests().fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let frames = root.appendingPathComponent("frames")
        let actual = root.appendingPathComponent("storage")
        try FileManager.default.moveItem(at: frames, to: actual)
        try FileManager.default.createSymbolicLink(at: frames, withDestinationURL: actual)
        let result = SessionImageInspection.inspect(session, in: root)
        XCTAssertEqual(result.references, ["frame-001": .valid])
        XCTAssertNil(result.unreferencedPaths)
        XCTAssertFalse(result.message == "Session opened.")
    }
}
