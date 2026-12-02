import SwiftUI

// 문제 풀이 화면. 레슨과 복습이 같은 화면을 쓴다.

enum PlayerMode {
    case lesson(Lesson)
    case review([ReviewItem])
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
    @State private var result: AnswerResult? = nil
    @State private var answered = 0
    @State private var mistakes = 0
    @State private var startedAt = Date()
    @State private var completion: Completion? = nil
    @State private var showQuit = false
    @State private var spoken = ""
    @State private var speakNote = ""
    @State private var processing = false

    private var current: Exercise? {
        index < queue.count ? queue[index] : nil
    }

    private var title: String {
        switch mode {
        case .lesson(let lesson): return lesson.title
        case .review: return "복습"
        }
    }

    var body: some View {
        ZStack {
            SayColor.background.ignoresSafeArea()
            if let completion {
                CompletionView(title: title, completion: completion, streak: store.streak) {
                    router.session = nil
                }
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
            Text("지금 나가면 이 레슨의 진행 상황은 저장되지 않아요.")
        }
    }

    // MARK: - 준비 · 진행

    private func prepare() {
        guard queue.isEmpty else { return }
        switch mode {
        case .lesson(let lesson): queue = ExerciseBuilder.lesson(lesson)
        case .review(let items): queue = ExerciseBuilder.review(items: items)
        }
        startedAt = Date()
        if let screen = DebugShot.screen, screen.hasPrefix("lesson-") {
            let wanted = String(screen.dropFirst(7))
            if wanted == "complete" {
                completion = Completion(xp: XP.lesson, bonus: true, accuracy: 92, seconds: 154)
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
        if exercise.kind == .listen || exercise.kind == .speak {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if current?.id == exercise.id, result == nil { speaker.speak(exercise.prompt) }
            }
        }
    }

    private func check(_ exercise: Exercise) {
        let correct: Bool
        switch exercise.kind {
        case .order:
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

    private func grade(_ exercise: Exercise, correct: Bool, reviewKind: ReviewKind) {
        answered += 1
        store.recordAnswer(kind: exercise.kind, correct: correct)
        if correct {
            if case .review = mode { store.recordReviewHit(exercise.source) }
        } else {
            mistakes += 1
            store.recordMiss(exercise.source, kind: reviewKind, isWord: exercise.kind == .word)
            if !exercise.isRetry {
                // 틀린 문제는 마지막에 한 번 더 나온다.
                var retry: Exercise
                switch exercise.kind {
                case .word: retry = ExerciseBuilder.word(exercise.source, pool: Course.shared.allWords)
                case .listen: retry = ExerciseBuilder.listen(exercise.source, pool: Course.shared.allPhrases)
                case .order: retry = ExerciseBuilder.order(exercise.source, pool: Course.shared.allPhrases)
                case .blank: retry = ExerciseBuilder.blank(exercise.source, words: [], pool: Course.shared.allWords)
                case .speak: retry = ExerciseBuilder.speak(exercise.source)
                }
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
        spoken = ""
        speakNote = ""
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
        switch mode {
        case .lesson(let lesson):
            bonus = store.completeLesson(lesson, seconds: seconds)
            xp = XP.lesson
        case .review:
            bonus = store.finishReview(seconds: seconds)
            xp = XP.review
        }
        withAnimation(.easeInOut(duration: 0.3)) {
            completion = Completion(xp: xp, bonus: bonus, accuracy: max(0, accuracy), seconds: seconds)
        }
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
                CircleIconButton(icon: "speaker.wave.2.fill", size: 40, tint: SayColor.primary, background: SayColor.light) {
                    speaker.speak(exercise.prompt)
                }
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
            orderContent(exercise)
        case .speak:
            speakContent(exercise)
        }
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

    private func orderContent(_ exercise: Exercise) -> some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Text(exercise.prompt)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(SayColor.text)
                .fixedSize(horizontal: false, vertical: true)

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
        if !speakNote.isEmpty { return speakNote }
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
                        speakNote = "소리가 들리지 않았어요. 다시 한 번 말해 주세요."
                        return
                    }
                    let score = TextTools.similarity(spoken: text, target: exercise.answer)
                    if score < 0.7 {
                        let missed = TextTools.missedWords(spoken: text, target: exercise.answer)
                        speakNote = missed.isEmpty ? "" : "놓친 단어: " + missed.prefix(4).joined(separator: ", ")
                    }
                    grade(exercise, correct: score >= 0.7, reviewKind: .pronunciation)
                }
            }
            return
        }
        speaker.stop()
        speakNote = ""
        spoken = ""
        Task {
            let allowed = await recognizer.requestPermission()
            await MainActor.run {
                guard allowed else {
                    speakNote = "마이크와 음성 인식 권한이 필요해요. 설정에서 허용하거나 아래에서 건너뛸 수 있어요."
                    return
                }
                do {
                    try recognizer.start()
                } catch {
                    speakNote = "지금은 음성 인식을 쓸 수 없어요. 아래에서 건너뛸 수 있어요."
                }
            }
        }
    }

    // MARK: - 하단

    @ViewBuilder
    private func bottom(_ exercise: Exercise) -> some View {
        if let result {
            FeedbackPanel(correct: result == .correct, exercise: exercise, note: exercise.kind == .speak ? speakNote : "") {
                next()
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if exercise.kind == .speak {
            Button("지금은 말하기 어려워요") {
                next()
            }
            .font(SayFont.bodyBold)
            .foregroundStyle(SayColor.sub)
            .frame(height: 54)
            .padding(.bottom, Space.s)
        } else {
            Button("확인") {
                check(exercise)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(exercise.kind == .order ? placed.isEmpty : picked == nil)
            .pagePadding()
            .padding(.bottom, Space.l)
        }
    }
}

// MARK: - 마이크 버튼 (레슨·회화 공용)

struct MicButton: View {
    let isRecording: Bool
    let level: Double
    var busy: Bool = false
    var size: CGFloat = 84
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                // 녹음 중에는 소리 크기에 따라 원이 커진다.
                Circle()
                    .fill(SayColor.primary.opacity(0.15))
                    .frame(width: size, height: size)
                    .scaleEffect(isRecording ? 1.25 + CGFloat(level) * 0.6 : 1)
                    .animation(.easeOut(duration: 0.12), value: level)
                Circle()
                    .fill(isRecording ? SayColor.danger : SayColor.primary)
                    .frame(width: size, height: size)
                if busy {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: size * 0.36, weight: .bold))
                        .foregroundStyle(Color.white)
                }
            }
            .frame(width: size * 1.9, height: size * 1.5)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(isRecording ? "녹음 끝내기" : "말하기 시작")
    }
}

