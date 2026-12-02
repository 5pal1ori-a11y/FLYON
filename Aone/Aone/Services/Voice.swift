import AVFoundation
import Foundation
import Speech

// 음성 출력(TTS)과 음성 인식. 둘 다 iOS 기본 기능을 쓴다.
// 녹음한 음성 파일은 저장하지 않고, 인식된 글자만 쓴다.

enum AudioSession {
    static func playback() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
    }

    static func record() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .duckOthers])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }
}

/// AI 답변을 읽어 준다.
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var speakingID: UUID?

    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggle(_ text: String, id: UUID) {
        if speakingID == id {
            stop()
        } else {
            speak(text, id: id)
        }
    }

    func speak(_ text: String, id: UUID) {
        stop()
        // 마크다운 기호는 읽지 않는다.
        let plain = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "#", with: "")
        guard !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        AudioSession.playback()
        let utterance = AVSpeechUtterance(string: plain)
        utterance.voice = AVSpeechSynthesisVoice(language: "ko-KR")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        speakingID = id
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        speakingID = nil
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.speakingID = nil }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.speakingID = nil }
    }
}

enum VoiceError: Error {
    case notAuthorized
    case unavailable
}

/// 마이크로 들은 한국어를 글자로 바꾼다.
final class SpeechRecognizer: ObservableObject {
    @Published var transcript = ""
    @Published var isRecording = false
    @Published var level: Double = 0   // 0...1, 녹음 중 소리 크기

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ko-KR"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    /// 마이크와 음성 인식 권한을 요청한다. 둘 다 허용되면 true.
    func requestPermission() async -> Bool {
        let speech: Bool = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speech else { return false }
        let mic: Bool = await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
        return mic
    }

    static var isAuthorized: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized && AVAudioApplication.shared.recordPermission == .granted
    }

    static var isDenied: Bool {
        let speech = SFSpeechRecognizer.authorizationStatus()
        return speech == .denied || speech == .restricted || AVAudioApplication.shared.recordPermission == .denied
    }

    func start() throws {
        cancel()
        guard let recognizer, recognizer.isAvailable else { throw VoiceError.unavailable }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw VoiceError.notAuthorized }

        try AudioSession.record()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // 기기가 지원하면 음성을 기기 안에서만 처리한다.
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceError.unavailable }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            request.append(buffer)
            let value = SpeechRecognizer.loudness(buffer)
            DispatchQueue.main.async {
                self?.level = value
            }
        }
        engine.prepare()
        try engine.start()

        transcript = ""
        self.request = request
        task = recognizer.recognitionTask(with: request) { [weak self] result, _ in
            guard let result else { return }
            let text = result.bestTranscription.formattedString
            DispatchQueue.main.async {
                self?.transcript = text
            }
        }
        isRecording = true
    }

    /// 녹음을 멈추고 마지막 인식 결과를 기다려 돌려준다.
    func stop() async -> String {
        guard isRecording else { return transcript }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        await MainActor.run {
            self.isRecording = false
            self.level = 0
        }
        try? await Task.sleep(nanoseconds: 700_000_000)
        let text = await MainActor.run { self.transcript }
        task?.cancel()
        task = nil
        request = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        return text
    }

    func cancel() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        isRecording = false
        level = 0
    }

    private static func loudness(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let channel = buffer.floatChannelData?[0] else { return 0 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<count {
            let sample = channel[i]
            sum += sample * sample
        }
        let rms = (sum / Float(count)).squareRoot()
        return Double(min(1, max(0, rms * 12)))
    }
}
