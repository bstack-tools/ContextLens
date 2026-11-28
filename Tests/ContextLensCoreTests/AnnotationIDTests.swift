import XCTest
@testable import ContextLensCore

final class AnnotationIDTests: XCTestCase {
    private let region = Region(x: 0.1, y: 0.1, width: 0.2, height: 0.2)
    private func session(ids: [String] = [], next: Int = 1) -> Session {
        var session = Session(id: "identifier-test", createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        session.frames = [Frame(id: "frame-001", timestampMS: 0, name: "", imagePath: "frames/frame-001.png", width: 1, height: 1)]
        session.annotations = ids.map { Annotation(id: $0, frameID: "frame-001", kind: .rectangle, region: region) }
        session.nextIssueNumber = next
        return session
    }
    private func add(_ session: inout Session) throws -> String {
        try session.addAnnotation(frameID: "frame-001", kind: .rectangle, region: region)
    }

    private func saveLegacy(_ session: Session, to root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try SessionStore.encoder().encode(session).write(to: root.appendingPathComponent("session.json"))
    }

    func testPreviouslyValidMixedCapitalizationSurvivesRoundTripAndAdd() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = session(ids: ["cl-001", "cL-002", "Cl-003"])
        try saveLegacy(original, to: root)
        var loaded = try SessionStore.load(from: root)
        var reserved = original; reserved.nextIssueNumber = 4
        XCTAssertEqual(loaded, reserved)
        XCTAssertEqual(try add(&loaded), "CL-004")
        XCTAssertEqual(loaded.annotations.prefix(3).map(\.id), original.annotations.map(\.id))
        XCTAssertEqual(loaded.nextIssueNumber, 5)
        XCTAssertNoThrow(try loaded.validate())
        try SessionStore.save(loaded, to: root)
        XCTAssertEqual(try SessionStore.load(from: root), loaded)
    }

    func testCounterGapsAndLegacyNonnumericIdentifiersRemainEditable() throws {
        var value = session(ids: ["cl-002", "cL-004", "legacy-note"], next: 10)
        XCTAssertNoThrow(try value.validate())
        XCTAssertEqual(try add(&value), "CL-010")
        XCTAssertEqual(try add(&value), "CL-011")
        XCTAssertEqual(try add(&value), "CL-012")
        XCTAssertEqual(value.nextIssueNumber, 13)
        XCTAssertNoThrow(try value.validate())
    }

    func testLargeCounterSkipsCaseCollisionWithoutTruncation() throws {
        let number = Int(Int32.max) + 1
        var value = session(ids: ["cL-\(number)"], next: number)
        XCTAssertEqual(try add(&value), "CL-\(number + 1)")
        XCTAssertEqual(value.nextIssueNumber, number + 2)
        XCTAssertNoThrow(try value.validate())
    }

    func testExhaustionAndOccupiedLastUsableIDDoNotMutate() throws {
        for value in [session(next: Int.max), session(ids: ["cl-\(Int.max - 1)"], next: Int.max - 1)] {
            var candidate = value
            XCTAssertThrowsError(try add(&candidate))
            XCTAssertEqual(candidate, value)
        }
        var last = session(next: Int.max - 1)
        XCTAssertEqual(try add(&last), "CL-\(Int.max - 1)")
        XCTAssertEqual(last.nextIssueNumber, Int.max)
        XCTAssertNoThrow(try last.validate())
    }

    func testInvalidGeometryPointsAndExistingMetadataDoNotPartiallyMutate() throws {
        for invalid in [session(next: 0), session(ids: ["cl-001", "CL-001"], next: 2)] {
            var value = invalid
            XCTAssertThrowsError(try add(&value))
            XCTAssertEqual(value, invalid)
        }
        var value = session(ids: ["cl-001"])
        let before = value
        XCTAssertThrowsError(try value.addAnnotation(frameID: "frame-001", kind: .rectangle, region: Region(x: 1, y: 0, width: 0.2, height: 0.2)))
        XCTAssertThrowsError(try value.addAnnotation(frameID: "frame-001", kind: .highlight, region: region, points: [Point(x: .nan, y: 0)]))
        XCTAssertEqual(value, before)
    }

    func testUndoRedoAndDeletedGapsNeverReuseAllocatedIdentifiers() throws {
        var value = session(ids: ["cl-001"]), history = SessionHistory()
        history.checkpoint(value)
        XCTAssertEqual(try add(&value), "CL-002")
        let added = value
        value = try XCTUnwrap(history.undo(value))
        XCTAssertEqual(value.annotations.map(\.id), ["cl-001"])
        XCTAssertEqual(value.nextIssueNumber, 3)
        XCTAssertEqual(try XCTUnwrap(history.redo(value)), added)
        value = try XCTUnwrap(history.undo(added))
        XCTAssertEqual(try add(&value), "CL-003")
        value.annotations.removeAll { $0.id == "CL-003" }
        XCTAssertEqual(try add(&value), "CL-004")
        XCTAssertNoThrow(try value.validate())
    }
}

extension AnnotationIDTests {
    func testLoadedLegacyIDsRemainReservedWhenDeletedBeforeFirstAddition() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = session(ids: ["cl-001", "cL-007"])
        try saveLegacy(original, to: root)
        let before = try Data(contentsOf: root.appendingPathComponent("session.json"))
        var loaded = try SessionStore.load(from: root)
        XCTAssertEqual(loaded.annotations, original.annotations)
        XCTAssertEqual(loaded.schemaVersion, 1)
        loaded.annotations.removeAll()
        XCTAssertEqual(try add(&loaded), "CL-008")
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("session.json")), before)
    }

    func testLegacyReservationAtExhaustionDoesNotMutateRejectedAddition() throws {
        var value = session(ids: ["cl-\(Int.max)"], next: 1)
        let before = value
        XCTAssertThrowsError(try add(&value))
        XCTAssertEqual(value, before)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try saveLegacy(value, to: root)
        let loaded = try SessionStore.load(from: root)
        XCTAssertEqual(loaded.annotations, before.annotations)
        XCTAssertEqual(loaded.nextIssueNumber, Int.max)
        XCTAssertNoThrow(try loaded.validate())
    }
}
