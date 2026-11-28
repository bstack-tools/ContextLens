import Dispatch

/// One time origin for all elapsed timestamps in a capture.
package struct CaptureElapsedTime {
    private let start: UInt64

    package init(start: UInt64 = DispatchTime.now().uptimeNanoseconds) {
        self.start = start
    }

    package func milliseconds(at instant: UInt64 = DispatchTime.now().uptimeNanoseconds) -> Int {
        Int((max(instant, start) - start) / 1_000_000)
    }
}
