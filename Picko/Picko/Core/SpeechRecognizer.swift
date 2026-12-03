import AVFoundation
import Speech

/// 한국어 음성 → 글자. 인식에 실패하거나 권한이 없으면 error 에 안내 문구를 넣고, 사용자는 글자로 입력할 수 있다.
@MainActor
final class SpeechRecognizer: ObservableObject {
    @Published var transcript = ""
    @Published var isRecording = false
    @Published var error: String?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ko-KR"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func start() async {
        error = nil
        transcript = ""
        guard let recognizer, recognizer.isAvailable else {
            error = "지금은 음성 인식을 사용할 수 없어요. 글자로 입력해 주세요."
            return
        }
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speechStatus == .authorized else {
            error = "설정에서 음성 인식 권한을 허용하면 말로 검색할 수 있어요."
            return
        }
        let micGranted = await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { continuation.resume(returning: $0) }
        }
        guard micGranted else {
            error = "설정에서 마이크 권한을 허용하면 말로 검색할 수 있어요."
            return
        }
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            self.request = request

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else {
                error = "마이크를 사용할 수 없어요. 글자로 입력해 주세요."
                return
            }
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()
            isRecording = true

            task = recognizer.recognitionTask(with: request) { [weak self] result, taskError in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                    }
                    if taskError != nil || (result?.isFinal ?? false) {
                        if taskError != nil, self.transcript.isEmpty, self.isRecording {
                            self.error = "말을 알아듣지 못했어요. 다시 말하거나 글자로 입력해 주세요."
                        }
                        self.stop()
                    }
                }
            }
        } catch {
            self.error = "음성 입력을 시작하지 못했어요. 글자로 입력해 주세요."
            stop()
        }
    }

    func stop() {
        guard isRecording || engine.isRunning else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
