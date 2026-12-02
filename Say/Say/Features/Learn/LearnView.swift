import SwiftUI

// 학습 경로: 레벨 > 챕터 > 레슨을 길처럼 이어서 보여 준다.

struct LearnView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @State private var selected: Lesson?

    // 길이 좌우로 굽이치도록 레슨마다 가로 위치를 옮긴다.
    private let offsets: [CGFloat] = [0, 46, 72, 46, 0, -46, -72, -46]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    header
                    ForEach(Course.shared.levels) { level in
                        levelSection(level)
                    }
                }
                .padding(.bottom, Space.xxl)
            }
            .background(SayColor.background)
        .statusBarCover()
            .onAppear {
                if let next = store.nextLesson {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        withAnimation(.easeInOut(duration: 0.4)) {
                            proxy.scrollTo(next.id, anchor: .center)
                        }
                    }
                }
            }
        }
        .sheet(item: $selected) { lesson in
            LessonSheet(lesson: lesson) {
                selected = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    router.start(lesson)
                }
            }
            .environmentObject(store)
            .presentationDetents([.height(380)])
            .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        HStack {
            Text("학습")
                .font(SayFont.display)
                .foregroundStyle(SayColor.text)
            Spacer()
            StatPill(icon: "checkmark.seal.fill", text: "\(store.completedLessonCount)/\(Course.shared.allLessons.count)")
        }
        .pagePadding()
        .padding(.top, Space.s)
        .padding(.bottom, Space.l)
    }

    private func levelSection(_ level: CourseLevel) -> some View {
        let progress = store.progress(of: level)
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("LEVEL \(level.id)")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(SayColor.primary)
                        Text("\(level.name) · \(level.nameKo)")
                            .font(SayFont.heading)
                            .foregroundStyle(SayColor.text)
                    }
                    Spacer()
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(SayColor.sub)
                }
                SayProgressBar(value: progress, height: 6)
            }
            .padding(Space.l)
            .background(SayColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            .pagePadding()
            .padding(.top, Space.l)

            ForEach(level.chapters) { chapter in
                chapterSection(chapter)
            }
        }
    }

    private func chapterSection(_ chapter: Chapter) -> some View {
        let progress = store.progress(of: chapter)
        return VStack(spacing: Space.l) {
            HStack(spacing: Space.s) {
                Rectangle().fill(SayColor.line).frame(height: 1)
                Text("\(chapter.title)  \(progress.done)/\(progress.total)")
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.sub)
                    .fixedSize()
                Rectangle().fill(SayColor.line).frame(height: 1)
            }
            .pagePadding()
            .padding(.top, Space.xl)

            ForEach(Array(chapter.lessons.enumerated()), id: \.element.id) { index, lesson in
                node(lesson)
                    .offset(x: offsets[index % offsets.count])
                    .id(lesson.id)
            }
        }
    }

    private func node(_ lesson: Lesson) -> some View {
        let done = store.isCompleted(lesson)
        let unlocked = store.isUnlocked(lesson)
        let current = store.nextLesson?.id == lesson.id
        return Button {
            selected = lesson
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if current {
                        Circle()
                            .stroke(SayColor.primary.opacity(0.25), lineWidth: 6)
                            .frame(width: 84, height: 84)
                    }
                    Circle()
                        .fill(done ? SayColor.primary : unlocked ? (current ? SayColor.primary : SayColor.light) : SayColor.surface)
                        .frame(width: 68, height: 68)
                    Image(systemName: icon(lesson, done: done, unlocked: unlocked))
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(done || current ? Color.white : unlocked ? SayColor.primary : SayColor.locked)
                    if lesson.kind != .normal && !done {
                        // 보너스·미션 표시
                        Image(systemName: lesson.kind == .bonus ? "star.fill" : "sparkles")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 22, height: 22)
                            .background(unlocked ? SayColor.warning : SayColor.locked)
                            .clipShape(Circle())
                            .offset(x: 26, y: -26)
                    }
                }
                .frame(width: 90, height: 90)
                Text(lesson.title)
                    .font(.system(size: 13, weight: current ? .bold : .medium))
                    .foregroundStyle(unlocked ? SayColor.text : SayColor.sub)
                if current {
                    Text("지금 학습")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(SayColor.primary)
                        .clipShape(Capsule())
                }
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(lesson.title), \(done ? "완료" : unlocked ? "학습 가능" : "잠김")")
    }

    private func icon(_ lesson: Lesson, done: Bool, unlocked: Bool) -> String {
        if done { return "checkmark" }
        if !unlocked { return "lock.fill" }
        switch lesson.kind {
        case .normal: return "book.fill"
        case .bonus: return "arrow.triangle.2.circlepath"
        case .mission: return "mic.fill"
        }
    }
}

/// 레슨을 누르면 뜨는 안내. 잠긴 레슨은 이유를 알려 준다.
private struct LessonSheet: View {
    @EnvironmentObject private var store: AppStore
    let lesson: Lesson
    let start: () -> Void

    var body: some View {
        let unlocked = store.isUnlocked(lesson)
        let done = store.isCompleted(lesson)
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Level \(lesson.level) · \(lesson.chapterTitle)")
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.primary)
                Text(lesson.title)
                    .font(SayFont.title)
                    .foregroundStyle(SayColor.text)
            }
            HStack(spacing: Space.s) {
                StatPill(icon: "square.stack.3d.up.fill", text: lesson.kindLabel)
                StatPill(icon: "bolt.fill", text: "+\(lesson.kind == .mission ? XP.talk : XP.lesson) XP")
                if done { StatPill(icon: "checkmark", text: "완료", tint: SayColor.success) }
            }
            if !lesson.goal.isEmpty {
                Label(lesson.goal, systemImage: "target")
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(detail)
                .font(SayFont.body)
                .foregroundStyle(SayColor.sub)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(unlocked ? (done ? "다시 학습하기" : "시작하기") : "앞 레슨을 먼저 완료해 주세요") {
                start()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!unlocked)
        }
        .padding(Space.page)
        .padding(.top, Space.l)
    }

    private var detail: String {
        switch lesson.kind {
        case .normal:
            return "단어 \(lesson.words.count)개 → 표현 \(lesson.phrases.count)개 듣기 → 문장 만들기 → 영어로 쓰기 → 따라 말하기 순서로 진행해요."
        case .bonus:
            return "이 챕터에서 배운 표현을 섞어서 다시 풀어 봐요."
        case .mission:
            return "\(Scenario.find(lesson.scenarioID).title) 상황에서 AI와 3번 이상 대화를 주고받으면 완료돼요."
        }
    }
}
