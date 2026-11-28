import CoreGraphics
import XCTest
import ContextLensCore
@testable import ContextLensImaging

final class SharedSourceRedactionTests: XCTestCase {
    private let mask = Region(x: 0.1, y: 0.1, width: 0.2, height: 0.2)

    func testAliasesWithMarksFailClosedUnderEveryFilter() throws {
        for alias in ["same-path", "hard-link", "symbolic-link"] {
            var (session, root, image) = try ExportTests().fixture()
            defer { try? FileManager.default.removeItem(at: root) }
            let original = root.appendingPathComponent(session.frames[0].imagePath)
            var peer = session.frames[0]
            peer.id = "frame-002"
            if alias != "same-path" {
                peer.imagePath = "frames/other.png"
                let path = root.appendingPathComponent(peer.imagePath)
                if alias == "hard-link" {
                    try FileManager.default.linkItem(at: original, to: path)
                } else {
                    try FileManager.default.createSymbolicLink(at: path, withDestinationURL: original)
                }
            }
            session.frames.append(peer)
            _ = try session.addAnnotation(frameID: session.frames[0].id, kind: .redaction, region: mask)
            _ = try session.addAnnotation(frameID: peer.id, kind: .rectangle, region: mask)
            try SessionStore.save(session, to: root)
            var loaded = try SessionStore.load(from: root)
            _ = try loaded.addAnnotation(frameID: peer.id, kind: .rectangle, region: mask)
            XCTAssertEqual(loaded.frames.count, 2)

            for annotatedOnly in [true, false] {
                for excludeDuplicates in [true, false] {
                    let options = ExportOptions(annotatedOnly: annotatedOnly, excludeDuplicates: excludeDuplicates)
                    let destination = root.appendingPathComponent(UUID().uuidString)
                    XCTAssertThrowsError(try Exporter.export(loaded, source: root, destination: destination, options: options), alias) {
                        XCTAssertTrue($0.localizedDescription.contains("share an image"), $0.localizedDescription)
                    }
                    XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
                }
            }
            XCTAssertThrowsError(try Images.validateLocalRedactionSources(loaded, in: root))
            XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: root.path).contains { $0.hasPrefix(".contextlens-") })
            XCTAssertEqual(ExportTests().rgb(try Images.load(original), x: 20, y: 20), ExportTests().rgb(image, x: 20, y: 20))
        }
    }

    func testExcludedRedactedOwnerStillProtectsItsSourceAndMaskedOwnerCanExportAlone() throws {
        var (session, root, _) = try ExportTests().fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        var peer = session.frames[0]
        peer.id = "frame-002"
        session.frames.append(peer)
        _ = try session.addAnnotation(frameID: session.frames[0].id, kind: .redaction, region: mask)
        let destination = root.appendingPathComponent("handoff")
        session.frames[0].selected = false
        XCTAssertThrowsError(try Exporter.export(session, source: root, destination: destination, options: .allFrames))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))

        session.frames[0].selected = true
        for _ in 0..<2 {
            _ = try session.addAnnotation(frameID: session.frames[0].id, kind: .rectangle, region: mask)
        }
        let omitDuplicate = ExportOptions(annotatedOnly: false, excludeDuplicates: true)
        XCTAssertNoThrow(try ExportPlan.prepare(session, source: root, options: omitDuplicate))
        let manifest = try Exporter.export(session, source: root, destination: destination, options: omitDuplicate)
        XCTAssertEqual(manifest.frames.map(\.id), [session.frames[0].id])
        let paths = manifest.frames.map(\.imagePath) +
            manifest.issues.flatMap { [$0.annotatedPath, $0.cropPath] } +
            [ContextReport.stateImagePath(frameID: session.frames[0].id)]
        for path in paths {
            let image = try Images.load(destination.appendingPathComponent(path))
            XCTAssertEqual(ExportTests().rgb(image, x: 20, y: 20), [0, 0, 0], path)
        }
    }

    func testSourceReplacementWithIdenticalBytesInvalidatesRedactionPlan() throws {
        var (session, root, _) = try ExportTests().fixture()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent(session.frames[0].imagePath)
        var peer = session.frames[0]
        peer.id = "frame-002"
        peer.imagePath = "frames/other.png"
        let other = root.appendingPathComponent(peer.imagePath)
        try FileManager.default.copyItem(at: original, to: other)
        session.frames.append(peer)
        _ = try session.addAnnotation(frameID: session.frames[0].id, kind: .redaction, region: mask)
        _ = try session.addAnnotation(frameID: peer.id, kind: .rectangle, region: mask)
        let destination = root.appendingPathComponent("handoff")
        let plan = try ExportPlan.prepare(session, source: root)
        let control = try Exporter.export(plan, destination: destination)
        XCTAssertEqual(control.frames.count, 2, "Independent copies remain separate states")
        try FileManager.default.removeItem(at: destination)
        try FileManager.default.removeItem(at: other)
        try FileManager.default.linkItem(at: original, to: other)
        XCTAssertThrowsError(try Exporter.export(plan, destination: destination))
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }
}
