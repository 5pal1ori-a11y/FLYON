import SwiftUI

// 홈: 열자마자 오늘 할 일을 보여 주고, 버튼 하나로 학습을 시작한다.

struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @StateObject private var speaker = Speaker()

    private var dayIndex: Int {
        Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
    }

    /// 지금 레벨의 표현 가운데 날짜에 따라 하나를 고른다.
    private var todayPhrase: Phrase? {
        let phrases = Course.shared.level(store.currentLevel)?.lessons.flatMap { $0.kind == .normal ? $0.phrases : [] } ?? []
        guard !phrases.isEmpty else { return nil }
        return phrases[dayIndex % phrases.count]
    }

    private var todayWord: Phrase? {
        let words = Course.shared.level(store.currentLevel)?.lessons.flatMap { $0.kind == .normal ? $0.words : [] } ?? []
        guard !words.isEmpty else { return nil }
        return words[(dayIndex * 7) % words.count]
    }

    private var todayScenario: Scenario {
        let preferred = Scenario.all.filter { store.data.topics.contains($0.id) }
        let pool = preferred.isEmpty ? Scenario.all : preferred
        return pool[dayIndex % pool.count]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                topBar
                greeting
                todayGoal
                todayList
                weeklySection
                progressSection
                recentSection
            }
            .pagePadding()
            .padding(.top, Space.s)
            .padding(.bottom, Space.xxl)
        }
        .background(SayColor.background)
        .statusBarCover()
        .onDisappear { speaker.stop() }
    }

    // MARK: - 상단

    private var topBar: some View {
        HStack(spacing: Space.s) {
            BrandMark(size: 26)
            Spacer()
            StatPill(icon: "flame.fill", text: "\(store.streak)", tint: store.studiedToday ? SayColor.warning : SayColor.locked)
                .accessibilityLabel("연속 학습 \(store.streak)일")
            StatPill(icon: "bolt.fill", text: "\(store.data.totalXP)")
                .accessibilityLabel("보유 XP \(store.data.totalXP)")
            Button {
                router.tab = 4
            } label: {
                Text(String(store.data.nickname.prefix(1)).uppercased())
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 32, height: 32)
                    .background(store.avatarColor)
                    .clipShape(Circle())
            }
            .accessibilityLabel("프로필")
        }
    }

    private var greeting: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(store.studiedToday ? "좋아요, 오늘도 말했어요!" : "오늘도 영어로 말해볼까요?")
                .font(SayFont.title)
                .foregroundStyle(SayColor.text)
            Text("Level \(store.currentLevel) · \(Course.shared.level(store.currentLevel)?.name ?? "")")
                .font(SayFont.caption)
                .foregroundStyle(SayColor.sub)
        }
    }

    // MARK: - 오늘의 목표

    private var todayGoal: some View {
        let remaining = max(0, store.goalXP - store.xpToday)
        let steps = Int((Double(remaining) / Double(XP.lesson)).rounded(.up))
        return VStack(alignment: .leading, spacing: Space.l) {
            HStack(alignment: .firstTextBaseline) {
                Text("오늘의 목표")
                    .font(SayFont.bodyBold)
                    .foregroundStyle(Color.white.opacity(0.85))
                Spacer()
                Text("\(min(store.xpToday, store.goalXP)) / \(store.goalXP) XP")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.white)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.25))
                    Capsule().fill(Color.white)
                        .frame(width: max(10, geo.size.width * CGFloat(store.goalProgress)))
                        .opacity(store.goalProgress > 0 ? 1 : 0)
                }
            }
            .frame(height: 10)
            .animation(.easeOut(duration: 0.4), value: store.goalProgress)

            Text(store.goalReached ? "오늘 목표를 달성했어요. 더 해도 좋아요!" : "목표까지 \(remaining) XP · 레슨 \(steps)개면 돼요")
                .font(SayFont.caption)
                .foregroundStyle(Color.white.opacity(0.9))

            if let lesson = store.nextLesson {
                Button {
                    router.start(lesson)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.completedLessonCount == 0 ? "학습 시작" : "이어서 학습")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(SayColor.primary)
                            Text("\(lesson.chapterTitle) · \(lesson.title)")
                                .font(SayFont.caption)
                                .foregroundStyle(SayColor.sub)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 40, height: 40)
                            .background(SayColor.primary)
                            .clipShape(Circle())
                    }
                    .padding(.horizontal, Space.l)
                    .frame(height: 68)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                }
                .buttonStyle(PressStyle())
            } else {
                Text("모든 레슨을 완료했어요. AI 회화로 실력을 이어 가요.")
                    .font(SayFont.bodyBold)
                    .foregroundStyle(Color.white)
            }
        }
        .padding(Space.page)
        .background(SayColor.brandGradient)
        .clipShape(RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
    }

    // MARK: - 오늘의 학습

    private var todayList: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionTitle(title: "오늘의 학습")
                .padding(.bottom, Space.xs)

            if let phrase = todayPhrase {
                todayRow(icon: "quote.bubble.fill", label: "오늘의 핵심 표현", title: phrase.en, detail: phrase.ko, actionIcon: "speaker.wave.2.fill") {
                    speaker.speak(phrase.en)
                }
                Divider().overlay(SayColor.line)
            }
            if let word = todayWord {
                todayRow(icon: "character.book.closed.fill", label: "오늘의 단어", title: word.en, detail: word.ko, actionIcon: "speaker.wave.2.fill") {
                    speaker.speak(word.en)
                }
                Divider().overlay(SayColor.line)
            }
            todayRow(icon: todayScenario.icon, label: store.talkedToday ? "오늘의 회화 미션 · 완료" : "오늘의 회화 미션 · +\(XP.talk) XP", title: todayScenario.title, detail: "\(todayScenario.partner)와 3번 이상 주고받기", actionIcon: store.talkedToday ? "checkmark" : "chevron.right") {
                router.startTalk(todayScenario)
            }
            Divider().overlay(SayColor.line)
            recommendRow
        }
    }

    @ViewBuilder
    private var recommendRow: some View {
        let weak = store.prioritizedReview
        if !weak.isEmpty {
            todayRow(icon: "sparkles", label: "맞춤 추천", title: "약한 표현 \(min(weak.count, 8))개 복습", detail: store.insights.first?.text ?? "자주 틀린 표현부터 다시 연습해요", actionIcon: "chevron.right") {
                router.session = .review(Array(weak.prefix(8)))
            }
        } else if let insight = store.insights.first {
            todayRow(icon: "sparkles", label: "맞춤 추천", title: "맞춤 분석", detail: insight.text, actionIcon: "chevron.right") {
                router.tab = 3
            }
        } else {
            todayRow(icon: "sparkles", label: "맞춤 추천", title: "AI와 3분 대화하기", detail: "대화 기록이 쌓이면 약점을 분석해 드려요", actionIcon: "chevron.right") {
                router.tab = 2
            }
        }
    }

    private func todayRow(icon: String, label: String, title: String, detail: String, actionIcon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(SayColor.primary)
                    .frame(width: 44, height: 44)
                    .background(SayColor.light)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(SayFont.small)
                        .foregroundStyle(SayColor.sub)
                    Text(title)
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.text)
                        .multilineTextAlignment(.leading)
                    Text(detail)
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.sub)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: Space.s)
                Image(systemName: actionIcon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(actionIcon == "chevron.right" ? SayColor.locked : SayColor.primary)
                    .frame(width: 32, height: 32)
            }
            .padding(.vertical, Space.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    // MARK: - 주간 목표 · 알림

    private var weeklySection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "주간 목표", trailing: "\(min(store.weeklyXP, store.weeklyGoalXP)) / \(store.weeklyGoalXP) XP")
            SayProgressBar(value: store.weeklyGoalProgress, height: 8)
            HStack(spacing: 6) {
                ForEach(Array(store.weekDates.enumerated()), id: \.offset) { index, date in
                    let done = store.xp(on: date) > 0
                    let isToday = store.key(date) == store.todayKey
                    VStack(spacing: 4) {
                        Image(systemName: done ? "checkmark" : "circle.fill")
                            .font(.system(size: done ? 12 : 5, weight: .bold))
                            .foregroundStyle(done ? Color.white : SayColor.locked)
                            .frame(width: 30, height: 30)
                            .background(done ? SayColor.primary : SayColor.surface)
                            .clipShape(Circle())
                        Text(["월", "화", "수", "목", "금", "토", "일"][index % 7])
                            .font(.system(size: 11, weight: isToday ? .bold : .medium))
                            .foregroundStyle(isToday ? SayColor.primary : SayColor.sub)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if !store.data.reminderOn {
                Button {
                    router.tab = 4
                } label: {
                    HStack(spacing: Space.s) {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text("학습 알림을 켜면 매일 잊지 않고 이어 갈 수 있어요")
                            .font(SayFont.caption)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(SayColor.primary)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 44)
                    .background(SayColor.light)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    // MARK: - 최근 학습 기록

    @ViewBuilder
    private var recentSection: some View {
        let records = Array(store.recent.prefix(4))
        if !records.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionTitle(title: "최근 학습 기록")
                ForEach(records) { record in
                    HStack(spacing: Space.m) {
                        Image(systemName: recentIcon(record.kind))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(SayColor.primary)
                            .frame(width: 24)
                        Text(record.title)
                            .font(SayFont.body)
                            .foregroundStyle(SayColor.text)
                            .lineLimit(1)
                        Spacer(minLength: Space.s)
                        Text(record.date, format: .dateTime.month().day())
                            .font(SayFont.small)
                            .foregroundStyle(SayColor.sub)
                        Text("+\(record.xp)")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(SayColor.primary)
                            .frame(width: 34, alignment: .trailing)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    private func recentIcon(_ kind: String) -> String {
        switch kind {
        case "talk": return "waveform"
        case "review", "drill": return "arrow.triangle.2.circlepath"
        case "pronunciation": return "mic.fill"
        default: return "book.fill"
        }
    }

    // MARK: - 학습 진행

    @ViewBuilder
    private var progressSection: some View {
        if let lesson = store.nextLesson, let chapter = Course.shared.chapter(id: lesson.chapterID) {
            let progress = store.progress(of: chapter)
            VStack(alignment: .leading, spacing: Space.m) {
                SectionTitle(title: "학습 진행", trailing: "완료한 레슨 \(store.completedLessonCount)개")
                Button {
                    router.tab = 1
                } label: {
                    VStack(alignment: .leading, spacing: Space.m) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Level \(chapter.level) · \(chapter.title)")
                                    .font(SayFont.bodyBold)
                                    .foregroundStyle(SayColor.text)
                                Text("다음 레슨: \(lesson.title)")
                                    .font(SayFont.caption)
                                    .foregroundStyle(SayColor.sub)
                            }
                            Spacer()
                            Text("\(progress.done)/\(progress.total)")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(SayColor.primary)
                        }
                        SayProgressBar(value: Double(progress.done) / Double(max(1, progress.total)), height: 8)
                    }
                    .padding(Space.l)
                    .background(SayColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                }
                .buttonStyle(PressStyle())
            }
        }
    }
}
