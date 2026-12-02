import SwiftUI

// 온보딩: 브랜드 인트로 → 목적 → 수준 → 하루 학습 시간 → 관심 주제 → 간단 테스트 → 학습 계획 → 시작
// 회원가입은 없다. 닉네임만 받아 기기에 저장한다.

private struct Option: Identifiable {
    let id: String
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
}

private struct TestQuestion {
    let sentence: String
    let options: [String]
    let answer: String
}

struct OnboardingView: View {
    @EnvironmentObject private var store: AppStore

    @State private var step = 0
    @State private var goal = ""
    @State private var selfLevel = 0
    @State private var minutes = 10
    @State private var topics: Set<String> = []
    @State private var testIndex = 0
    @State private var testScore = 0
    @State private var testPicked: String? = nil
    @State private var nickname = ""
    @FocusState private var nameFocused: Bool

    private let goals: [Option] = [
        Option(id: "travel", title: "여행에서 쓰고 싶어요", icon: "airplane"),
        Option(id: "work", title: "업무와 커리어를 위해", icon: "briefcase.fill"),
        Option(id: "school", title: "학교 공부와 시험", icon: "graduationcap.fill"),
        Option(id: "daily", title: "일상 회화를 편하게", icon: "bubble.left.and.bubble.right.fill"),
        Option(id: "hobby", title: "취미와 자기 계발", icon: "sparkles"),
    ]

    private let levels: [Option] = [
        Option(id: "1", title: "완전 초보", subtitle: "인사말 정도만 알아요"),
        Option(id: "2", title: "기초 회화", subtitle: "짧은 문장은 말할 수 있어요"),
        Option(id: "3", title: "일상 회화 가능", subtitle: "천천히라면 대화할 수 있어요"),
        Option(id: "4", title: "중급", subtitle: "대부분의 상황에서 말할 수 있어요"),
        Option(id: "6", title: "고급", subtitle: "의견을 자세히 설명할 수 있어요"),
    ]

    private let minuteOptions: [Option] = [
        Option(id: "5", title: "하루 5분", subtitle: "가볍게 · 목표 30 XP"),
        Option(id: "10", title: "하루 10분", subtitle: "꾸준하게 · 목표 50 XP"),
        Option(id: "15", title: "하루 15분", subtitle: "집중해서 · 목표 80 XP"),
        Option(id: "20", title: "하루 20분", subtitle: "열심히 · 목표 120 XP"),
    ]

    private let questions: [TestQuestion] = [
        TestQuestion(sentence: "_____ name is Mina.", options: ["My", "Me", "I", "Mine"], answer: "My"),
        TestQuestion(sentence: "She _____ to school every day.", options: ["go", "goes", "going", "gone"], answer: "goes"),
        TestQuestion(sentence: "I _____ dinner when you called.", options: ["eat", "am eating", "was eating", "eaten"], answer: "was eating"),
        TestQuestion(sentence: "If I _____ more time, I would travel.", options: ["have", "had", "will have", "having"], answer: "had"),
        TestQuestion(sentence: "The meeting was put _____ until next month.", options: ["up", "out", "off", "on"], answer: "off"),
    ]

    private let lastStep = 7

    /// 테스트 결과와 스스로 고른 수준을 함께 반영한 시작 레벨
    private var startLevel: Int {
        let tested = max(1, min(5, testScore <= 1 ? 1 : testScore))
        let picked = max(1, selfLevel)
        return max(1, min(6, min(picked + 1, max(picked - 1, tested))))
    }

