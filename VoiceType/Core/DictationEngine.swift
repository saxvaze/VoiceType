import AVFoundation
import Combine
import Speech

/// Turns microphone audio into English text with Apple's on-device speech recognition.
/// The microphone is only open between `begin()` and `end(deliver:)`.
@MainActor
final class DictationEngine: ObservableObject {
    enum ModelState: Equatable {
        case checking
        case notInstalled
        case downloading
        case installed
        case failed(String)
    }

    enum Activity: Equatable {
        case idle
        case listening
        case finishing
    }

    @Published private(set) var modelState: ModelState = .checking
    @Published private(set) var activity: Activity = .idle
    @Published private(set) var partial = ""
    @Published private(set) var lastError: String?

    private let locale = Locale(identifier: "en-US")
    /// A fresh engine per utterance, so a changed input device (AirPods, USB mic) is always picked up.
    private var audioEngine: AVAudioEngine?
    private let gate = AudioGate()
    private var analyzerFormat: AVAudioFormat?
    private var utteranceTask: Task<String, Never>?
    private var generation = 0
    private var finishingCount = 0

    var microphoneAuthorized: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    var microphoneDenied: Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        return status == .denied || status == .restricted
    }

    var isReady: Bool { modelState == .installed && microphoneAuthorized && analyzerFormat != nil }

    // MARK: Setup

    func requestMicrophone() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    /// Checks whether the English model is on this Mac, without downloading it.
    func refreshModelState() async {
        if case .downloading = modelState { return }
        let module = makeTranscriber().module
        let status = await AssetInventory.status(forModules: [module])
        switch status {
        case .installed:
            await loadFormat(for: module)
        case .unsupported:
            modelState = .failed("English speech recognition isn't supported on this Mac.")
        default:
            modelState = .notInstalled
        }
    }

    /// Downloads the English speech model (one time, from Apple) if it isn't installed.
    func installModel() async {
        let module = makeTranscriber().module
        modelState = .downloading
        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                try await request.downloadAndInstall()
            }
            await loadFormat(for: module)
        } catch {
            modelState = .failed(error.localizedDescription)
        }
    }

    private func loadFormat(for module: any SpeechModule) async {
        analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
        modelState = analyzerFormat == nil
            ? .failed("The speech model has no usable audio format.")
            : .installed
    }

    // MARK: Utterances

    /// Opens the mic and starts transcribing. Returns false if setup isn't finished.
    @discardableResult
    func begin() -> Bool {
        guard isReady, let analyzerFormat, activity != .listening else { return false }
        generation += 1
        lastError = nil
        partial = ""

        let audioEngine = AVAudioEngine()
        let input = audioEngine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0 else {
            lastError = "No microphone input is available."
            return false
        }
        gate.configure(from: inputFormat, to: analyzerFormat)
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        gate.open(continuation)

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [gate] buffer, _ in
            gate.process(buffer)
        }
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            gate.close()
            input.removeTap(onBus: 0)
            lastError = "Couldn't start the microphone: \(error.localizedDescription)"
            return false
        }
        self.audioEngine = audioEngine

        activity = .listening
        let transcriber = makeTranscriber()
        let myGeneration = generation
        utteranceTask = Task { [weak self] in
            guard let self else { return "" }
            return await self.transcribe(stream: stream, transcriber: transcriber, generation: myGeneration)
        }
        return true
    }

    /// Closes the mic right away. With `deliver`, returns a task that yields the final text;
    /// otherwise the audio is thrown away and nil is returned.
    func end(deliver: Bool) -> Task<String?, Never>? {
        guard let task = utteranceTask, activity == .listening else { return nil }
        utteranceTask = nil
        gate.close()
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil

        guard deliver else {
            task.cancel()
            activity = finishingCount > 0 ? .finishing : .idle
            partial = ""
            return nil
        }
        activity = .finishing
        finishingCount += 1
        return Task { [weak self] in
            let text = await task.value
            guard let self else { return nil }
            self.finishingCount -= 1
            // Another utterance may be listening or finishing; only go idle when none is.
            if self.utteranceTask == nil, self.finishingCount == 0 { self.activity = .idle }
            return text.isEmpty ? nil : text
        }
    }

    private func transcribe(stream: AsyncStream<AnalyzerInput>, transcriber: Transcriber, generation: Int) async -> String {
        let analyzer = SpeechAnalyzer(
            modules: [transcriber.module],
            options: .init(priority: .userInitiated, modelRetention: .processLifetime)
        )
        let results = Task { @MainActor [weak self] () -> String in
            var assembler = TranscriptAssembler()
            do {
                for try await piece in transcriber.results {
                    assembler.add(piece.text, isFinal: piece.isFinal)
                    if let self, self.generation == generation { self.partial = assembler.text }
                }
            } catch {}
            return assembler.text
        }

        do {
            try await analyzer.start(inputSequence: stream)
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        } catch {
            await analyzer.cancelAndFinishNow()
        }
        if Task.isCancelled {
            results.cancel()
            return ""
        }
        return await results.value
    }

    // MARK: Transcriber

    /// The newer `SpeechTranscriber` where supported, otherwise `DictationTranscriber`.
    private func makeTranscriber() -> Transcriber {
        if SpeechTranscriber.isAvailable {
            let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
            return Transcriber(module: module, results: Self.map(module.results) { ($0.text, $0.isFinal) })
        }
        let module = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
        return Transcriber(module: module, results: Self.map(module.results) { ($0.text, $0.isFinal) })
    }

    private static func map<S: AsyncSequence & Sendable>(
        _ sequence: S,
        _ transform: @escaping @Sendable (S.Element) -> (AttributedString, Bool)
    ) -> AsyncThrowingStream<TranscriptPiece, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await element in sequence {
                        let (text, isFinal) = transform(element)
                        continuation.yield(TranscriptPiece(text: String(text.characters), isFinal: isFinal))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

struct TranscriptPiece: Sendable {
    let text: String
    let isFinal: Bool
}

struct Transcriber {
    let module: any SpeechModule
    let results: AsyncThrowingStream<TranscriptPiece, Error>
}

/// Runs on the audio thread: converts mic buffers to the analyzer's format and forwards them
/// only while an utterance is open.
final class AudioGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var converter: AVAudioConverter?
    private var outputFormat: AVAudioFormat?

    func configure(from input: AVAudioFormat, to output: AVAudioFormat) {
        lock.withLock {
            outputFormat = output
            converter = input == output ? nil : AVAudioConverter(from: input, to: output)
        }
    }

    func open(_ continuation: AsyncStream<AnalyzerInput>.Continuation) {
        lock.withLock {
            self.continuation?.finish()
            self.continuation = continuation
        }
    }

    func close() {
        lock.withLock {
            continuation?.finish()
            continuation = nil
        }
    }

    func process(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let continuation else { return }
        guard let converter, let outputFormat else {
            continuation.yield(AnalyzerInput(buffer: buffer))
            return
        }
        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let converted = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }

        var consumed = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, converted.frameLength > 0 {
            continuation.yield(AnalyzerInput(buffer: converted))
        }
    }
}
