import Foundation

/// Serial ownership of waiting operations across captures. Stopping releases the
/// application waiter, but capacity is returned only after the operation finishes.
@MainActor public final class CaptureAcquisitionLane {
    private var owner: UUID?
    private var task: Task<Void, Never>?
    private var stopWaiting: (() -> Void)?

    public init() {}
    public var isBusy: Bool { owner != nil }

    package enum PickerRefreshAdmission { case ignore, draining, ready }

    /// Evaluate immediately before the main actor submits picker work.
    package func pickerRefreshAdmission(captureActive: Bool, checking: Bool) -> PickerRefreshAdmission {
        guard !captureActive, !checking else { return .ignore }
        return isBusy ? .draining : .ready
    }

    func perform<Value>(for run: UUID, _ operation: @escaping @MainActor () async throws -> Value) async throws -> Value {
        guard !isBusy else { throw LensError.invalid("The previous capture request is still finishing.") }
        return try await withCheckedThrowingContinuation { continuation in
            owner = run
            stopWaiting = { continuation.resume(throwing: CancellationError()) }
            task = Task { @MainActor [weak self] in
                let result: Result<Value, Error>
                do {
                    try Task.checkCancellation()
                    result = .success(try await operation())
                } catch {
                    result = .failure(error)
                }
                guard let self else { return }
                let stillWaiting = stopWaiting != nil
                stopWaiting = nil
                owner = nil
                task = nil
                if stillWaiting { continuation.resume(with: result) }
            }
        }
    }

    func stop(for run: UUID) {
        guard owner == run, let stopWaiting else { return }
        self.stopWaiting = nil
        task?.cancel()
        stopWaiting()
    }
}
