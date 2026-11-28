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
            XCTAssertEqual(result.references, ["frame-001": .readable])
            XCTAssertEqual(result.unreferencedPaths, ["frames/frame-interrupted.png"])
            XCTAssertNoThrow(try Images.load(unexpected))
        }
    }

    func testReadableImagesDoNotClaimRasterCompleteness() throws {
        var (session, root, _) = try ExportTests().fixture()
        defer { try? FileManager.default.removeItem(at: root) }

        // The reviewer's 128×128 RGB PNG has one decompressed scanline and a complete IEND.
        let png = try XCTUnwrap(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAIAAABMXPacAAAADUlEQVR4nGNgGAUDCgABgQABM8MrdQAAAABJRU5ErkJggg=="))
        var incomplete = session.frames[0]
        incomplete.id = "incomplete"
        incomplete.imagePath = "frames/frame-incomplete.png"
        incomplete.width = 128
        incomplete.height = 128
        let incompleteURL = root.appendingPathComponent(incomplete.imagePath)
        try png.write(to: incompleteURL)
        session.frames.append(incomplete)

        let inspection = SessionImageInspection.inspect(session, in: root)
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(inspection)) as? [String: Any]
        XCTAssertEqual(body?["references"] as? [String: String],
                       ["frame-001": "readable", "incomplete": "readable"])
        XCTAssertTrue(inspection.message.contains("readable"))
        XCTAssertTrue(inspection.message.contains("Full image data was not verified"))
        XCTAssertEqual(try Data(contentsOf: incompleteURL), png)
    }

    func testInspectionBudgetLeavesUnexaminedReferencesUnchecked() throws {
        var (session, root, _) = try ExportTests().fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        var oversized = session.frames[0]
        oversized.id = "oversized"
        oversized.imagePath = "frames/frame-oversized.png"
        let oversizedURL = root.appendingPathComponent(oversized.imagePath)
        try Data().write(to: oversizedURL)
        let file = try FileHandle(forWritingTo: oversizedURL)
        try file.truncate(atOffset: 64 * 1024 * 1024 + 1)
        try file.close()

        let ordinary = session.frames[0]
        session.frames = [oversized] + (1...256).map { index in
            var frame = ordinary
            frame.id = "frame-\(index)"
            return frame
        }
        let inspection = SessionImageInspection.inspect(session, in: root)
        XCTAssertEqual(inspection.references.count, 257)
        XCTAssertEqual(inspection.references["oversized"], .unchecked)
        XCTAssertEqual(inspection.references["frame-255"]?.rawValue, "readable")
        XCTAssertEqual(inspection.references["frame-256"], .unchecked)
        XCTAssertNil(inspection.unreferencedPaths)
        XCTAssertTrue(inspection.message.contains("could not be fully checked"))
    }

    func testLinkedFramesDirectoryIsNeverEnumeratedForExtras() throws {
        let (session, root, _) = try ExportTests().fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let frames = root.appendingPathComponent("frames")
        let actual = root.appendingPathComponent("storage")
        try FileManager.default.moveItem(at: frames, to: actual)
        try FileManager.default.createSymbolicLink(at: frames, withDestinationURL: actual)
        let result = SessionImageInspection.inspect(session, in: root)
        XCTAssertEqual(result.references, ["frame-001": .readable])
        XCTAssertNil(result.unreferencedPaths)
        XCTAssertFalse(result.message == "Session opened.")
    }
}
