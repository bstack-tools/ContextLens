import XCTest
@testable import ContextLensCore

final class CaptureEventsTests: XCTestCase {
    func testEventArrivingWhileProcessingDoesNotRenameTheAcceptedSampleOrGetCleared() {
        var events = CaptureEvents()
        let run = events.begin()
        events.record(caption: "first", label: "A", generation: run)
        let accepted = events.pending
        events.record(caption: "second", label: "B", generation: run)
        events.consume(accepted, generation: run)
        XCTAssertEqual(accepted?.caption, "first")
        XCTAssertEqual(accepted?.label, "A")
        XCTAssertEqual(events.pending?.caption, "second")
        XCTAssertEqual(events.pending?.label, "B")
        events.consume(events.pending, generation: run)
        XCTAssertNil(events.pending)
    }

    func testOldCallbacksCannotPublishOrConsumeInANewCapture() {
        var events = CaptureEvents()
        let first = events.begin()
        events.end(first)
        events.record(caption: "old", label: nil, generation: first)
        XCTAssertNil(events.pending)
        let current = events.begin()
        events.record(caption: "now", label: nil, generation: current)
        events.record(caption: "old", label: nil, generation: first)
        events.end(first)
        events.consume(events.pending, generation: first)
        XCTAssertTrue(events.isCurrent(current))
        XCTAssertEqual(events.pending?.caption, "now")
    }
}
