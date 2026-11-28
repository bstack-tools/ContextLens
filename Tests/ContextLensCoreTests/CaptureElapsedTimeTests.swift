import XCTest
@testable import ContextLensCore

final class CaptureElapsedTimeTests: XCTestCase {
    func testOneOriginForSamplesAndClickCaptions() {
        let run = CaptureElapsedTime(start: 10_000_000_000)
        XCTAssertEqual(run.milliseconds(at: 10_017_900_000), 17)
        XCTAssertEqual(run.milliseconds(at: 10_250_000_000), 250)
        XCTAssertEqual(run.milliseconds(at: 11_000_000_000), 1_000)
    }

    func testNewRunStartsAtZeroAndPreStartObservationDoesNotUnderflow() {
        let nextRun = CaptureElapsedTime(start: 42_000_000_000)
        XCTAssertEqual(nextRun.milliseconds(at: 41_999_999_999), 0)
        XCTAssertEqual(nextRun.milliseconds(at: 42_000_000_000), 0)
        XCTAssertEqual(nextRun.milliseconds(at: 42_000_999_999), 0)
        XCTAssertEqual(nextRun.milliseconds(at: 42_001_000_000), 1)
    }
    func testLargestRepresentableUptimeConvertsWithoutOverflow() {
        let run = CaptureElapsedTime(start: 0)
        XCTAssertEqual(run.milliseconds(at: UInt64.max), Int(UInt64.max / 1_000_000))
    }
}
