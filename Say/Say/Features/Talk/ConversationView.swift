import SwiftUI

// AI 회화 화면. AI가 먼저 말을 걸고, 사용자가 말하면 인식 → 교정 → 다음 질문으로 이어진다.
// 음성 인식과 읽어 주기는 기기 기능을 쓰고, 인식된 글자만 AI 서버로 보낸다.

struct TalkMessage: Identifiable {
    let id = UUID()
    let isUser: Bool
    let text: String
    var ko: String = ""
    var correction: TutorCorrection? = nil
}

private enum TalkPhase: Equatable {
    case notice      // 첫 이용 안내
    case loading     // AI 첫 마디 준비
    case speaking    // AI가 말하는 중
    case idle        // 사용자 차례
    case listening   // 녹음 중
    case thinking    // AI가 답을 준비하는 중
    case paused
    case failed(String)
}

private struct WordLookup: Identifiable {
    let word: String
    let sentence: String
    var id: String { word }
}

private struct TalkSummary {
    let turns: Int
    let seconds: Int
    let xp: Int
    let bonus: Bool
    let corrections: [CorrectionRecord]
    let wordsPerTurn: Int
}

struct ConversationView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @StateObject private var speaker = Speaker()
    @StateObject private var recognizer = SpeechRecognizer()
    @AppStorage("say.talkNoticeSeen") private var noticeSeen = false

    let scenario: Scenario
    let mission: Lesson?
    var topic: String = ""
    var swap: Bool = false

    @State private var report: TutorReport? = nil
    @State private var reportFailed = false
    @State private var messages: [TalkMessage] = []
    @State private var suggestions: [TutorSuggestion] = []
    @State private var phase: TalkPhase = .loading
    @State private var showKorean = false
    @State private var showHints = false
    @State private var showKeyboard = false
    @State private var showTranscript = false
    @State private var showEnd = false
    @State private var draft = ""
    @State private var note = ""
    @State private var lookup: WordLookup? = nil
    @State private var corrections: [CorrectionRecord] = []
    @State private var userTurns = 0
    @State private var startedAt = Date()
    @State private var activeSeconds = 0
    @State private var summary: TalkSummary? = nil
    @State private var pulse = false
    @State private var started = false
    @FocusState private var draftFocused: Bool

    private var level: Int { mission?.level ?? store.currentLevel }
    private var lastAI: TalkMessage? { messages.last { !$0.isUser } }
    private var lastUser: TalkMessage? { messages.last { $0.isUser } }

    var body: some View {
        ZStack {
            SayColor.background.ignoresSafeArea()
            if let summary {
                TalkSummaryView(scenario: scenario, summary: summary, isMission: mission != nil, report: report, reportFailed: reportFailed) {
                    router.session = nil
                }
                .transition(.opacity)
            } else if phase == .notice {
                noticeView
            } else {
                VStack(spacing: 0) {
                    topBar
                    ScrollView {
                        VStack(spacing: Space.xl) {
                            orb
                            statusText
                            aiSentence
                            if lastAI != nil { tools }
                            correctionView
                        }
                        .pagePadding()
                        .padding(.top, Space.l)
                        .padding(.bottom, Space.l)
                    }
                    if showHints { hintsPanel }
                    bottomBar
                }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            if DebugShot.screen == "talk-notice" {
                phase = .notice
            } else if noticeSeen || DebugShot.isActive {
                begin()
            } else {
                phase = .notice
            }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
        .onDisappear {
            speaker.stop()
            recognizer.cancel()
        }
        .sheet(item: $lookup) { item in
            WordSheet(lookup: item)
                .environmentObject(store)
                .presentationDetents([.height(340)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showTranscript) {
            TranscriptSheet(messages: messages)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("대화를 끝낼까요?", isPresented: $showEnd, titleVisibility: .visible) {
            Button("대화 끝내기", role: .destructive) { end() }
            Button("계속 대화하기", role: .cancel) {}
        } message: {
            Text(userTurns >= 3 ? "지금까지의 대화를 정리해 드려요." : "3번 이상 주고받아야 XP를 받을 수 있어요. (지금 \(userTurns)번)")
        }
    }

    // MARK: - 첫 이용 안내

    private var noticeView: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Spacer()
            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(SayColor.primary)
            Text("AI 회화를 시작하기 전에")
                .font(SayFont.title)
                .foregroundStyle(SayColor.text)
            VStack(alignment: .leading, spacing: Space.m) {
                noticeRow("mic.fill", "말한 내용은 글자로 바뀌어 AI 서버로 전송돼요. 답을 만드는 데만 쓰고 저장하지 않아요.")
                noticeRow("person.crop.circle.badge.xmark", "이름, 학교, 연락처, 주소 같은 개인정보는 말하지 말아 주세요.")
                noticeRow("exclamationmark.bubble.fill", "AI의 답과 교정은 틀릴 수 있어요. 참고용으로 활용해 주세요.")
            }
            Spacer()
            Button("확인하고 시작") {
                noticeSeen = true
                begin()
            }
            .buttonStyle(PrimaryButtonStyle())
            Button("나중에 하기") { router.session = nil }
                .font(SayFont.bodyBold)
                .foregroundStyle(SayColor.sub)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
        }
        .pagePadding()
        .padding(.bottom, Space.s)
    }

    private func noticeRow(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(SayColor.primary)
                .frame(width: 24)
            Text(text)
                .font(SayFont.body)
                .foregroundStyle(SayColor.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 상단

    private var topBar: some View {
        HStack(spacing: Space.m) {
            CircleIconButton(icon: "xmark", size: 40) {
                if userTurns == 0 { router.session = nil } else { showEnd = true }
            }
            .accessibilityLabel("대화 종료")
            VStack(spacing: 2) {
                Text(scenario.title)
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.text)
                Text(subtitle)
                    .font(SayFont.small)
                    .foregroundStyle(SayColor.sub)
            }
            .frame(maxWidth: .infinity)
            CircleIconButton(icon: phase == .paused ? "play.fill" : "pause.fill", size: 40) {
                togglePause()
            }
            .accessibilityLabel(phase == .paused ? "대화 계속" : "일시정지")
        }
        .pagePadding()
        .padding(.top, Space.s)
    }

    // MARK: - 음성 시각화

    private var orb: some View {
        let active = phase == .speaking
        let listening = phase == .listening
        let scale: CGFloat = active ? (pulse ? 1.08 : 0.94) : listening ? 1 + CGFloat(recognizer.level) * 0.3 : 1
        return ZStack {
            Circle()
                .fill(SayColor.light)
                .frame(width: 168, height: 168)
                .scaleEffect(active || listening ? scale * 1.08 : 1)
            Circle()
                .fill(listening ? AnyShapeStyle(SayColor.danger.opacity(0.9)) : AnyShapeStyle(SayColor.brandGradient))
                .frame(width: 120, height: 120)
                .scaleEffect(scale)
            if phase == .thinking || phase == .loading {
                ProgressView().tint(.white).scaleEffect(1.3)
            } else {
                Image(systemName: listening ? "mic.fill" : phase == .paused ? "pause.fill" : "waveform")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(Color.white)
            }
        }
        .frame(height: 190)
        .animation(.easeOut(duration: 0.15), value: recognizer.level)
        .animation(.easeInOut(duration: 0.25), value: phase)
        .accessibilityHidden(true)
    }

    private var statusText: some View {
        let text: String
        switch phase {
        case .loading: text = "\(scenario.partner)가 대화를 준비하고 있어요"
        case .speaking: text = "\(scenario.partner)가 말하고 있어요"
        case .idle: text = note.isEmpty ? "이제 영어로 대답해 보세요" : note
        case .listening: text = "듣고 있어요. 다 말했으면 버튼을 눌러 주세요."
        case .thinking: text = "대답을 생각하고 있어요"
        case .paused: text = "일시정지됨"
        case .failed(let message): text = message
        case .notice: text = ""
        }
        return VStack(spacing: Space.m) {
            Text(text)
                .font(SayFont.caption)
                .foregroundStyle(isFailed ? SayColor.danger : SayColor.sub)
                .multilineTextAlignment(.center)
            if isFailed {
                Button("다시 시도") { requestReply() }
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.primary)
                    .padding(.horizontal, Space.l)
                    .frame(height: 40)
                    .background(SayColor.light)
                    .clipShape(Capsule())
            }
            if phase == .listening, !recognizer.transcript.isEmpty {
                Text(recognizer.transcript)
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.text)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var subtitle: String {
        if mission != nil { return "미션 · \(min(userTurns, 3))/3" }
        if swap, let roles = Scenario.swappable[scenario.id] { return "내 역할: \(roles.0) · AI: \(roles.1)" }
        if scenario.id == "free" { return topic.isEmpty ? "주제 자유 · Level \(level)" : "주제: \(topic)" }
        return "\(scenario.partner) · Level \(level)"
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    // MARK: - AI 문장 (단어를 누르면 뜻을 볼 수 있다)

    @ViewBuilder
    private var aiSentence: some View {
        if let message = lastAI {
            VStack(spacing: Space.m) {
                FlowLayout(spacing: 6, lineSpacing: 6, centered: true) {
                    ForEach(Array(message.text.components(separatedBy: " ").enumerated()), id: \.offset) { _, token in
                        Button {
                            let word = token.trimmingCharacters(in: .punctuationCharacters)
                            if !word.isEmpty { lookup = WordLookup(word: word, sentence: message.text) }
                        } label: {
                            Text(token)
                                .font(SayFont.english)
                                .foregroundStyle(SayColor.text)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .frame(maxWidth: .infinity)
                if showKorean, !message.ko.isEmpty {
                    Text(message.ko)
                        .font(SayFont.body)
                        .foregroundStyle(SayColor.sub)
                        .multilineTextAlignment(.center)
                        .transition(.opacity)
                }
                Text("단어를 누르면 뜻을 볼 수 있어요")
                    .font(SayFont.small)
                    .foregroundStyle(SayColor.locked)
            }
            .id(message.id)
        }
    }

    private var tools: some View {
        HStack(spacing: Space.s) {
            toolButton("speaker.wave.2.fill", "다시 듣기") { speakLatest(slow: false) }
            toolButton("tortoise.fill", "천천히") { speakLatest(slow: true) }
            toolButton("character.bubble.fill", showKorean ? "해석 숨기기" : "한국어 해석") {
                withAnimation(.easeInOut(duration: 0.2)) { showKorean.toggle() }
            }
            toolButton("text.alignleft", "대화 기록") { showTranscript = true }
        }
    }

    private func toolButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(SayColor.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(SayColor.light)
            .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .disabled(phase == .thinking || phase == .loading)
    }

    // MARK: - 문장 교정

    @ViewBuilder
    private var correctionView: some View {
        if let user = lastUser {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: 6) {
                    Image(systemName: "person.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text("내가 한 말")
                        .font(SayFont.small)
                }
                .foregroundStyle(SayColor.sub)
                Text(user.text)
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.text)
                    .fixedSize(horizontal: false, vertical: true)

                if let correction = user.correction {
                    Divider().overlay(SayColor.line).padding(.vertical, 2)
                    HStack(spacing: 6) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 11, weight: .bold))
                        Text("이렇게 말하면 더 자연스러워요")
                            .font(SayFont.small)
                    }
                    .foregroundStyle(SayColor.primary)
                    HStack(alignment: .top) {
                        Text(correction.better)
                            .font(SayFont.bodyBold)
                            .foregroundStyle(SayColor.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: Space.s)
                        CircleIconButton(icon: "speaker.wave.2.fill", size: 34, tint: SayColor.primary, background: SayColor.light) {
                            speaker.speak(correction.better)
                        }
                    }
                    if !correction.note_ko.isEmpty {
                        Text(correction.note_ko)
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if phase != .thinking {
                    Label("자연스러운 문장이에요", systemImage: "checkmark.circle.fill")
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.success)
                }
            }
            .padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SayColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        }
    }

    // MARK: - 추천 답변

    private var hintsPanel: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text("이렇게 대답해 볼 수 있어요")
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.sub)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showHints = false }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(SayColor.sub)
                        .frame(width: 28, height: 28)
                }
            }
            if suggestions.isEmpty {
                Text("추천 답변이 아직 없어요.")
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
            }
            ForEach(suggestions) { suggestion in
                HStack(spacing: Space.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(suggestion.en)
                            .font(SayFont.bodyBold)
                            .foregroundStyle(SayColor.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(suggestion.ko)
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    CircleIconButton(icon: "speaker.wave.2.fill", size: 36, tint: SayColor.primary, background: SayColor.light) {
                        speaker.speak(suggestion.en)
                    }
                }
            }
        }
        .padding(Space.l)
        .background(SayColor.background)
        .overlay(alignment: .top) { Rectangle().fill(SayColor.line).frame(height: 1) }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: - 하단 입력

    private var bottomBar: some View {
        VStack(spacing: Space.s) {
            if showKeyboard {
                HStack(spacing: Space.s) {
                    TextField("영어로 입력해 보세요", text: $draft)
                        .font(SayFont.body)
                        .textInputAutocapitalization(.sentences)
                        .focused($draftFocused)
                        .submitLabel(.send)
                        .onSubmit { sendDraft() }
                        .padding(.horizontal, Space.l)
                        .frame(height: 48)
                        .background(SayColor.surface)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                    CircleIconButton(icon: "arrow.up", size: 48, tint: .white, background: SayColor.primary) {
                        sendDraft()
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || !canAnswer)
                }
                .pagePadding()
            }
            HStack {
                CircleIconButton(icon: showKeyboard ? "keyboard.chevron.compact.down" : "keyboard", size: 52) {
                    showKeyboard.toggle()
                    draftFocused = showKeyboard
                }
                .accessibilityLabel("텍스트로 입력")
                Spacer()
                MicButton(isRecording: phase == .listening, level: recognizer.level, busy: phase == .thinking, size: 76) {
                    micTapped()
                }
                .disabled(!(canAnswer || phase == .listening || phase == .speaking))
                .opacity(canAnswer || phase == .listening || phase == .speaking ? 1 : 0.5)
                Spacer()
                CircleIconButton(icon: "lightbulb.fill", size: 52, tint: showHints ? .white : SayColor.warning, background: showHints ? SayColor.warning : SayColor.surface) {
                    withAnimation(.easeInOut(duration: 0.2)) { showHints.toggle() }
                }
                .accessibilityLabel("추천 답변")
            }
            .pagePadding()
        }
        .padding(.bottom, Space.s)
    }

    private var canAnswer: Bool { phase == .idle }

    // MARK: - 대화 진행

    private func begin() {
        startedAt = Date()
        phase = .loading
        requestReply()
    }

    private func requestReply() {
        guard TutorAPI.isConfigured else {
            phase = .failed(TutorError.notConfigured.message)
            return
        }
        if messages.isEmpty { phase = .loading } else { phase = .thinking }
        let history = messages.suffix(14).map { TutorTurn(role: $0.isUser ? "user" : "assistant", text: $0.text) }
        let scenarioID = scenario.id
        let currentLevel = level
        let chosenTopic = topic
        let swapped = swap
        Task {
            do {
                let reply = try await TutorAPI.chat(scenario: scenarioID, level: currentLevel, history: Array(history), topic: chosenTopic, swap: swapped)
                await MainActor.run { receive(reply) }
            } catch let error as TutorError {
                await MainActor.run { phase = .failed(error.message) }
            } catch {
                await MainActor.run { phase = .failed(TutorError.unavailable.message) }
            }
        }
    }

    private func receive(_ reply: TutorReply) {
        guard summary == nil else { return }
        if let correction = reply.correction, let i = messages.lastIndex(where: { $0.isUser }) {
            messages[i].correction = correction
            corrections.append(CorrectionRecord(id: UUID(), said: messages[i].text, better: correction.better, note: correction.note_ko, tag: correction.tag, date: Date()))
        }
        suggestions = reply.suggestions
        showKorean = false
        withAnimation(.easeInOut(duration: 0.25)) {
            messages.append(TalkMessage(isUser: false, text: reply.reply, ko: reply.reply_ko))
        }
        if phase == .paused { return }
        if DebugShot.screen == "talk-correction" || DebugShot.screen == "talk-report", userTurns == 0 {
            phase = .idle
            send("I want one coffee ice please")
            return
        }
        if DebugShot.screen == "talk-report" {
            if userTurns == 1 {
                phase = .idle
                send("Big one. And I want eat cake too.")
                return
            }
            userTurns = 3
            end()
            return
        }
        phase = .idle
        speakLatest(slow: false)
    }

    private func speakLatest(slow: Bool) {
        guard let message = lastAI, phase != .listening, phase != .thinking else { return }
        phase = .speaking
        speaker.speak(message.text, slow: slow) {
            if phase == .speaking { phase = .idle }
        }
    }

    private func micTapped() {
        note = ""
        if phase == .listening {
            phase = .thinking
            Task {
                let text = await recognizer.stop()
                await MainActor.run {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        note = "소리가 들리지 않았어요. 다시 말해 주세요."
                        phase = .idle
                    } else {
                        send(trimmed)
                    }
                }
            }
            return
        }
        speaker.stop()
        Task {
            let allowed = await recognizer.requestPermission()
            await MainActor.run {
                guard allowed else {
                    note = "마이크와 음성 인식 권한이 필요해요. 설정에서 허용하거나 키보드로 입력해 주세요."
                    phase = .idle
                    return
                }
                do {
                    try recognizer.start()
                    phase = .listening
                } catch {
                    note = "지금은 음성 인식을 쓸 수 없어요. 키보드로 입력해 주세요."
                    phase = .idle
                }
            }
        }
    }

    private func sendDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, canAnswer else { return }
        draft = ""
        draftFocused = false
        showKeyboard = false
        send(text)
    }

    private func send(_ text: String) {
        speaker.stop()
        withAnimation(.easeInOut(duration: 0.2)) {
            messages.append(TalkMessage(isUser: true, text: String(text.prefix(400))))
            showHints = false
        }
        userTurns += 1
        requestReply()
    }

    private func togglePause() {
        if phase == .paused {
            startedAt = Date()
            phase = .idle
            return
        }
        guard phase != .thinking, phase != .loading else { return }
        speaker.stop()
        recognizer.cancel()
        activeSeconds += Int(Date().timeIntervalSince(startedAt))
        phase = .paused
    }

    private func end() {
        speaker.stop()
        recognizer.cancel()
        if phase != .paused {
            activeSeconds += Int(Date().timeIntervalSince(startedAt))
        }
        let seconds = max(1, activeSeconds)
        let outcome = store.finishTalk(turns: userTurns, seconds: seconds, corrections: corrections, missionLesson: mission)
        let userTexts = messages.filter { $0.isUser }.map { $0.text }
        let words = userTexts.reduce(0) { $0 + TextTools.tokens($1).count }
        if outcome.xp > 0 {
            store.addRecent(title: "AI 회화 · \(scenario.title)", kind: "talk", xp: outcome.xp)
        }
        withAnimation(.easeInOut(duration: 0.3)) {
            summary = TalkSummary(
                turns: userTurns, seconds: seconds, xp: outcome.xp, bonus: outcome.bonus, corrections: corrections,
                wordsPerTurn: userTexts.isEmpty ? 0 : Int((Double(words) / Double(userTexts.count)).rounded())
            )
        }
        // 두 번 이상 말했으면 AI 에게 대화 전체 분석을 받는다.
        guard userTexts.count >= 2, TutorAPI.isConfigured else {
            reportFailed = true
            return
        }
        let history = messages.suffix(24).map { TutorTurn(role: $0.isUser ? "user" : "assistant", text: $0.text) }
        let scenarioID = scenario.id
        let currentLevel = level
        Task {
            let result = try? await TutorAPI.report(scenario: scenarioID, level: currentLevel, history: Array(history))
            await MainActor.run {
                if let result {
                    store.recordReport(result)
                    withAnimation(.easeInOut(duration: 0.3)) { report = result }
                } else {
                    reportFailed = true
                }
            }
        }
    }
}

