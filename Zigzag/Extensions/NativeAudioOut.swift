import AVFoundation

/// Plays what extensions play from a tab capture, from Zigzag itself rather than through WebKit.
///
/// While an extension hears a streamed tab through WebKit's own sound (SystemAudioTap, only while that tab is the one
/// page with sound), WebKit's sound is muted at the source, as Chrome mutes a captured tab; what the extension then plays (Shazam passing the sound on, a booster's
/// louder copy) comes here, sample by sample, and plays on the Mac's output. Played here, outside WebKit, it never
/// comes back around into the capture. Each source (an extension page's audio context) has its own short queue, and
/// all of them are mixed.
///
/// The player starts and stops on `AudioWork.queue`. One that hasn't started within the deadline is given up on: what
/// the extensions play is dropped until their captures end, and nothing waits on it (#664).
nonisolated final class NativeAudioOut: @unchecked Sendable {
    static let shared = NativeAudioOut()

    /// What plays the mix (an AVAudioEngine; tests give their own). Stopped on the audio queue.
    protocol Output: AnyObject, Sendable { func stop() }
    /// Fills `frames` samples at `rate` from the mix, on Core Audio's render thread.
    typealias Render = @Sendable (_ into: UnsafeMutablePointer<Float>, _ frames: Int) -> Void
    /// Starts an output playing `render`, on the audio queue.
    typealias StartOutput = @Sendable (_ rate: Double, _ render: @escaping Render) throws -> Output

    private let rate: Double = 48_000
    private let lock = NSLock()
    /// Samples waiting to play, by source, at `rate`.
    private var queues: [String: [Float]] = [:]
    private var output: Output?
    /// The start under way.
    private var starting: AudioWork.Attempt?
    /// A start given up on that hasn't come back yet: no other is tried behind it.
    private var stuck: AudioWork.Attempt?
    /// The player wouldn't start: what's fed is dropped until every source has ended.
    private var gaveUp = false
    private var starts = 0

    private let queue: DispatchQueue
    private let deadline: TimeInterval
    private let startOutput: StartOutput

    init(queue: DispatchQueue = AudioWork.queue, deadline: TimeInterval = AudioWork.deadline, startOutput: @escaping StartOutput = NativeAudioOut.engine) {
        self.queue = queue
        self.deadline = deadline
        self.startOutput = startOutput
    }

    /// About a fiftieth of a second waits before a source starts, so uneven arrival doesn't crackle; never more than
    /// a tenth, so the sound stays with the picture.
    private var cushion: Int { Int(rate * 0.02) }
    private var most: Int { Int(rate * 0.1) }
    private var started = Set<String>()

    var isPlaying: Bool { lock.withLock { output != nil } }
    /// How many times the player was asked to start.
    var startsTried: Int { lock.withLock { starts } }

    /// Adds a source's samples (mono, at their own rate).
    func feed(_ source: String, samples: [Float], rate sourceRate: Double) {
        // A rate that is not a sample rate (negative, zero, NaN, a few a second) would make no sense of the samples.
        guard !samples.isEmpty, sourceRate.isFinite, sourceRate >= 1_000 else { return }
        let resampled: [Float]
        if abs(sourceRate - rate) < 1 {
            resampled = samples
        } else {
            let ratio = sourceRate / rate
            let count = Int(Double(samples.count) / ratio)
            resampled = (0..<count).map { samples[min(samples.count - 1, Int(Double($0) * ratio))] }
        }
        let attempt: AudioWork.Attempt? = lock.withLock {
            guard !gaveUp, stuck == nil else { return nil }
            var queue = queues[source, default: []]
            queue.append(contentsOf: resampled)
            if queue.count > most { queue.removeFirst(queue.count - most / 2) }
            queues[source] = queue
            guard output == nil, starting == nil else { return nil }
            let attempt = AudioWork.Attempt()
            starting = attempt
            starts += 1
            return attempt
        }
        if let attempt { start(attempt) }
    }

    /// A source is done (its capture ended): its sound stops; with none left, so does the player.
    func end(sourcesStartingWith prefix: String) {
        let stopping: Output? = lock.withLock {
            for key in queues.keys where key.hasPrefix(prefix) { queues[key] = nil; started.remove(key) }
            guard queues.isEmpty else { return nil }
            gaveUp = false
            starting?.giveUp()
            starting = nil
            defer { output = nil }
            return output
        }
        if let stopping { queue.async { stopping.stop() } }
    }

    private func start(_ attempt: AudioWork.Attempt) {
        let rate = rate
        queue.async { [self] in
            guard attempt.begin() else {
                lock.withLock { if stuck === attempt { stuck = nil } }
                return
            }
            let result = Result { try startOutput(rate) { [weak self] data, frames in self?.mix(into: data, frames: frames) } }
            let kept: Bool = lock.withLock {
                if stuck === attempt { stuck = nil }
                guard starting === attempt else { return false }
                starting = nil
                switch result {
                case let .success(started):
                    output = started
                    return true
                case .failure:
                    dropAll()
                    return false
                }
            }
            if case let .failure(error) = result { Self.note("the player for what extensions play didn't start: \(error)") }
            // Given up on, or every source ended meanwhile: an output that started anyway goes at once.
            if !kept, case let .success(late) = result { late.stop() }
        }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + deadline) { [self] in
            let timedOut: Bool = lock.withLock {
                guard starting === attempt else { return false }
                attempt.giveUp()
                starting = nil
                stuck = attempt
                dropAll()
                return true
            }
            if timedOut { Self.note("the player for what extensions play didn't start: Core Audio didn't answer within \(String(format: "%g", deadline)) s") }
        }
    }

    /// Under `lock`: what's fed is dropped until every source has ended.
    private func dropAll() {
        gaveUp = true
        queues = [:]
        started = []
    }

    private static func note(_ line: String) {
        ExtensionLog.write("tab capture: \(line)")
        Diagnostics.note("Tab capture sound failed", line)
    }

    private func mix(into data: UnsafeMutablePointer<Float>, frames: Int) {
        for index in 0..<frames { data[index] = 0 }
        lock.lock()
        for key in queues.keys {
            guard var queue = queues[key] else { continue }
            if !started.contains(key) {
                guard queue.count >= cushion else { continue }
                started.insert(key)
            }
            let take = min(frames, queue.count)
            for index in 0..<take { data[index] += queue[index] }
            queue.removeFirst(take)
            // Ran dry: wait for a cushion again before going on.
            if take < frames { started.remove(key) }
            queues[key] = queue
        }
        lock.unlock()
        for index in 0..<frames { data[index] = max(-1, min(1, data[index])) }
    }

    /// The Mac's output, through AVAudioEngine.
    static let engine: StartOutput = { rate, render in
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { throw EngineOutput.NoFormat() }
        let engine = AVAudioEngine()
        let node = AVAudioSourceNode(format: format) { _, _, frameCount, buffers -> OSStatus in
            let output = UnsafeMutableAudioBufferListPointer(buffers)
            guard let data = output.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            render(data, Int(frameCount))
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        return EngineOutput(engine: engine)
    }

    private final class EngineOutput: Output, @unchecked Sendable {
        struct NoFormat: Error {}
        let engine: AVAudioEngine
        init(engine: AVAudioEngine) { self.engine = engine }
        func stop() { engine.stop() }
    }
}
