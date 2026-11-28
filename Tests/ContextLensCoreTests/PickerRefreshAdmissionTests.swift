import XCTest
@testable import ContextLensCore

final class PickerRefreshAdmissionTests: XCTestCase {
    @MainActor func testRefreshWaitsForStoppedAcquisitionAndRecordingCanRestart() async throws {
        let lane = CaptureAcquisitionLane()
        let target = WindowIdentity(windowID: 42, processID: 7)
        let entered = expectation(description: "recording enumeration submitted")
        let returned = expectation(description: "recording enumeration returned")
        var oldReply: CheckedContinuation<[WindowIdentity], Never>?
        var captureActive = true
        var checkingScreenAccess = false
        var enumerations = 0
        var stops = 0
        var saves = 0

        let recording = CaptureRun<WindowIdentity, Int>(target: target, acquisitionLane: lane,
            enumerate: {
                let windows: [WindowIdentity] = await withCheckedContinuation {
                    oldReply = $0
                    entered.fulfill()
                }
                returned.fulfill()
                return windows
            }, identity: { $0 }, capture: { _ in
                XCTFail("Late enumeration cannot start a screenshot")
                return 0
            }, consume: { _, _ in
                XCTFail("Late enumeration cannot publish")
                return false
            }, flush: {}, save: { saves += 1 }, removeResources: { stops += 1 })
        let work = Task { await recording.run() }
        await fulfillment(of: [entered], timeout: 2)

        let result = await recording.stop()
        XCTAssertEqual(result.reason, .userStopped)
        XCTAssertFalse(result.needsRecovery)
        XCTAssertTrue(lane.isBusy)
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(saves, 1)
        captureActive = false

        // Use the same admission rule as AppModel before submitting the injected load.
        func refresh(_ load: () async throws -> Void) async rethrows -> CaptureAcquisitionLane.PickerRefreshAdmission {
            let admission = lane.pickerRefreshAdmission(captureActive: captureActive, checking: checkingScreenAccess)
            guard admission == .ready else { return admission }
            checkingScreenAccess = true
            defer { checkingScreenAccess = false }
            enumerations += 1
            try await load()
            return admission
        }

        for _ in 1...3 {
            let admission = await refresh {}
            XCTAssertEqual(admission, .draining)
        }
        XCTAssertEqual(enumerations, 0, "Requests during drain must never submit picker enumeration")
        XCTAssertFalse(checkingScreenAccess)

        oldReply?.resume(returning: [target])
        await fulfillment(of: [returned], timeout: 2)
        _ = await work.value
        XCTAssertFalse(lane.isBusy)

        enum RefreshError: Error, Equatable { case failed }
        do {
            _ = try await refresh {
                let repeated = await refresh {}
                XCTAssertEqual(repeated, .ignore, "Ignore requests while a picker check is running")
                throw RefreshError.failed
            }
            XCTFail("The injected picker error must propagate")
        } catch {
            XCTAssertEqual(error as? RefreshError, .failed)
        }
        XCTAssertFalse(checkingScreenAccess)
        let retry = await refresh {}
        XCTAssertEqual(retry, .ready)
        XCTAssertEqual(enumerations, 2, "Only the failed refresh and its explicit retry should submit work")

        let restarted = CaptureRun<WindowIdentity, Int>(target: target, acquisitionLane: lane,
            enumerate: { [target] }, identity: { $0 }, capture: { _ in 42 }, consume: { _, sample in
                XCTAssertEqual(sample, 42)
                return false
            }, flush: {}, save: { saves += 1 }, removeResources: { stops += 1 })
        captureActive = true
        let duringRestart = await refresh {}
        XCTAssertEqual(duringRestart, .ignore)
        let completed = await restarted.run()
        XCTAssertEqual(completed.reason, .frameLimit)
        XCTAssertEqual(saves, 2)
        XCTAssertEqual(stops, 2)
        XCTAssertFalse(lane.isBusy)
    }
}
