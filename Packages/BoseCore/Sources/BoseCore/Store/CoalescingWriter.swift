import Foundation

/// Single-flight coalescing writer for continuous hardware controls (EQ, noise control).
/// Generation tokens guarantee cancelled or superseded writes never corrupt newer state.
@MainActor
final class CoalescingWriter<Value: Equatable & Sendable> {
    private let coalesceDelay: Duration
    private let suppressEchoWindow: Duration
    private var loopTask: Task<Void, Never>?
    private var pending: Value?
    private var lastConfirmed: Value?
    private var lastEditTime: ContinuousClock.Instant?
    private var generation: UInt64 = 0

    init(
        coalesceDelay: Duration = .milliseconds(60),
        suppressEchoWindow: Duration = .milliseconds(1500)
    ) {
        self.coalesceDelay = coalesceDelay
        self.suppressEchoWindow = suppressEchoWindow
    }

    var isRecentlyEdited: Bool {
        lastEditTime.map { $0.duration(to: .now) < suppressEchoWindow } ?? false
    }

    func seed(_ value: Value) {
        lastConfirmed = value
    }

    func markApplied(_ value: Value) {
        generation &+= 1
        loopTask?.cancel()
        loopTask = nil
        pending = nil
        lastConfirmed = value
        lastEditTime = .now
    }

    func submit(
        _ value: Value,
        send: @escaping @MainActor (Value, Value?) async throws -> Void,
        onError: @escaping @MainActor (Error) -> Void
    ) {
        pending = value
        lastEditTime = .now
        guard loopTask == nil else { return }
        let runGeneration = generation
        loopTask = Task { @MainActor [weak self] in
            defer {
                if self?.generation == runGeneration {
                    self?.loopTask = nil
                }
            }
            while let self, self.generation == runGeneration, self.pending != nil {
                try? await Task.sleep(for: self.coalesceDelay)
                guard !Task.isCancelled, self.generation == runGeneration, let latest = self.pending else { break }
                self.pending = nil
                let previous = self.lastConfirmed
                guard latest != previous else { continue }
                do {
                    try await send(latest, previous)
                    if self.generation == runGeneration {
                        self.lastConfirmed = latest
                    }
                } catch {
                    if !Task.isCancelled, self.generation == runGeneration {
                        onError(error)
                    }
                }
            }
        }
    }

    func cancel() {
        generation &+= 1
        loopTask?.cancel()
        loopTask = nil
        pending = nil
        lastConfirmed = nil
        lastEditTime = nil
    }
}
