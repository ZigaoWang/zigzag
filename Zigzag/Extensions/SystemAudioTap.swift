import AVFoundation
import CoreAudio
import WebKit
import os

/// Where Zigzag's calls to coreaudiod are made (starting and stopping a tab capture's tap, the player for what
/// extensions play back): one at a time, never on the main thread, as a crashed or wedged daemon never answers.
nonisolated enum AudioWork {
    static let queue = DispatchQueue(label: "app.zigzag.audio-work", qos: .userInitiated)
    /// How long a start may take before it's given up on.
    static let deadline: TimeInterval = 3
    /// A tab capture's first tap on this Mac waits this long instead: macOS asks then whether Zigzag may record the
    /// sound it plays, and the start may wait on the answer.
    static let firstTapDeadline: TimeInterval = 60
    static let tapStartedKey = "TabCaptureTapStarted"

    static func tapDeadline(_ defaults: UserDefaults = .standard) -> TimeInterval {
        defaults.bool(forKey: tapStartedKey) ? deadline : firstTapDeadline
    }

    static func noteTapStarted(_ defaults: UserDefaults = .standard) {
        if !defaults.bool(forKey: tapStartedKey) { defaults.set(true, forKey: tapStartedKey) }
    }

    /// One start: given up on before it ran, it never runs.
    final class Attempt: Sendable {
        private let givenUp = OSAllocatedUnfairLock(initialState: false)
        func giveUp() { givenUp.withLock { $0 = true } }
        /// Whether to go ahead, on the audio queue.
        func begin() -> Bool { !givenUp.withLock { $0 } }
    }
}