    private var canContinue: Bool {
        switch step {
        case 1: return !goal.isEmpty
        case 2: return selfLevel > 0
        case 4: return !topics.isEmpty
        case 5: return false
        case 7: return !nickname.trimmingCharacters(in: .whitespaces).isEmpty
        default: return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if step > 0 {
                HStack(spacing: Space.m) {
                    CircleIconButton(icon: "chevron.left", size: 40) {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            if step == 5 || step == 6 {
                                // 테스트는 처음부터 다시 푼다.
                                testIndex = 0
                                testScore = 0
                                testPicked = nil
                                step = 4
                            } else {
                                step = max(0, step - 1)
                            }
                        }
                    }
                    SayProgressBar(value: Double(step) / Double(lastStep), height: 8)
                }
                .pagePadding()
                .padding(.top, Space.s)
            }

            Group {
                switch step {
                case 0: intro
                case 1: choiceStep(title: "왜 영어를 배우고 싶으세요?", subtitle: "목적에 맞는 표현부터 추천해 드려요.", options: goals, selected: goal) { goal = $0 }
                case 2: choiceStep(title: "지금 영어 수준은 어느 정도인가요?", subtitle: "정확하지 않아도 괜찮아요. 나중에 바꿀 수 있어요.", options: levels, selected: selfLevel == 0 ? "" : String(selfLevel)) { selfLevel = Int($0) ?? 1 }
                case 3: choiceStep(title: "하루에 얼마나 공부할까요?", subtitle: "매일 이어 갈 수 있는 만큼만 골라 주세요.", options: minuteOptions, selected: String(minutes)) { minutes = Int($0) ?? 10 }
                case 4: topicStep
                case 5: testStep
                case 6: planStep
                default: nameStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if step != 5 {
                Button(step == 0 ? "시작하기" : step == lastStep ? "SAY! 시작" : "계속") {
                    advance()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canContinue)
                .pagePadding()
                .padding(.bottom, Space.l)
            }
        }
        .background(SayColor.background.ignoresSafeArea())
        .onAppear {
            // 스크린샷 모드: `onboarding-<단계>` 로 원하는 단계를 바로 연다.
            if let screen = DebugShot.screen, screen.hasPrefix("onboarding-"), let wanted = Int(screen.dropFirst(11)) {
                goal = "travel"
                selfLevel = 2
                topics = ["cafe", "travel"]
                testScore = 3
                nickname = "Mina"
                step = min(lastStep, max(0, wanted))
            }
        }
    }

    private func advance() {
        if step == lastStep {
            finish()
            return
        }
        withAnimation(.easeInOut(duration: 0.25)) { step += 1 }
    }

    private func finish() {
        store.data.goal = goal
        store.data.startLevel = startLevel
        store.data.dailyMinutes = minutes
        store.data.topics = Array(topics)
        store.data.nickname = String(nickname.trimmingCharacters(in: .whitespaces).prefix(12))
        store.data.onboarded = true
        store.save()
    }

    // MARK: - 단계

    private var intro: some View {
        VStack(spacing: Space.xl) {
            Spacer()
            Image("LogoMark")
                .resizable()
                .scaledToFit()
                .frame(width: 120, height: 120)
            VStack(spacing: Space.s) {
                Text("SAY!")
                    .font(.system(size: 44, weight: .heavy))
                    .foregroundStyle(SayColor.primary)
                Text("Speak more. Worry less.")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(SayColor.text)
            }
            Text("AI와 실제로 대화하듯 영어를 연습해요.\n틀려도 괜찮아요. 일단 말해 보는 게 시작이에요.")
                .font(SayFont.body)
                .foregroundStyle(SayColor.sub)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
            Spacer()
            Spacer()
        }
        .pagePadding()
    }

    private func header(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title)
                .font(SayFont.title)
                .foregroundStyle(SayColor.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(SayFont.body)
                .foregroundStyle(SayColor.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Space.xl)
        .padding(.bottom, Space.xl)
    }

    private func choiceStep(title: String, subtitle: String, options: [Option], selected: String, pick: @escaping (String) -> Void) -> some View {
        ScrollView {
            VStack(spacing: Space.m) {
                header(title, subtitle)
                ForEach(options) { option in
                    Button {
                        pick(option.id)
                    } label: {
                        ChoiceRow(title: option.title, subtitle: option.subtitle, icon: option.icon, state: selected == option.id ? .selected : .normal)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .pagePadding()
            .padding(.bottom, Space.xl)
        }
    }

    private var topicStep: some View {
        ScrollView {
            VStack(spacing: Space.m) {
                header("어떤 상황의 회화가 궁금하세요?", "여러 개 골라도 돼요. AI 회화 추천에 반영해요.")
                FlowLayout(spacing: 10, lineSpacing: 10) {
                    ForEach(Scenario.all) { scenario in
                        let on = topics.contains(scenario.id)
                        Button {
                            if on { topics.remove(scenario.id) } else { topics.insert(scenario.id) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: scenario.icon)
                                    .font(.system(size: 14, weight: .semibold))
                                Text(scenario.title)
                                    .font(SayFont.bodyBold)
                            }
                            .foregroundStyle(on ? Color.white : SayColor.text)
                            .padding(.horizontal, 16)
                            .frame(height: 46)
                            .background(on ? SayColor.primary : SayColor.surface)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .pagePadding()
        }
    }

    private var testStep: some View {
        let question = questions[min(testIndex, questions.count - 1)]
        return VStack(spacing: Space.m) {
            header("간단한 수준 확인 (\(testIndex + 1)/\(questions.count))", "빈칸에 알맞은 말을 골라 주세요. 모르면 건너뛰어도 돼요.")
            Text(question.sentence)
                .font(SayFont.english)
                .foregroundStyle(SayColor.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, Space.s)
            ForEach(question.options, id: \.self) { option in
                Button {
                    answerTest(option, correct: question.answer)
                } label: {
                    ChoiceRow(title: option, state: testPicked == option ? .selected : .normal)
                }
                .buttonStyle(PressStyle())
                .disabled(testPicked != nil)
            }
            Spacer()
            Button("잘 모르겠어요") {
                answerTest("", correct: question.answer)
            }
            .font(SayFont.bodyBold)
            .foregroundStyle(SayColor.sub)
            .disabled(testPicked != nil)
            .padding(.bottom, Space.xl)
        }
        .pagePadding()
    }

    private func answerTest(_ option: String, correct: String) {
        testPicked = option
        if option == correct { testScore += 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            testPicked = nil
            if testIndex + 1 < questions.count {
                withAnimation(.easeInOut(duration: 0.2)) { testIndex += 1 }
            } else {
                withAnimation(.easeInOut(duration: 0.25)) { step = 6 }
            }
        }
    }

    private var planStep: some View {
        let level = Course.shared.level(startLevel)
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                header("나에게 맞는 학습 계획이에요", "테스트 \(questions.count)문제 중 \(testScore)문제를 맞혔어요.")
                planRow(icon: "flag.fill", title: "시작 레벨", value: "Level \(startLevel) · \(level?.name ?? "")")
                planRow(icon: "target", title: "하루 목표", value: "\(minutes)분 · \(goalXPText) XP")
                planRow(icon: "book.fill", title: "첫 학습", value: level?.chapters.first?.title ?? "")
                planRow(icon: "waveform", title: "AI 회화", value: topics.isEmpty ? "일상 대화" : Scenario.find(topics.sorted().first).title + (topics.count > 1 ? " 외 \(topics.count - 1)개" : ""))
                Text("레벨은 학습 탭에서 언제든 다른 단계로 이동할 수 있어요.")
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.sub)
            }
            .pagePadding()
        }
    }

    private var goalXPText: String {
        switch minutes {
        case ..<8: return "30"
        case ..<13: return "50"
        case ..<18: return "80"
        default: return "120"
        }
    }

    private func planRow(icon: String, title: String, value: String) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(SayColor.primary)
                .frame(width: 44, height: 44)
                .background(SayColor.light)
                .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.sub)
                Text(value)
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.text)
            }
            Spacer()
        }
    }

    private var nameStep: some View {
        VStack(spacing: Space.m) {
            header("뭐라고 불러 드릴까요?", "회원가입 없이 바로 시작해요. 학습 기록은 이 기기에만 저장돼요.")
            TextField("닉네임 (12자까지)", text: $nickname)
                .font(SayFont.bodyBold)
                .foregroundStyle(SayColor.text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($nameFocused)
                .padding(.horizontal, Space.l)
                .frame(height: 56)
                .background(SayColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                .submitLabel(.done)
            Text("실명 대신 별명을 써 주세요.")
                .font(SayFont.caption)
                .foregroundStyle(SayColor.sub)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
        }
        .pagePadding()
        .onAppear { nameFocused = true }
    }
}
