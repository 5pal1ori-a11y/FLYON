import SwiftUI

// 문제 풀이 화면. 레슨, 복습, 문법 연습이 같은 화면을 쓴다.
// 문제 유형: 단어 뜻, 문장 이해, 듣기, 빈칸, 문장 배열, 영어로 쓰기, 따라 말하기, 직접 답하기, 문장 고치기

enum PlayerMode {
    case lesson(Lesson)
    case review([ReviewItem])
    case drill([CorrectionRecord])
    case practice
}

private enum AnswerResult: Equatable {
    case correct
    case wrong
}

private struct Completion {
    let xp: Int
    let bonus: Bool
    let accuracy: Int
    let seconds: Int
    let wrongCount: Int
}

struct LessonPlayerView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @StateObject private var speaker = Speaker()
    @StateObject private var recognizer = SpeechRecognizer()

    let mode: PlayerMode

    @State private var queue: [Exercise] = []
    @State private var index = 0
    @State private var picked: String? = nil
    @State private var placed: [Int] = []
    @State private var typed = ""
    @State private var result: AnswerResult? = nil
    @State private var answered = 0
    @State private var mistakes = 0
    @State private var startedAt = Date()
    @State private var completion: Completion? = nil
    @State private var showQuit = false
    @State private var spoken = ""
    @State private var note = ""          // 말하기·쓰기 문제의 안내와 해설
    @State private var better = ""        // AI 가 알려 준 더 자연스러운 문장
    @State private var processing = false
    @State private var wrongItems: [ReviewItem] = []
    @State private var wrongRound = false  // 완료 화면에서 "틀린 문제 복습"을 누른 뒤의 추가 라운드
    @FocusState private var typing: Bool

    private var current: Exercise? {
        index < queue.count ? queue[index] : nil
    }

    private var title: String {
        if wrongRound { return "틀린 문제 복습" }
        switch mode {
        case .lesson(let lesson): return lesson.title
        case .review: return "복습"
        case .drill: return "문법 연습"
        case .practice: return "무한 연습"
        }
    }

    private var isPractice: Bool {
        if case .practice = mode { return !wrongRound }
        return false
    }

    private var isLessonMode: Bool {
        if case .lesson = mode { return !wrongRound }
        return false
    }

    var body: some View {
        ZStack {
            SayColor.background.ignoresSafeArea()
            if let completion {
                CompletionView(
                    title: title,
                    completion: completion,
                    canReviewWrong: completion.wrongCount > 0 && !wrongRound,
                    nextLesson: isLessonMode ? store.nextLesson : nil,
                    reviewWrong: startWrongRound,
                    again: isPractice ? startAgain : nil,
                    openNext: { lesson in
                        router.session = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { router.start(lesson) }
                    },
                    done: { router.session = nil }
                )
                .transition(.opacity)
            } else if let exercise = current {
                VStack(spacing: 0) {
                    topBar
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.xl) {
                            VStack(alignment: .leading, spacing: 6) {
                                if exercise.isRetry {
                                    Text("다시 풀기")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(SayColor.warning)
                                }
                                Text(exercise.kind.title)
                                    .font(SayFont.title)
                                    .foregroundStyle(SayColor.text)
                            }
                            content(exercise)
                        }
                        .pagePadding()
                        .padding(.top, Space.xl)
                        .padding(.bottom, Space.xl)
                        .id(exercise.id)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    bottom(exercise)
                }
            }
        }
        .onAppear(perform: prepare)
        .onDisappear {
            speaker.stop()
            recognizer.cancel()
        }
        .confirmationDialog("학습을 그만할까요?", isPresented: $showQuit, titleVisibility: .visible) {
            Button("그만하기", role: .destructive) { router.session = nil }
            Button("계속 학습", role: .cancel) {}
        } message: {
            Text("지금 나가면 이 학습의 진행 상황은 저장되지 않아요.")
        }
    }

    // MARK: - 준비 · 진행

    private func prepare() {
        guard queue.isEmpty else { return }
        switch mode {
        case .lesson(let lesson): queue = ExerciseBuilder.lesson(lesson)
        case .review(let items): queue = ExerciseBuilder.review(items: items)
        case .drill(let records): queue = ExerciseBuilder.drill(records)
        case .practice: queue = ExerciseBuilder.practice(level: store.currentLevel)
        }
        startedAt = Date()
        if let screen = DebugShot.screen, screen.hasPrefix("lesson-") {
            let wanted = String(screen.dropFirst(7))
            if wanted == "complete" {
                completion = Completion(xp: XP.lesson, bonus: true, accuracy: 92, seconds: 154, wrongCount: 1)
                return
            }
            if let i = queue.firstIndex(where: { $0.kind.rawValue == wanted }) {
                queue.swapAt(0, i)
            }
        }
        if queue.isEmpty {
            router.session = nil
            return
        }
        autoPlay()
    }

    private func autoPlay() {
        guard let exercise = current else { return }
        if exercise.kind == .listen || exercise.kind == .speak || exercise.kind == .answer {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if current?.id == exercise.id, result == nil { speaker.speak(exercise.prompt) }
            }
        }
    }

    /// 객관식·배열 문제 채점
    private func check(_ exercise: Exercise) {
        let correct: Bool
        switch exercise.kind {
        case .order, .fix:
            let built = placed.map { exercise.tiles[$0] }.joined(separator: " ")
            correct = built.lowercased() == exercise.answer.lowercased()
        default:
            correct = (picked ?? "").lowercased() == exercise.answer.lowercased()
        }
        grade(exercise, correct: correct, reviewKind: .wrong)
        if correct, exercise.kind != .word {
            speaker.speak(exercise.source.en)
        }
    }

    /// 직접 쓴 답 채점. 정답과 같으면 바로 통과시키고, 다르면 AI 가 뜻이 맞는지 판단한다.
    private func checkTyped(_ exercise: Exercise) {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !processing else { return }
        typing = false
        if exercise.kind == .translate, TextTools.normalized(text) == TextTools.normalized(exercise.answer) {
            better = ""
            note = ""
            grade(exercise, correct: true, reviewKind: .wrong)
            return
        }
        processing = true
        Task {
            var graded: TutorGrade? = nil
            if exercise.kind == .translate {
                graded = try? await TutorAPI.gradeTranslation(ko: exercise.prompt, target: exercise.answer, answer: text)
            } else {
                graded = try? await TutorAPI.gradeAnswer(question: exercise.prompt, answer: text)
            }
            await MainActor.run {
                processing = false
                guard current?.id == exercise.id, result == nil else { return }
                if let graded {
                    better = graded.better
                    note = graded.note_ko
                    grade(exercise, correct: graded.correct, reviewKind: .wrong)
                } else if exercise.kind == .translate {
                    // AI 에 연결하지 못하면 모범 답안과 얼마나 같은지로만 판단한다.
                    better = ""
                    note = "AI 채점에 연결하지 못해 모범 답안과 비교했어요."
                    grade(exercise, correct: TextTools.similarity(spoken: text, target: exercise.answer) >= 0.85, reviewKind: .wrong)
                } else {
                    // 정답이 정해져 있지 않은 문제라 AI 없이는 채점하지 않는다.
                    note = "지금은 AI 채점에 연결할 수 없어요. 이 문제는 건너뛸게요."
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        if current?.id == exercise.id, result == nil { next() }
                    }
                }
            }
        }
    }

    private func grade(_ exercise: Exercise, correct: Bool, reviewKind: ReviewKind) {
        answered += 1
        store.recordAnswer(kind: exercise.kind, correct: correct)
        // 표현 자체를 틀린 문제만 복습 목록에 넣는다. (자유 답변·문장 고치기는 제외)
        let tracksPhrase = exercise.kind != .answer && exercise.kind != .fix
        if correct {
            if tracksPhrase, !isLessonMode { store.recordReviewHit(exercise.source) }
        } else {
            mistakes += 1
            if tracksPhrase {
                store.recordMiss(exercise.source, kind: reviewKind, isWord: exercise.kind == .word)
                if !wrongItems.contains(where: { $0.en == exercise.source.en }) {
                    wrongItems.append(ReviewItem(en: exercise.source.en, ko: exercise.source.ko, kind: reviewKind, isWord: exercise.kind == .word, misses: 1, lastMiss: Date()))
                }
            }
            if !exercise.isRetry, exercise.kind != .answer {
                // 틀린 문제는 마지막에 한 번 더 나온다.
                var retry = Exercise(
                    kind: exercise.kind, source: exercise.source, prompt: exercise.prompt,
                    options: exercise.options.shuffled(), answer: exercise.answer, tiles: exercise.tiles.shuffled()
                )
                retry.isRetry = true
                queue.append(retry)
            }
        }
        UINotificationFeedbackGenerator().notificationOccurred(correct ? .success : .error)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            result = correct ? .correct : .wrong
        }
    }

    private func next() {
        speaker.stop()
        recognizer.cancel()
        picked = nil
        placed = []
        typed = ""
        spoken = ""
        note = ""
        better = ""
        processing = false
        withAnimation(.easeInOut(duration: 0.2)) { result = nil }
        if index + 1 >= queue.count {
            finish()
        } else {
            withAnimation(.easeInOut(duration: 0.25)) { index += 1 }
            autoPlay()
        }
    }

    private func finish() {
        let seconds = max(1, Int(Date().timeIntervalSince(startedAt)))
        let accuracy = answered == 0 ? 100 : Int((Double(answered - mistakes) / Double(answered) * 100).rounded())
        let xp: Int
        let bonus: Bool
        if wrongRound {
            bonus = store.finishReview(seconds: seconds)
            xp = XP.review
            store.addRecent(title: "틀린 문제 복습", kind: "review", xp: xp)
        } else {
            switch mode {
            case .lesson(let lesson):
                bonus = store.completeLesson(lesson, seconds: seconds)
                xp = XP.lesson
                store.addRecent(title: lesson.title, kind: "lesson", xp: xp)
            case .review:
                bonus = store.finishReview(seconds: seconds)
                xp = XP.review
                store.addRecent(title: "복습", kind: "review", xp: xp)
            case .drill:
                bonus = store.finishReview(seconds: seconds)
                xp = XP.review
                store.addRecent(title: "문법 연습", kind: "drill", xp: xp)
            case .practice:
                bonus = store.finishReview(seconds: seconds)
                xp = XP.review
                store.addRecent(title: "무한 연습 10문제", kind: "review", xp: xp)
            }
        }
        withAnimation(.easeInOut(duration: 0.3)) {
            completion = Completion(xp: xp, bonus: bonus, accuracy: max(0, accuracy), seconds: seconds, wrongCount: wrongItems.count)
        }
    }

    /// 완료 화면에서 방금 틀린 문제만 다시 푼다.
    private func startWrongRound() {
        let items = wrongItems
        wrongItems = []
        wrongRound = true
        queue = ExerciseBuilder.review(items: items)
        index = 0
        answered = 0
        mistakes = 0
        startedAt = Date()
        withAnimation(.easeInOut(duration: 0.3)) { completion = nil }
        autoPlay()
    }

    /// 무한 연습: 새 문제 10개로 바로 한 세트 더
    private func startAgain() {
        wrongItems = []
        queue = ExerciseBuilder.practice(level: store.currentLevel)
        index = 0
        answered = 0
        mistakes = 0
        startedAt = Date()
        withAnimation(.easeInOut(duration: 0.3)) { completion = nil }
        autoPlay()
    }

    // MARK: - 상단

    private var topBar: some View {
        HStack(spacing: Space.m) {
            CircleIconButton(icon: "xmark", size: 40) { showQuit = true }
                .accessibilityLabel("닫기")
            SayProgressBar(value: Double(index) / Double(max(1, queue.count)), height: 10)
            Text("\(min(index + 1, queue.count))/\(queue.count)")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(SayColor.sub)
                .monospacedDigit()
        }
        .pagePadding()
        .padding(.top, Space.s)
    }

    // MARK: - 문제 내용

    @ViewBuilder
    private func content(_ exercise: Exercise) -> some View {
        switch exercise.kind {
        case .word:
            HStack(spacing: Space.m) {
                Text(exercise.prompt)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(SayColor.text)
                listenButton(exercise.prompt)
            }
            options(exercise)
        case .meaning:
            HStack(alignment: .top, spacing: Space.m) {
                Text(exercise.prompt)
                    .font(SayFont.english)
                    .foregroundStyle(SayColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                listenButton(exercise.prompt)
            }
            options(exercise)
        case .blank:
            VStack(alignment: .leading, spacing: Space.s) {
                Text(exercise.prompt)
                    .font(SayFont.english)
                    .foregroundStyle(SayColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(exercise.source.ko)
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
            }
            options(exercise)
        case .listen:
            HStack(spacing: Space.l) {
                Button {
                    speaker.speak(exercise.prompt)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 88, height: 88)
                        .background(SayColor.primary)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("다시 듣기")
                Button {
                    speaker.speak(exercise.prompt, slow: true)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "tortoise.fill")
                            .font(.system(size: 18, weight: .semibold))
                        Text("천천히")
                            .font(SayFont.small)
                    }
                    .foregroundStyle(SayColor.primary)
                    .frame(width: 64, height: 64)
                    .background(SayColor.light)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("천천히 듣기")
            }
            options(exercise)
        case .order:
            Text(exercise.prompt)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(SayColor.text)
                .fixedSize(horizontal: false, vertical: true)
            tilesContent(exercise)
        case .fix:
            VStack(alignment: .leading, spacing: 6) {
                Text("내가 말한 문장")
                    .font(SayFont.small)
                    .foregroundStyle(SayColor.sub)
                Text(exercise.prompt)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(SayColor.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            tilesContent(exercise)
        case .translate:
            Text(exercise.prompt)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(SayColor.text)
                .fixedSize(horizontal: false, vertical: true)
            typedContent(placeholder: "영어로 입력하세요", hint: "뜻이 같으면 다른 표현도 정답으로 인정해요.")
        case .answer:
            HStack(alignment: .top, spacing: Space.m) {
                Text(exercise.prompt)
                    .font(SayFont.english)
                    .foregroundStyle(SayColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                listenButton(exercise.prompt)
            }
            typedContent(placeholder: "내 답을 영어로 입력하세요", hint: "정해진 답은 없어요. 질문에 맞게 자유롭게 답하면 AI가 확인해요.")
        case .speak:
            speakContent(exercise)
        }
    }

    private func listenButton(_ text: String) -> some View {
        CircleIconButton(icon: "speaker.wave.2.fill", size: 40, tint: SayColor.primary, background: SayColor.light) {
            speaker.speak(text)
        }
        .accessibilityLabel("듣기")
    }

    private func options(_ exercise: Exercise) -> some View {
        VStack(spacing: Space.m) {
            ForEach(exercise.options, id: \.self) { option in
                Button {
                    picked = option
                } label: {
                    ChoiceRow(title: option, state: optionState(option, exercise: exercise))
                }
                .buttonStyle(PressStyle())
                .disabled(result != nil)
            }
        }
    }

    private func optionState(_ option: String, exercise: Exercise) -> ChoiceRow.ChoiceState {
        guard let result else { return picked == option ? .selected : .normal }
        if option == exercise.answer { return .correct }
        if option == picked, result == .wrong { return .wrong }
        return .dimmed
    }

    private func typedContent(placeholder: String, hint: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            TextField(placeholder, text: $typed, axis: .vertical)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(SayColor.text)
                .lineLimit(3...5)
                .textInputAutocapitalization(.sentences)
                .autocorrectionDisabled()
                .focused($typing)
                .padding(Space.l)
                .background(SayColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                .disabled(result != nil || processing)
            Text(result == nil && !note.isEmpty ? note : hint)
                .font(SayFont.caption)
                .foregroundStyle(SayColor.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tilesContent(_ exercise: Exercise) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            // 답을 놓는 곳
            VStack(spacing: 0) {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(placed, id: \.self) { tileIndex in
                        Button {
                            placed.removeAll { $0 == tileIndex }
                        } label: {
                            tile(exercise.tiles[tileIndex], style: .placed)
                        }
                        .buttonStyle(PressStyle())
                        .disabled(result != nil)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                Rectangle().fill(SayColor.line).frame(height: 1)
            }

            // 단어 타일
            FlowLayout(spacing: 8, lineSpacing: 8, centered: true) {
                ForEach(exercise.tiles.indices, id: \.self) { tileIndex in
                    let used = placed.contains(tileIndex)
                    Button {
                        if !used { placed.append(tileIndex) }
                    } label: {
                        tile(exercise.tiles[tileIndex], style: used ? .used : .bank)
                    }
                    .buttonStyle(PressStyle())
                    .disabled(used || result != nil)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .animation(.easeOut(duration: 0.15), value: placed)
    }

    private enum TileStyle { case bank, placed, used }

    private func tile(_ text: String, style: TileStyle) -> some View {
        Text(text)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(style == .used ? Color.clear : SayColor.text)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(style == .used ? SayColor.surface : style == .placed ? SayColor.light : SayColor.background)
            .overlay(
                RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                    .stroke(style == .placed ? SayColor.primary.opacity(0.4) : SayColor.line, lineWidth: 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
    }

    // MARK: - 말하기

    private func speakContent(_ exercise: Exercise) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(exercise.prompt)
                    .font(SayFont.english)
                    .foregroundStyle(SayColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(exercise.source.ko)
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
            }
            HStack(spacing: Space.m) {
                CircleIconButton(icon: "speaker.wave.2.fill", size: 44, tint: SayColor.primary, background: SayColor.light) {
                    speaker.speak(exercise.prompt)
                }
                .accessibilityLabel("듣기")
                CircleIconButton(icon: "tortoise.fill", size: 44, tint: SayColor.primary, background: SayColor.light) {
                    speaker.speak(exercise.prompt, slow: true)
                }
                .accessibilityLabel("천천히 듣기")
            }

            VStack(spacing: Space.m) {
                MicButton(isRecording: recognizer.isRecording, level: recognizer.level, busy: processing) {
                    toggleSpeak(exercise)
                }
                .disabled(result != nil || processing)

                Text(speakStatus)
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.sub)
                    .multilineTextAlignment(.center)

                let heard = recognizer.isRecording ? recognizer.transcript : spoken
                if !heard.isEmpty {
                    Text(heard)
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.text)
                        .multilineTextAlignment(.center)
                        .padding(Space.m)
                        .frame(maxWidth: .infinity)
                        .background(SayColor.surface)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Space.l)
        }
    }

    private var speakStatus: String {
        if !note.isEmpty { return note }
        if processing { return "확인하는 중이에요" }
        if recognizer.isRecording { return "듣고 있어요. 다 말했으면 버튼을 눌러 주세요." }
        return "버튼을 누르고 문장을 말해 보세요"
    }

    private func toggleSpeak(_ exercise: Exercise) {
        if recognizer.isRecording {
            processing = true
            Task {
                let text = await recognizer.stop()
                await MainActor.run {
                    processing = false
                    spoken = text
                    if text.trimmingCharacters(in: .whitespaces).isEmpty {
                        note = "소리가 들리지 않았어요. 다시 한 번 말해 주세요."
                        return
                    }
                    let score = TextTools.similarity(spoken: text, target: exercise.answer)
                    if score < 0.7 {
                        let missed = TextTools.missedWords(spoken: text, target: exercise.answer)
                        note = missed.isEmpty ? "" : "놓친 단어: " + missed.prefix(4).joined(separator: ", ")
                    }
                    grade(exercise, correct: score >= 0.7, reviewKind: .pronunciation)
                }
            }
            return
        }
        speaker.stop()
        note = ""
        spoken = ""
        Task {
            let allowed = await recognizer.requestPermission()
            await MainActor.run {
                guard allowed else {
                    note = "마이크와 음성 인식 권한이 필요해요. 설정에서 허용하거나 아래에서 건너뛸 수 있어요."
                    return
                }
                do {
                    try recognizer.start()
                } catch {
                    note = "지금은 음성 인식을 쓸 수 없어요. 아래에서 건너뛸 수 있어요."
                }
            }
        }
    }

    // MARK: - 하단

    @ViewBuilder
    private func bottom(_ exercise: Exercise) -> some View {
        if let result {
            FeedbackPanel(
                correct: result == .correct,
                exercise: exercise,
                note: note,
                better: better,
                saved: store.isSaved(exercise.source.en),
                saveWord: {
                    store.saveWord(SavedWord(word: exercise.source.en, ko: exercise.source.ko, example: "", exampleKo: "", savedAt: Date()))
                },
                next: next
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if exercise.kind == .speak {
            Button("지금은 말하기 어려워요") {
                next()
            }
            .font(SayFont.bodyBold)
            .foregroundStyle(SayColor.sub)
            .frame(height: 54)
            .padding(.bottom, Space.s)
        } else if exercise.kind == .translate || exercise.kind == .answer {
            Button {
                checkTyped(exercise)
            } label: {
                if processing {
                    ProgressView().tint(.white)
                } else {
                    Text("확인")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty || processing)
            .pagePadding()
            .padding(.bottom, Space.l)
        } else {
            Button("확인") {
                check(exercise)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(exercise.kind == .order || exercise.kind == .fix ? placed.isEmpty : picked == nil)
            .pagePadding()
            .padding(.bottom, Space.l)
        }
    }
}

// MARK: - 정답 · 오답 안내와 해설

private struct FeedbackPanel: View {
    let correct: Bool
    let exercise: Exercise
    let note: String
    let better: String
    let saved: Bool
    let saveWord: () -> Void
    let next: () -> Void

    private var headline: String {
        if correct { return "정답이에요!" }
        return exercise.kind == .speak ? "조금만 더 또렷하게!" : "아쉬워요"
    }

    /// 정답으로 보여 줄 문장
    private var answerLine: String {
        switch exercise.kind {
        case .word: return "\(exercise.source.en) · \(exercise.source.ko)"
        case .answer: return better
        case .translate: return better.isEmpty ? exercise.source.en : better
        default: return exercise.source.en
        }
    }

    /// 해설: 단어·자유 답변은 따로 붙이지 않고, 나머지는 한국어 뜻(문장 고치기는 교정 이유)을 보여 준다.
    private var explanation: String {
        switch exercise.kind {
        case .word, .answer: return ""
        default: return exercise.source.ko
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 24, weight: .bold))
                Text(headline)
                    .font(SayFont.heading)
                Spacer()
                if exercise.kind == .word {
                    Button(action: saveWord) {
                        Label(saved ? "저장됨" : "단어장", systemImage: saved ? "bookmark.fill" : "bookmark")
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.text)
                            .padding(.horizontal, 12)
                            .frame(height: 34)
                            .background(Color.white)
                            .clipShape(Capsule())
                    }
                    .disabled(saved)
                }
            }
            .foregroundStyle(correct ? SayColor.success : SayColor.danger)

            VStack(alignment: .leading, spacing: 4) {
                if !answerLine.isEmpty {
                    Text(exercise.kind == .answer || (exercise.kind == .translate && !better.isEmpty) ? "자연스러운 표현" : correct ? "문장" : "정답")
                        .font(SayFont.small)
                        .foregroundStyle(SayColor.sub)
                    Text(answerLine)
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !explanation.isEmpty {
                    Text(explanation)
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !note.isEmpty {
                    Text(note)
                        .font(SayFont.caption)
                        .foregroundStyle(correct ? SayColor.success : SayColor.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Button("계속") { next() }
                .buttonStyle(PrimaryButtonStyle(color: correct ? SayColor.success : SayColor.danger))
        }
        .padding(Space.page)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((correct ? SayColor.successLight : SayColor.dangerLight).ignoresSafeArea(edges: .bottom))
    }
}

// MARK: - 학습 완료

private struct CompletionView: View {
    @EnvironmentObject private var store: AppStore

    let title: String
    let completion: Completion
    let canReviewWrong: Bool
    let nextLesson: Lesson?
    let reviewWrong: () -> Void
    let again: (() -> Void)?
    let openNext: (Lesson) -> Void
    let done: () -> Void

    @State private var appear = false
    @State private var shownXP = 0

    private var totalXP: Int { completion.xp + (completion.bonus ? XP.dailyGoal : 0) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: Space.xl) {
                    ZStack {
                        Circle()
                            .fill(SayColor.light)
                            .frame(width: 132, height: 132)
                            .scaleEffect(appear ? 1 : 0.6)
                        Image(systemName: "checkmark")
                            .font(.system(size: 52, weight: .heavy))
                            .foregroundStyle(SayColor.primary)
                            .scaleEffect(appear ? 1 : 0.2)
                    }
                    .padding(.top, Space.xxl)

                    VStack(spacing: Space.s) {
                        Text("학습 완료!")
                            .font(SayFont.display)
                            .foregroundStyle(SayColor.text)
                        Text(title)
                            .font(SayFont.body)
                            .foregroundStyle(SayColor.sub)
                    }

                    HStack(spacing: Space.m) {
                        stat(icon: "bolt.fill", value: "+\(shownXP)", label: "XP", tint: SayColor.primary)
                        stat(icon: "scope", value: "\(completion.accuracy)%", label: "정답률", tint: SayColor.success)
                        stat(icon: "clock.fill", value: timeText, label: "시간", tint: SayColor.sub)
                    }
                    .opacity(appear ? 1 : 0)
                    .offset(y: appear ? 0 : 12)

                    // 오늘의 목표와 연속 학습
                    VStack(alignment: .leading, spacing: Space.m) {
                        HStack {
                            Text("오늘의 목표")
                                .font(SayFont.bodyBold)
                                .foregroundStyle(SayColor.text)
                            Spacer()
                            Text("\(min(store.xpToday, store.goalXP)) / \(store.goalXP) XP")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(SayColor.primary)
                        }
                        SayProgressBar(value: appear ? store.goalProgress : 0, height: 8)
                        HStack(spacing: Space.l) {
                            Label("\(store.streak)일 연속 학습", systemImage: "flame.fill")
                                .foregroundStyle(SayColor.warning)
                            if completion.bonus {
                                Label("목표 달성 +\(XP.dailyGoal) XP", systemImage: "target")
                                    .foregroundStyle(SayColor.primary)
                            }
                        }
                        .font(SayFont.caption)
                    }
                    .padding(Space.l)
                    .background(SayColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                    .opacity(appear ? 1 : 0)
                }
                .pagePadding()
                .padding(.bottom, Space.l)
            }

            VStack(spacing: Space.s) {
                if canReviewWrong {
                    Button("틀린 문제 \(completion.wrongCount)개 바로 복습") { reviewWrong() }
                        .buttonStyle(SecondaryButtonStyle())
                }
                if let again {
                    Button("한 세트 더 풀기") { again() }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("그만하기") { done() }
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.sub)
                        .frame(height: 40)
                } else if let nextLesson {
                    Button("다음 학습 · \(nextLesson.title)") { openNext(nextLesson) }
                        .buttonStyle(PrimaryButtonStyle())
                    Button("홈으로") { done() }
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.sub)
                        .frame(height: 40)
                } else {
                    Button("완료") { done() }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
            .pagePadding()
            .padding(.bottom, Space.s)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.65)) { appear = true }
            countUp()
        }
    }

    /// 획득 XP 가 0 부터 차오르듯 올라간다.
    private func countUp() {
        let target = totalXP
        let steps = 24
        for step in 1...steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25 + Double(step) * 0.03) {
                shownXP = target * step / steps
            }
        }
    }

    private var timeText: String {
        let m = completion.seconds / 60
        let s = completion.seconds % 60
        return m > 0 ? "\(m)분 \(s)초" : "\(s)초"
    }

    private func stat(icon: String, value: String, label: String, tint: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(SayColor.text)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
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
