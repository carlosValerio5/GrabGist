import Foundation

/// Loads Vision's accurate model ahead of the first grab.
///
/// The first accurate recognition in an app takes ~25s (macOS caches the model per app
/// location afterwards). Warming it at launch moves that wait out of the user's way;
/// until it finishes, `AppleVisionEngine` uses the fast recognizer instead.
public actor VisionWarmup {
    public enum State: Sendable, Equatable {
        case cold
        case warming
        case ready
    }

    public private(set) var state: State = .cold
    private var warmedRecognizer: AnyHashable?
    private var task: Task<Void, Never>?
    private var observers: [UUID: @Sendable (State) -> Void] = [:]

    public init() {}

    public var isReady: Bool { state == .ready }

    /// Starts warming `recognizer` unless it is already warm or warming. Calling it with a
    /// differently configured recognizer (new languages) warms that one instead.
    public func warm<R: TextRecognizer & Hashable>(_ recognizer: R) {
        let key = AnyHashable(recognizer)
        guard key != warmedRecognizer else { return }
        warmedRecognizer = key
        task?.cancel()
        set(.warming)
        task = Task { [weak self] in
            _ = try? await recognizer.recognize(Self.sampleImage)
            guard !Task.isCancelled else { return }
            await self?.set(.ready)
        }
    }

    /// Waits until the current warm-up finishes.
    public func wait() async {
        await task?.value
    }

    /// Calls `observer` now and on every state change. Returns a token for `removeObserver`.
    @discardableResult
    public func observe(_ observer: @escaping @Sendable (State) -> Void) -> UUID {
        let id = UUID()
        observers[id] = observer
        observer(state)
        return id
    }

    public func removeObserver(_ id: UUID) {
        observers[id] = nil
    }

    private func set(_ newState: State) {
        state = newState
        for observer in observers.values { observer(newState) }
    }

    /// A small rendered word; enough to make Vision load its model.
    static let sampleImage: Data = (try? TextImageRenderer.png(lines: ["GrabGist"], fontSize: 28)) ?? Data()
}

/// Remembers which engines were available recently, so a grab doesn't re-check
/// Ollama or `claude auth status` every time. Only successes are cached: an engine
/// that was down is checked again on the next grab.
public actor AvailabilityCache {
    private let ttl: Duration
    private let now: @Sendable () -> ContinuousClock.Instant
    private var checkedAt: [EngineID: ContinuousClock.Instant] = [:]

    public init(ttl: Duration = .seconds(60), now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        self.ttl = ttl
        self.now = now
    }

    public func isFresh(_ engine: EngineID) -> Bool {
        guard let at = checkedAt[engine] else { return false }
        return now() - at < ttl
    }

    public func record(_ engine: EngineID, _ availability: EngineAvailability) {
        checkedAt[engine] = availability.isAvailable ? now() : nil
    }

    public func clear() {
        checkedAt = [:]
    }
}
