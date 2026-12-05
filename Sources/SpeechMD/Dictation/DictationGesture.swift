import Foundation

@MainActor
final class DictationGesture {
    static let tapWindow: TimeInterval = 0.35

    var onStart: (() -> Void)?
    var onFinish: (() -> Void)?

    private enum State {
        case idle
        case holding(since: Date)
        case awaitingSecondTap(Task<Void, Never>)
        case locked
    }

    private var state: State = .idle

    func keyDown() {
        switch state {
        case .idle:
            state = .holding(since: Date())
            onStart?()
        case .awaitingSecondTap(let timeout):
            timeout.cancel()
            state = .locked
        case .locked:
            state = .idle
            onFinish?()
        case .holding:
            break
        }
    }

    func keyUp() {
        guard case .holding(let since) = state else { return }
        guard Date().timeIntervalSince(since) < Self.tapWindow else {
            state = .idle
            onFinish?()
            return
        }
        state = .awaitingSecondTap(Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.tapWindow))
            guard !Task.isCancelled, let self else { return }
            state = .idle
            onFinish?()
        })
    }

    func reset() {
        if case .awaitingSecondTap(let timeout) = state { timeout.cancel() }
        state = .idle
    }
}