// MARK: - 단어 뜻

private struct WordSheet: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var speaker = Speaker()
    let lookup: WordLookup

    @State private var definition: TutorDefinition? = nil
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack {
                Text(lookup.word)
                    .font(SayFont.display)
                    .foregroundStyle(SayColor.text)
                CircleIconButton(icon: "speaker.wave.2.fill", size: 40, tint: SayColor.primary, background: SayColor.light) {
                    speaker.speak(lookup.word)
                }
                Spacer()
            }
            if let definition {
                Text(definition.ko)
                    .font(SayFont.heading)
                    .foregroundStyle(SayColor.primary)
                if !definition.example.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(definition.example)
                            .font(SayFont.body)
                            .foregroundStyle(SayColor.text)
                        Text(definition.example_ko)
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.sub)
                    }
                }
                Spacer(minLength: 0)
                let saved = store.isSaved(lookup.word)
                Button(saved ? "단어장에 저장됨" : "단어장에 저장") {
                    store.saveWord(SavedWord(word: lookup.word, ko: definition.ko, example: definition.example, exampleKo: definition.example_ko, savedAt: Date()))
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(saved)
            } else if failed {
                Text("뜻을 불러오지 못했어요. 잠시 후 다시 시도해 주세요.")
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
                Spacer(minLength: 0)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.top, Space.xl)
                Spacer(minLength: 0)
            }
        }
        .padding(Space.page)
        .padding(.top, Space.l)
        .task {
            do {
                definition = try await TutorAPI.define(word: lookup.word, sentence: lookup.sentence)
            } catch {
                failed = true
            }
        }
    }
}

