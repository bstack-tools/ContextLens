import XCTest
@testable import ContextLensCore

final class BoundedStopTests: XCTestCase {
    private let selected = WindowIdentity(windowID: 4, processID: 5)

    @MainActor func testStopAndQuitFinishBeforeAnUncooperativeAcquisitionReturns() async {
        for enumerateHangs in [true, false] {
            let entered = expectation(description: "acquisition started")
            let stopped = expectation(description: "Stop and Quit completed before OS reply")
            var release: (() -> Void)?
            var removals = 0, consumes = 0, flushes = 0, saves = 0
            let run = CaptureRun<WindowIdentity, Int>(target: selected,
                enumerate: {
                    if enumerateHangs {
                        await withCheckedContinuation { c in
                            release = { c.resume() }; entered.fulfill()
                        }
                    }
                    return [self.selected]
                }, identity: { $0 }, capture: { _ in
                    XCTAssertFalse(enumerateHangs)
                    if !enumerateHangs {
                        await withCheckedContinuation { c in
                            release = { c.resume() }; entered.fulfill()
                        }
                    }
                    return 42
                }, consume: { _, _ in consumes += 1; return false },
                flush: { flushes += 1 }, save: { saves += 1 }, removeResources: { removals += 1 })
            let recording = Task { await run.run() }
            await fulfillment(of: [entered], timeout: 2)
            let first = Task { await run.stop() }
            let second = Task { await run.stop() }
            let joined = Task {
                let outcomes = await [first.value, second.value, recording.value]
                XCTAssertTrue(outcomes.allSatisfy { $0.reason == .userStopped })
                stopped.fulfill()
            }
            // This watchdog fails on the old code and still lets the simulated OS call drain.
            await fulfillment(of: [stopped], timeout: 1)
            release?()
            await joined.value
            XCTAssertEqual(removals, 1); XCTAssertEqual(consumes, 0)
            XCTAssertEqual(flushes, 1); XCTAssertEqual(saves, 1)
        }
    }

    @MainActor func testAcceptedWriteDrainsAndRetryCanPreserveCommittedMetadata() async {
        enum Failure: Error { case disk }
        for fails in [false, true] {
            let entered = expectation(description: "accepted sample")
            let stopping = expectation(description: "resources removed")
            var release: CheckedContinuation<Void, Never>?
            var trace: [String] = []
            var denyWrite = fails
            let save = {
                trace.append("save")
                if denyWrite { throw Failure.disk }
            }
            let run = CaptureRun<WindowIdentity, Int>(target: selected, enumerate: { [self.selected] },
                identity: { $0 }, capture: { _ in 42 }, consume: { _, _ in
                    trace.append("accept")
                    await withCheckedContinuation { release = $0; entered.fulfill() }
                    XCTAssertFalse(Task.isCancelled, "An accepted write must retain ownership")
                    trace.append("commit")
                    if fails { try save() }
                    return true
                }, flush: { trace.append("flush") }, save: save, removeResources: { stopping.fulfill() })
            let recording = Task { await run.run() }
            await fulfillment(of: [entered], timeout: 2)
            let stop = Task { await run.stop() }
            await fulfillment(of: [stopping], timeout: 2)
            XCTAssertEqual(trace, ["accept"])
            release?.resume()
            let result = await stop.value
            _ = await recording.value
            XCTAssertEqual(result.needsRecovery, fails)
            XCTAssertEqual(trace, fails ? ["accept", "commit", "save", "flush", "save"] : ["accept", "commit", "flush", "save"])
            if fails {
                denyWrite = false
                XCTAssertNoThrow(try save())
            }
        }
    }
}

extension BoundedStopTests {
    @MainActor func testSharedLaneKeepsAtMostOneOutstandingOperationAndRejectsOldStop() async {
        let lane = CaptureAcquisitionLane()
        let entered = expectation(description: "old acquisition")
        let drained = expectation(description: "old acquisition replied")
        var continuation: CheckedContinuation<Void, Never>?
        var currentContinuation: CheckedContinuation<Void, Never>?
        var invocations = 0
        let first = CaptureRun<WindowIdentity, Int>(target: selected, acquisitionLane: lane,
            enumerate: {
                invocations += 1
                await withCheckedContinuation { continuation = $0; entered.fulfill() }
                drained.fulfill()
                return [self.selected]
            }, identity: { $0 }, capture: { _ in XCTFail("Late enumeration must not take a screenshot"); return 0 },
            consume: { _, _ in false }, flush: {}, save: {}, removeResources: {})
        let old = Task { await first.run() }
        await fulfillment(of: [entered], timeout: 2)
        _ = await first.stop()
        XCTAssertTrue(lane.isBusy)
        for _ in 0..<4 {
            let blocked = CaptureRun<WindowIdentity, Int>(target: selected, acquisitionLane: lane,
                enumerate: { invocations += 1; return [] }, identity: { $0 }, capture: { _ in 0 },
                consume: { _, _ in false }, flush: {}, save: {}, removeResources: {})
            let outcome = await blocked.run()
            XCTAssertEqual(outcome.reason, .captureFailed)
        }
        XCTAssertEqual(invocations, 1)
        continuation?.resume()
        await fulfillment(of: [drained], timeout: 2)
        _ = await old.value
        XCTAssertFalse(lane.isBusy)

        let currentEntered = expectation(description: "new acquisition")
        let current = CaptureRun<WindowIdentity, Int>(target: selected, acquisitionLane: lane,
            enumerate: {
                await withCheckedContinuation { currentContinuation = $0; currentEntered.fulfill() }
                return [self.selected]
            }, identity: { $0 }, capture: { _ in 42 }, consume: { _, result in
                XCTAssertEqual(result, 42)
                return false
            }, flush: {}, save: {}, removeResources: {})
        let new = Task { await current.run() }
        await fulfillment(of: [currentEntered], timeout: 2)
        _ = await first.stop()
        currentContinuation?.resume()
        let outcome = await new.value
        XCTAssertEqual(outcome.reason, .frameLimit)
        XCTAssertFalse(lane.isBusy)
    }
}