/// The sound WebKit plays for Zigzag's pages, as it goes to the speakers, through a Core Audio process tap. Used by
/// tab capture only for a streamed tab (Media Source, as on YouTube), whose sound WebKit never hands to Web Audio.
///
/// It taps WebKit's GPU process (where every page's sound is played) and the captured tab's own web process, never
/// Zigzag itself (its alert sounds, what NativeAudioOut plays) nor anything else on the Mac. The GPU process plays
/// every tab's sound, so what it hears goes to an extension only through SharedSoundCapture, while the captured tab
/// is the only page in Zigzag with sound. macOS asks once whether Zigzag may record the sound it plays.
/// Samples come mixed to mono, as Float, on a queue of its own, with the host time they were captured at.
nonisolated final class SystemAudioTap: @unchecked Sendable {
    enum Failure: Error, CustomStringConvertible {
        case noAudioProcess, denied, status(String, OSStatus)
        var description: String {
            switch self {
            case .noAudioProcess: return "WebKit's audio isn't playing"
            case .denied: return "macOS doesn't let Zigzag record the sound it plays"
            case let .status(step, code): return "\(step) failed (\(code))"
            }
        }
    }

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "app.zigzag.system-audio-tap", qos: .userInitiated)

    /// The processes that play a page's sound: WebKit's GPU process (`_gpuProcessIdentifier`) and the page's own web
    /// process (`_webProcessIdentifier`), which plays it itself where WebKit doesn't use the GPU process. 0 is left out.
    @MainActor
    static func audioProcesses(of webView: WKWebView) -> [pid_t] {
        ["_gpuProcessIdentifier", "_webProcessIdentifier"].compactMap { name in
            let selector = NSSelectorFromString(name)
            guard webView.responds(to: selector) else { return nil }
            typealias Getter = @convention(c) (AnyObject, Selector) -> pid_t
            let pid = unsafeBitCast(webView.method(for: selector), to: Getter.self)(webView, selector)
            // Never Zigzag itself: its own sounds aren't a tab's.
            return pid > 0 && pid != getpid() ? pid : nil
        }
    }

    enum Permission { case allowed, denied, unknown }

    /// Whether macOS lets Zigzag record the sound it plays (Privacy & Security › Screen & System Audio Recording).
    /// macOS has no public call for it, so this asks TCC's preflight where it's there; unknown otherwise.
    static func permission() -> Permission {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW),
              let symbol = dlsym(handle, "TCCAccessPreflight") else { return .unknown }
        typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
        switch unsafeBitCast(symbol, to: Preflight.self)("kTCCServiceAudioCapture" as CFString, nil) {
        case 0: return .allowed
        case 1: return .denied
        default: return .unknown
        }
    }

    /// Seconds on the clock Core Audio stamps buffers with.
    static func now() -> TimeInterval { seconds(AudioGetCurrentHostTime()) }
    static func seconds(_ hostTime: UInt64) -> TimeInterval { Double(AudioConvertHostTimeToNanos(hostTime)) / 1_000_000_000 }

    /// Starts hearing the processes' sound; `samples` gets each buffer (mono Float, its sample rate, when it was
    /// captured). `muting` silences those processes on the speakers meanwhile, as Chrome silences a captured tab (the
    /// tap still hears them).
    func start(pids: [pid_t], muting: Bool, permission: () -> Permission = SystemAudioTap.permission,
               samples: @escaping @Sendable (UnsafeBufferPointer<Float>, Double, TimeInterval) -> Void) throws {
        // Turned off in System Settings, a tap would only hear silence.
        guard permission() != .denied else { throw Failure.denied }
        // A process that hasn't played anything has no audio object yet: the GPU process is the one that must.
        let processes = pids.compactMap { try? Self.audioObject(for: $0) }
        guard !processes.isEmpty else { throw Failure.noAudioProcess }
        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "Zigzag tab capture"
        description.isPrivate = true
        description.muteBehavior = muting ? .mutedWhenTapped : .unmuted
        var status = AudioHardwareCreateProcessTap(description, &tapID)
        guard status == noErr else { throw Failure.status("Creating the tap", status) }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format)
        guard status == noErr else { stop(); throw Failure.status("Reading the tap's format", status) }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Zigzag Tab Capture",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID)
        guard status == noErr else { stop(); throw Failure.status("Creating the capture device", status) }

        let rate = format.mSampleRate
        let channels = Int(max(1, format.mChannelsPerFrame))
        let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        var mono = [Float]()
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, queue) { _, input, inputTime, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let first = buffers.first, let data = first.mData else { return }
            let stamped = inputTime.pointee.mFlags.contains(.hostTimeValid) && inputTime.pointee.mHostTime != 0
            let captured = stamped ? Self.seconds(inputTime.pointee.mHostTime) : Self.now()
            if interleaved {
                let frames = Int(first.mDataByteSize) / (MemoryLayout<Float>.size * channels)
                let all = data.assumingMemoryBound(to: Float.self)
                if mono.count != frames { mono = [Float](repeating: 0, count: frames) }
                for frame in 0..<frames {
                    var sum: Float = 0
                    for channel in 0..<channels { sum += all[frame * channels + channel] }
                    mono[frame] = sum / Float(channels)
                }
            } else {
                let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size
                if mono.count != frames { mono = [Float](repeating: 0, count: frames) }
                for index in 0..<frames { mono[index] = 0 }
                for buffer in buffers {
                    guard let channel = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    for index in 0..<frames { mono[index] += channel[index] / Float(buffers.count) }
                }
            }
            mono.withUnsafeBufferPointer { samples($0, rate, captured) }
        }
        guard status == noErr else { stop(); throw Failure.status("Listening", status) }
        status = AudioDeviceStart(deviceID, procID)
        guard status == noErr else { stop(); throw Failure.status("Starting", status) }
    }

    func stop() {
        if deviceID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(deviceID, procID)
                AudioDeviceDestroyIOProcID(deviceID, procID)
            }
            AudioHardwareDestroyAggregateDevice(deviceID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        deviceID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    deinit { stop() }

    private static func audioObject(for pid: pid_t) throws -> AudioObjectID {
        var pid = pid
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        guard status == noErr, object != kAudioObjectUnknown else { throw Failure.noAudioProcess }
        return object
    }
}