// MARK: - 대화 기록

private struct TranscriptSheet: View {
    let messages: [TalkMessage]

    var body: some View {
        ScrollView {
            VStack(spacing: Space.m) {
                Text("대화 기록")
                    .font(SayFont.heading)
                    .foregroundStyle(SayColor.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, Space.xl)
                ForEach(messages) { message in
                    HStack {
                        if message.isUser { Spacer(minLength: 40) }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(message.text)
                                .font(SayFont.body)
                                .foregroundStyle(message.isUser ? Color.white : SayColor.text)
                            if let correction = message.correction {
                                Text("→ " + correction.better)
                                    .font(SayFont.caption)
                                    .foregroundStyle(Color.white.opacity(0.85))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(message.isUser ? SayColor.primary : SayColor.surface)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                        if !message.isUser { Spacer(minLength: 40) }
                    }
                }
            }
            .pagePadding()
            .padding(.bottom, Space.xl)
        }
    }
}

// MARK: - 대화 정리와 분석

private struct TalkSummaryView: View {
    @StateObject private var speaker = Speaker()

    let scenario: Scenario
    let summary: TalkSummary
    let isMission: Bool
    let report: TutorReport?
    let reportFailed: Bool
    let done: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(summary.xp > 0 ? "대화 완료!" : "대화를 마쳤어요")
                            .font(SayFont.display)
                            .foregroundStyle(SayColor.text)
                        Text("\(scenario.title) · \(scenario.partner)")
                            .font(SayFont.body)
                            .foregroundStyle(SayColor.sub)
                    }
                    .padding(.top, Space.xxl)

