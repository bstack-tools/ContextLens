import CoreGraphics
import Darwin
import XCTest
import ContextLensCore
import ContextLensImaging
import ContextLensCapture

final class SessionCrashTests: XCTestCase {
    private enum Boundary: String, CaseIterable {
        case beforeImage, beforeMetadata, afterMetadata
    }

    func testProcessTerminationAtImageAndMetadataBoundaries() async throws {
        let environment = ProcessInfo.processInfo.environment
        if let path = environment["CONTEXTLENS_TEST_CRASH_ROOT"],
           let raw = environment["CONTEXTLENS_TEST_CRASH_BOUNDARY"], let boundary = Boundary(rawValue: raw) {
            try await writeFixtureAndTerminate(at: URL(fileURLWithPath: path), boundary: boundary)
            XCTFail("The fixture process did not terminate at its boundary.")
            return
        }

        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temporary) }
        for boundary in Boundary.allCases {
            let root = temporary.appendingPathComponent(boundary.rawValue)
            let child = Process()
            child.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            child.arguments = ["xctest", "-XCTest",
                               "ContextLensCaptureTests.SessionCrashTests/testProcessTerminationAtImageAndMetadataBoundaries",
                               Bundle(for: Self.self).bundleURL.path]
            child.environment = environment.merging([
                "CONTEXTLENS_TEST_CRASH_ROOT": root.path,
                "CONTEXTLENS_TEST_CRASH_BOUNDARY": boundary.rawValue
            ]) { _, new in new }
            child.standardOutput = FileHandle.nullDevice
            child.standardError = FileHandle.nullDevice
            let finished = DispatchSemaphore(value: 0)
            child.terminationHandler = { _ in finished.signal() }
            try child.run()
            if finished.wait(timeout: .now() + 15) == .timedOut {
                kill(child.processIdentifier, SIGKILL)
                child.waitUntilExit()
                XCTFail("Crash probe timed out at \(boundary).")
                return
            }
            XCTAssertEqual(child.terminationReason, .uncaughtSignal, "\(boundary)")
            XCTAssertEqual(child.terminationStatus, SIGKILL, "\(boundary)")

            let session = try SessionStore.load(from: root)
            XCTAssertEqual(session.frames.map(\.id), boundary == .afterMetadata ? ["frame-001", "frame-002"] : ["frame-001"])
            let prior = try Images.load(root.appendingPathComponent("frames/frame-001.png"))
            XCTAssertEqual(prior.width, 40)

            for _ in 0..<2 {
                let inspection = SessionImageInspection.inspect(session, in: root)
                XCTAssertTrue(inspection.references.values.allSatisfy { $0 == .readable })
                XCTAssertEqual(inspection.unreferencedPaths, boundary == .beforeMetadata ? ["frames/frame-002.png"] : [])
                // The app's normal quit now uses the same metadata-only save policy.
                try SessionStore.save(session, to: root)
                XCTAssertEqual(try SessionStore.load(from: root), session)
            }
            let next = root.appendingPathComponent("frames/frame-002.png")
            if boundary == .beforeImage {
                XCTAssertFalse(FileManager.default.fileExists(atPath: next.path))
            } else {
                XCTAssertEqual(try Images.load(next).width, 40)
            }
        }
    }

    private func writeFixtureAndTerminate(at root: URL, boundary: Boundary) async throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let worker = CaptureProcessor(root: root, selector: FrameSelector())
        var session = Session(id: "crash-fixture")
        let image = try XCTUnwrap(context.makeImage())
        let first = try await worker.process(image: image, at: 0, scale: 1, title: nil, app: nil, event: nil, manual: false)
        session.frames = [try XCTUnwrap(first)]
        try SessionStore.save(session, to: root)
        if boundary == .beforeImage { kill(getpid(), SIGKILL); return }
        let next = try await worker.process(image: image, at: 500, scale: 1, title: nil, app: nil, event: nil, manual: true)
        session.frames.append(try XCTUnwrap(next))
        if boundary == .afterMetadata { try SessionStore.save(session, to: root) }
        kill(getpid(), SIGKILL)
    }
}
