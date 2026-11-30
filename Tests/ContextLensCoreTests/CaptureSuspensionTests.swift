import XCTest
@testable import ContextLensCore

final class CaptureSuspensionTests: XCTestCase {
    private let target = WindowIdentity(windowID: 42, processID: 7)

    @MainActor func testSleepDiscardsAnInflightFailureAndResumesOnlyTheOriginalTarget() async {
        enum Failure: Error { case interrupted }
        let entered = expectation(description: "first capture entered")
        let paused = expectation(description: "paused without another OS request")
        var release: CheckedContinuation<Int, Error>?
        var run: CaptureRun<WindowIdentity, Int>!
        var captures: [WindowIdentity] = []
        var consumed: [Int] = []
        var enumerations = 0, saves = 0
        run = CaptureRun(target: target, enumerate: {
            enumerations += 1
            return [WindowIdentity(windowID: 99, processID: 7), self.target]
        }, identity: { $0 }, capture: { window in
            captures.append(window)
            if captures.count == 1 {
                return try await withCheckedThrowingContinuation { release = $0; entered.fulfill() }
            }
            return 2
        }, consume: { _, sample in consumed.append(sample); return false },
        flush: {}, save: { saves += 1 }, removeResources: {}, pause: { _ in
            if run.isSuspended {
                paused.fulfill()
                run.setSuspended(false)
            }
        })
        let task = Task { await run.run() }
        await fulfillment(of: [entered], timeout: 2)
        run.setSuspended(true)
        release?.resume(throwing: Failure.interrupted)
        await fulfillment(of: [paused], timeout: 2)
        let result = await task.value
        XCTAssertEqual(result.reason, .frameLimit)
        XCTAssertNil(result.captureError)
        XCTAssertEqual(captures, [target, target])
        XCTAssertEqual(consumed, [2])
        XCTAssertEqual(enumerations, 2)
        XCTAssertEqual(saves, 1)
    }

    @MainActor func testCompleteSleepWakeCycleStillDiscardsLateSample() async {
        let entered = expectation(description: "inflight sample")
        var release: CheckedContinuation<Int, Never>?
        var captures = 0
        var consumed: [Int] = []
        let run = CaptureRun<WindowIdentity, Int>(target: target, enumerate: { [self.target] }, identity: { $0 },
            capture: { _ in
                captures += 1
                if captures == 1 { return await withCheckedContinuation { release = $0; entered.fulfill() } }
                return 2
            }, consume: { _, sample in consumed.append(sample); return false },
            flush: {}, save: {}, removeResources: {}, pause: { _ in })
        let task = Task { await run.run() }
        await fulfillment(of: [entered], timeout: 2)
        run.setSuspended(true)
        run.setSuspended(false)
        release?.resume(returning: 1)
        let result = await task.value
        XCTAssertEqual(result.reason, .frameLimit)
        XCTAssertEqual(consumed, [2])
    }

    @MainActor func testLockedSessionDefersAcquisitionAndStopStillFinalizesOnce() async {
        let paused = expectation(description: "locked session")
        var delay: CheckedContinuation<Void, Never>?
        var enumerations = 0, flushes = 0, saves = 0, removals = 0
        let run = CaptureRun<WindowIdentity, Int>(target: target, enumerate: { enumerations += 1; return [self.target] },
            identity: { $0 }, capture: { _ in XCTFail("Locked session must not capture"); return 0 },
            consume: { _, _ in true }, flush: { flushes += 1 }, save: { saves += 1 },
            removeResources: { removals += 1 }, samplingAllowed: { false },
            pause: { _ in await withCheckedContinuation { delay = $0; paused.fulfill() } })
        let task = Task { await run.run() }
        await fulfillment(of: [paused], timeout: 2)
        let result = await run.stop()
        XCTAssertEqual(result.reason, .userStopped)
        XCTAssertEqual(enumerations, 0)
        XCTAssertEqual(flushes, 1); XCTAssertEqual(saves, 1); XCTAssertEqual(removals, 1)
        delay?.resume()
        _ = await task.value
    }

    @MainActor func testWindowClosedDuringSleepStopsWithoutCapturingReplacement() async {
        var allowed = false, captures = 0
        let run = CaptureRun<WindowIdentity, Int>(target: target,
            enumerate: { [WindowIdentity(windowID: 99, processID: 7)] }, identity: { $0 },
            capture: { _ in captures += 1; return 0 }, consume: { _, _ in true },
            flush: {}, save: {}, removeResources: {}, samplingAllowed: { allowed }, pause: { _ in allowed = true })
        let result = await run.run()
        XCTAssertEqual(result.reason, .targetUnavailable)
        XCTAssertEqual(captures, 0)
    }

    @MainActor func testSleepDoesNotHideAnAcceptedWriteFailure() async {
        enum Failure: LocalizedError {
            case disk
            var errorDescription: String? { "Injected accepted write failure" }
        }
        var run: CaptureRun<WindowIdentity, Int>!
        var flushes = 0, saves = 0
        run = CaptureRun(target: target, enumerate: { [self.target] }, identity: { $0 }, capture: { _ in 1 },
            consume: { _, _ in
                run.setSuspended(true)
                throw Failure.disk
            }, flush: { flushes += 1 }, save: { saves += 1 }, removeResources: {})
        let result = await run.run()
        XCTAssertEqual(result.reason, .captureFailed)
        XCTAssertEqual(result.captureError, "Injected accepted write failure")
        XCTAssertEqual(flushes, 1); XCTAssertEqual(saves, 1)
    }
}