// MARK: - 정답 · 오답 안내

private struct FeedbackPanel: View {
    let correct: Bool
    let exercise: Exercise
    let note: String
    let next: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 24, weight: .bold))
                Text(correct ? "정답이에요!" : exercise.kind == .speak ? "조금만 더 또렷하게!" : "아쉬워요")
                    .font(SayFont.heading)
            }
            .foregroundStyle(correct ? SayColor.success : SayColor.danger)

            VStack(alignment: .leading, spacing: 4) {
                if !correct, exercise.kind != .speak {
                    Text("정답")
                        .font(SayFont.small)
                        .foregroundStyle(SayColor.sub)
                }
                Text(exercise.kind == .word ? "\(exercise.source.en) · \(exercise.source.ko)" : exercise.source.en)
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                if exercise.kind != .word {
                    Text(exercise.source.ko)
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.sub)
                }
                if !note.isEmpty {
                    Text(note)
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.danger)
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
    let title: String
    let completion: Completion
    let streak: Int
    let done: () -> Void

    @State private var appear = false

    var body: some View {
        VStack(spacing: Space.xl) {
            Spacer()
            ZStack {
                Circle()
                    .fill(SayColor.light)
                    .frame(width: 140, height: 140)
                    .scaleEffect(appear ? 1 : 0.6)
                Image(systemName: "checkmark")
                    .font(.system(size: 56, weight: .heavy))
                    .foregroundStyle(SayColor.primary)
                    .scaleEffect(appear ? 1 : 0.2)
            }
            VStack(spacing: Space.s) {
                Text("학습 완료!")
                    .font(SayFont.display)
                    .foregroundStyle(SayColor.text)
                Text(title)
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
            }
            HStack(spacing: Space.m) {
                stat(icon: "bolt.fill", value: "+\(completion.xp + (completion.bonus ? XP.dailyGoal : 0))", label: "XP", tint: SayColor.primary)
                stat(icon: "scope", value: "\(completion.accuracy)%", label: "정확도", tint: SayColor.success)
                stat(icon: "clock.fill", value: timeText, label: "시간", tint: SayColor.sub)
            }
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 12)

            VStack(spacing: Space.s) {
                if completion.bonus {
                    Label("오늘 목표 달성! 보너스 +\(XP.dailyGoal) XP", systemImage: "target")
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.primary)
                }
                Label("\(streak)일 연속 학습 중", systemImage: "flame.fill")
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.warning)
            }
            .opacity(appear ? 1 : 0)

            Spacer()
            Button("계속하기") { done() }
                .buttonStyle(PrimaryButtonStyle())
                .pagePadding()
                .padding(.bottom, Space.l)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.65)) { appear = true }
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
            Text(label)
                .font(SayFont.small)
                .foregroundStyle(SayColor.sub)
        }
        .frame(width: 100, height: 96)
        .background(SayColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
    }
}