                    HStack(spacing: Space.m) {
                        stat("bolt.fill", "+\(summary.xp + (summary.bonus ? XP.dailyGoal : 0))", "XP")
                        stat("bubble.left.and.bubble.right.fill", "\(summary.turns)번", "주고받음")
                        stat("clock.fill", summary.seconds >= 60 ? "\(summary.seconds / 60)분" : "\(summary.seconds)초", "대화 시간")
                    }

                    if summary.xp == 0 {
                        Text(isMission ? "3번 이상 주고받아야 미션이 완료돼요. 다시 도전해 보세요." : "3번 이상 주고받으면 XP를 받을 수 있어요.")
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.sub)
                    } else if summary.bonus {
                        Label("오늘 목표 달성! 보너스 +\(XP.dailyGoal) XP", systemImage: "target")
                            .font(SayFont.bodyBold)
                            .foregroundStyle(SayColor.primary)
                    }

                    analysis

                    if let report, !report.expressions.isEmpty {
                        VStack(alignment: .leading, spacing: Space.s) {
                            SectionTitle(title: "다음에 써 볼 표현")
                            ForEach(report.expressions) { item in
                                HStack(spacing: Space.m) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.en)
                                            .font(SayFont.bodyBold)
                                            .foregroundStyle(SayColor.text)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Text(item.ko)
                                            .font(SayFont.caption)
                                            .foregroundStyle(SayColor.sub)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: Space.s)
                                    CircleIconButton(icon: "speaker.wave.2.fill", size: 36, tint: SayColor.primary, background: SayColor.light) {
                                        speaker.speak(item.en)
                                    }
                                }
                                .padding(.vertical, Space.xs)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: Space.m) {
                        SectionTitle(title: "개선할 문장", trailing: "\(improvements.count)개")
                        if improvements.isEmpty {
                            Text(summary.turns > 0 ? "고칠 문장이 없었어요. 잘했어요!" : "아직 말한 문장이 없어요.")
                                .font(SayFont.body)
                                .foregroundStyle(SayColor.sub)
                        }
                        ForEach(improvements) { record in
                            CorrectionRow(record: record)
                        }
                    }
                }
                .pagePadding()
                .padding(.bottom, Space.xl)
            }
            Button("완료") { done() }
                .buttonStyle(PrimaryButtonStyle())
                .pagePadding()
                .padding(.bottom, Space.l)
        }
        .onDisappear { speaker.stop() }
    }

    /// 대화 중 받은 교정에, 대화 전체 분석에서 새로 나온 문장을 더한다.
    private var improvements: [CorrectionRecord] {
        var list = summary.corrections
        for item in report?.improve ?? [] where !list.contains(where: { $0.said.lowercased() == item.said.lowercased() }) {
            list.append(CorrectionRecord(id: UUID(), said: item.said, better: item.better, note: item.note_ko, tag: "other", date: Date()))
        }
        return list
    }

    @ViewBuilder
    private var analysis: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "AI 대화 분석")
            if let report {
                scoreRow("문법 정확도", report.grammar)
                scoreRow("어휘 활용", report.vocabulary)
                scoreRow("문장 자연스러움", report.naturalness)
                HStack {
                    Text("대화 참여도")
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.text)
                    Spacer()
                    Text("\(summary.turns)번 · 한 번에 평균 \(summary.wordsPerTurn)단어")
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.sub)
                }
                if !report.summary_ko.isEmpty {
                    Text(report.summary_ko)
                        .font(SayFont.body)
                        .foregroundStyle(SayColor.text)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(Space.l)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(SayColor.light)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                }
                Text("점수는 AI가 대화 글자를 보고 매긴 참고용이에요. 발음은 회화에서 측정하지 않고, 발음 연습에서 따로 확인해요.")
                    .font(SayFont.small)
                    .foregroundStyle(SayColor.sub)
                    .lineSpacing(3)
            } else if reportFailed {
                Text(summary.turns >= 2 ? "지금은 분석을 불러오지 못했어요." : "두 번 이상 말하면 AI가 대화를 분석해 드려요.")
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
            } else {
                HStack(spacing: Space.m) {
                    ProgressView()
                    Text("AI가 대화를 분석하고 있어요")
                        .font(SayFont.body)
                        .foregroundStyle(SayColor.sub)
                }
            }
        }
    }

    private func scoreRow(_ name: String, _ value: Int) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(name)
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.text)
                Spacer()
                Text("\(value)")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(SayColor.primary)
                    .monospacedDigit()
            }
            SayProgressBar(value: Double(value) / 100, height: 8)
        }
    }

    private func stat(_ icon: String, _ value: String, _ label: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(SayColor.primary)
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(SayColor.text)
            Text(label)
                .font(SayFont.small)
                .foregroundStyle(SayColor.sub)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 96)
        .background(SayColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
    }
}

/// 교정 한 건 (회화 정리, 복습 탭 공용)
struct CorrectionRow: View {
    let record: CorrectionRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(record.said)
                .font(SayFont.body)
                .foregroundStyle(SayColor.sub)
                .strikethrough(true, color: SayColor.locked)
                .fixedSize(horizontal: false, vertical: true)
            Text(record.better)
                .font(SayFont.bodyBold)
                .foregroundStyle(SayColor.text)
                .fixedSize(horizontal: false, vertical: true)
            if !record.note.isEmpty {
                Text(record.note)
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SayColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
    }
}
