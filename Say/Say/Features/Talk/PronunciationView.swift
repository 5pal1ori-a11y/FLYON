import SwiftUI

// 발음 연습: 문장을 듣고 따라 말하면, 인식된 글자를 목표 문장과 비교해 단어별로 표시한다.
// 음성 인식 결과를 기준으로 하는 판정이라, 억양·강세 같은 소리 자체는 분석하지 않는다.

struct PronunciationView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @StateObject private var speaker = Speaker()
    @StateObject private var recognizer = SpeechRecognizer()

    @State private var phrases: [Phrase] = []
    @State private var index = 0
    @State private var flags: [Bool] = []
    @State private var heard = ""
    @State private var note = ""
    @State private var processing = false
    @State private var scores: [Int] = []
    @State private var attempts = 0
    @State private var finished = false
    @State private var bonus = false
    @State private var startedAt = Date()

    private var current: Phrase? { index < phrases.count ? phrases[index] : nil }
    private var tokens: [String] { TextTools.tokens(current?.en ?? "") }
    private var score: Int? {
        guard !flags.isEmpty else { return nil }
        return flags.filter { $0 }.count * 100 / flags.count
    }

    var body: some View {
        ZStack {
            SayColor.background.ignoresSafeArea()
            if finished {
                summary
            } else if let phrase = current {
                VStack(spacing: 0) {
                    HStack(spacing: Space.m) {
                        CircleIconButton(icon: "xmark", size: 40) { close() }
                            .accessibilityLabel("닫기")
                        SayProgressBar(value: Double(index) / Double(max(1, phrases.count)), height: 10)
                        Text("\(index + 1)/\(phrases.count)")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(SayColor.sub)
                            .monospacedDigit()
                    }
                    .pagePadding()
                    .padding(.top, Space.s)

                    ScrollView {
                        VStack(spacing: Space.xl) {
                            Text("듣고 따라 말해 보세요")
                                .font(SayFont.title)
                                .foregroundStyle(SayColor.text)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            // 단어별 결과: 알아들은 단어는 초록, 놓친 단어는 빨강
                            FlowLayout(spacing: 8, lineSpacing: 10, centered: true) {
                                ForEach(Array(tokens.enumerated()), id: \.offset) { i, token in
                                    Text(token)
                                        .font(.system(size: 24, weight: .semibold))
                                        .foregroundStyle(color(for: i))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                        .background(background(for: i))
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, Space.l)

                            Text(phrase.ko)
                                .font(SayFont.body)
                                .foregroundStyle(SayColor.sub)
                                .multilineTextAlignment(.center)

                            HStack(spacing: Space.m) {
                                CircleIconButton(icon: "speaker.wave.2.fill", size: 48, tint: SayColor.primary, background: SayColor.light) {
                                    speaker.speak(phrase.en)
                                }
                                .accessibilityLabel("듣기")
                                CircleIconButton(icon: "tortoise.fill", size: 48, tint: SayColor.primary, background: SayColor.light) {
                                    speaker.speak(phrase.en, slow: true)
                                }
                                .accessibilityLabel("천천히 듣기")
                            }

                            if let score {
                                VStack(spacing: 6) {
                                    Text("\(score)점")
                                        .font(.system(size: 34, weight: .heavy))
                                        .foregroundStyle(score >= 80 ? SayColor.success : score >= 50 ? SayColor.warning : SayColor.danger)
                                    Text(feedback(score))
                                        .font(SayFont.caption)
                                        .foregroundStyle(SayColor.sub)
                                        .multilineTextAlignment(.center)
                                }
                            }

                            let live = recognizer.isRecording ? recognizer.transcript : heard
                            if !live.isEmpty {
                                VStack(spacing: 4) {
                                    Text("인식된 문장")
                                        .font(SayFont.small)
                                        .foregroundStyle(SayColor.sub)
                                    Text(live)
                                        .font(SayFont.bodyBold)
                                        .foregroundStyle(SayColor.text)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(Space.m)
                                .frame(maxWidth: .infinity)
                                .background(SayColor.surface)
                                .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                            }
                        }
                        .pagePadding()
                        .padding(.top, Space.xl)
                    }

                    VStack(spacing: Space.s) {
                        Text(status)
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.sub)
                            .multilineTextAlignment(.center)
                        HStack {
                            Spacer()
                            MicButton(isRecording: recognizer.isRecording, level: recognizer.level, busy: processing, size: 76) {
                                toggle(phrase)
                            }
                            .disabled(processing)
                            Spacer()
                        }
                        if score == nil {
                            Button("이 문장 건너뛰기") { advance() }
                                .buttonStyle(SecondaryButtonStyle())
                                .pagePadding()
                        } else {
                            Button(index + 1 >= phrases.count ? "결과 보기" : "다음 문장") { advance() }
                                .buttonStyle(PrimaryButtonStyle())
                                .pagePadding()
                        }
                    }
                    .padding(.bottom, Space.l)
                }
            }
        }
        .onAppear(perform: prepare)
        .onDisappear {
            speaker.stop()
            recognizer.cancel()
        }
    }

    private var status: String {
        if !note.isEmpty { return note }
        if processing { return "확인하는 중이에요" }
        if recognizer.isRecording { return "듣고 있어요. 다 말했으면 버튼을 눌러 주세요." }
        return score == nil ? "버튼을 누르고 문장을 말해 보세요" : "다시 말하면 점수를 올릴 수 있어요"
    }

    private func color(for i: Int) -> Color {
        guard i < flags.count else { return SayColor.text }
        return flags[i] ? SayColor.success : SayColor.danger
    }

    private func background(for i: Int) -> Color {
        guard i < flags.count else { return Color.clear }
        return flags[i] ? SayColor.successLight : SayColor.dangerLight
    }

    private func feedback(_ score: Int) -> String {
        let missed = zip(tokens, flags).filter { !$0.1 }.map { $0.0 }
        if missed.isEmpty { return "모든 단어가 또렷하게 들렸어요." }
        return "다시 연습할 단어: " + missed.prefix(5).joined(separator: ", ")
    }

    // MARK: - 진행

    private func prepare() {
        guard phrases.isEmpty else { return }
        // 발음이 약했던 문장을 먼저, 나머지는 지금 레벨의 표현에서 고른다.
        var list = store.prioritizedReview.filter { $0.kind == .pronunciation && !$0.isWord }.prefix(4).map { Phrase(en: $0.en, ko: $0.ko) }
        let pool = Course.shared.level(store.currentLevel)?.lessons.flatMap { $0.kind == .normal ? $0.phrases : [] } ?? []
        for phrase in pool.shuffled() where list.count < 6 {
            if !list.contains(phrase) { list.append(phrase) }
        }
        phrases = Array(list)
        startedAt = Date()
        if phrases.isEmpty { router.session = nil }
        if DebugShot.screen == "pronunciation", let first = phrases.first {
            heard = first.en
            var sample = Array(repeating: true, count: TextTools.tokens(first.en).count)
            if sample.count > 1 { sample[sample.count - 1] = false }
            flags = sample
        }
    }

    private func toggle(_ phrase: Phrase) {
        if recognizer.isRecording {
            processing = true
            Task {
                let text = await recognizer.stop()
                await MainActor.run {
                    processing = false
                    heard = text
                    if text.trimmingCharacters(in: .whitespaces).isEmpty {
                        note = "소리가 들리지 않았어요. 다시 한 번 말해 주세요."
                        return
                    }
                    attempts += 1
                    flags = TextTools.matchedFlags(spoken: text, target: phrase.en)
                }
            }
            return
        }
        speaker.stop()
        note = ""
        Task {
            let allowed = await recognizer.requestPermission()
            await MainActor.run {
                guard allowed else {
                    note = "마이크와 음성 인식 권한이 필요해요. 설정 앱에서 허용해 주세요."
                    return
                }
                do {
                    try recognizer.start()
                } catch {
                    note = "지금은 음성 인식을 쓸 수 없어요."
                }
            }
        }
    }

    private func advance() {
        recognizer.cancel()
        speaker.stop()
        if let score, let phrase = current {
            scores.append(score)
            store.recordPronunciation(score)
            if score < 70 {
                store.recordMiss(phrase, kind: .pronunciation, isWord: false)
            } else {
                store.recordReviewHit(phrase)
            }
        }
        flags = []
        heard = ""
        note = ""
        if index + 1 >= phrases.count {
            finish()
        } else {
            withAnimation(.easeInOut(duration: 0.25)) { index += 1 }
        }
    }

    private func finish() {
        // 세 문장 이상 연습해야 XP 를 준다.
        if scores.count >= 3 {
            store.data.studySeconds += max(1, Int(Date().timeIntervalSince(startedAt)))
            bonus = store.addXP(XP.review)
            store.addRecent(title: "발음 연습 \(scores.count)문장", kind: "pronunciation", xp: XP.review)
        }
        withAnimation(.easeInOut(duration: 0.3)) { finished = true }
    }

    private func close() {
        if scores.isEmpty { router.session = nil } else { finish() }
    }

    // MARK: - 결과

    private var summary: some View {
        let average = scores.isEmpty ? 0 : scores.reduce(0, +) / scores.count
        return VStack(spacing: Space.xl) {
            Spacer()
            Text(scores.isEmpty ? "연습한 문장이 없어요" : "\(average)점")
                .font(.system(size: scores.isEmpty ? 24 : 56, weight: .heavy))
                .foregroundStyle(SayColor.primary)
            VStack(spacing: Space.s) {
                Text("발음 연습 완료")
                    .font(SayFont.title)
                    .foregroundStyle(SayColor.text)
                Text("\(scores.count)문장 연습 · \(scores.count >= 3 ? "+\(XP.review + (bonus ? XP.dailyGoal : 0)) XP" : "3문장 이상 연습하면 XP를 받아요")")
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
            }
            Text("점수가 낮았던 문장은 복습 탭의 '발음 연습이 필요한 문장'에 모여요.")
                .font(SayFont.caption)
                .foregroundStyle(SayColor.sub)
                .multilineTextAlignment(.center)
            Spacer()
            Button("완료") { router.session = nil }
                .buttonStyle(PrimaryButtonStyle())
        }
        .pagePadding()
        .padding(.bottom, Space.l)
    }
}
