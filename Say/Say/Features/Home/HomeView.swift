import SwiftUI

// 홈: 오늘 할 일 하나를 크게 보여 주고, 그 아래에 바로 시작할 수 있는 연습을 모았다.
// 순서 — 인사 · 오늘의 목표(이어서 학습) · 이번 주 · 바로 연습 · 오늘의 표현 · 리그 · 최근 기록

struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @StateObject private var speaker = Speaker()
    @State private var showLeague = false

    private let dayLabels = ["월", "화", "수", "목", "금", "토", "일"]
    private let columns = [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible(), spacing: Space.m)]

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
                goalCard
                weekStrip
                quickActions
                expressionCard
                leagueCard
                recentSection
            }
            .pagePadding()
            .padding(.top, Space.s)
            .padding(.bottom, Space.xxl)
        }
        .background(SayColor.background)
        .statusBarCover()
        .onDisappear { speaker.stop() }
        .sheet(isPresented: $showLeague) {
            LeagueView().environmentObject(store)
        }
    }

    // MARK: - 상단 · 인사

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
            Text(store.studiedToday ? "좋아요, 오늘도 말했어요!" : "\(store.data.nickname)님,\n오늘도 영어로 말해볼까요?")
                .font(SayFont.title)
                .foregroundStyle(SayColor.text)
                .fixedSize(horizontal: false, vertical: true)
            Text("Level \(store.currentLevel) · \(Course.shared.level(store.currentLevel)?.name ?? "")")
                .font(SayFont.caption)
                .foregroundStyle(SayColor.sub)
        }
    }

    // MARK: - 오늘의 목표

    private var goalCard: some View {
        let remaining = max(0, store.goalXP - store.xpToday)
        let steps = Int((Double(remaining) / Double(XP.lesson)).rounded(.up))
        return VStack(spacing: Space.l) {
            HStack(spacing: Space.l) {
                // 목표 진행률 링
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.25), lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: CGFloat(store.goalProgress))
                        .stroke(Color.white, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.5), value: store.goalProgress)
                    VStack(spacing: 0) {
                        Text("\(Int(store.goalProgress * 100))")
                            .font(.system(size: 24, weight: .heavy))
                        Text("%")
                            .font(.system(size: 11, weight: .bold))
                            .opacity(0.8)
                    }
                    .foregroundStyle(Color.white)
                }
                .frame(width: 84, height: 84)
                .accessibilityLabel("오늘 목표 \(Int(store.goalProgress * 100))퍼센트")

                VStack(alignment: .leading, spacing: 6) {
                    Text("오늘의 목표")
                        .font(SayFont.caption)
                        .foregroundStyle(Color.white.opacity(0.8))
                    Text("\(min(store.xpToday, store.goalXP)) / \(store.goalXP) XP")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color.white)
                    Text(store.goalReached ? "목표 달성! 더 해도 좋아요" : "레슨 \(steps)개면 달성해요")
                        .font(SayFont.caption)
                        .foregroundStyle(Color.white.opacity(0.9))
                }
                Spacer(minLength: 0)
            }

            if let lesson = store.nextLesson {
                Button {
                    router.start(lesson)
                } label: {
                    HStack(spacing: Space.m) {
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
                Text("모든 레슨을 완료했어요. 무한 연습과 AI 회화로 이어 가요.")
                    .font(SayFont.bodyBold)
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(Space.page)
        .background(SayColor.primary)
        .clipShape(RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
    }

    // MARK: - 이번 주

    private var weekStrip: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "이번 주", trailing: "\(min(store.weeklyXP, store.weeklyGoalXP)) / \(store.weeklyGoalXP) XP")
            HStack(spacing: 6) {
                ForEach(Array(store.weekDates.enumerated()), id: \.offset) { index, date in
                    let done = store.xp(on: date) > 0
                    let isToday = store.key(date) == store.todayKey
                    VStack(spacing: 6) {
                        Image(systemName: done ? "checkmark" : "circle.fill")
                            .font(.system(size: done ? 13 : 5, weight: .bold))
                            .foregroundStyle(done ? Color.white : SayColor.locked)
                            .frame(width: 36, height: 36)
                            .background(done ? SayColor.primary : SayColor.surface)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(isToday && !done ? SayColor.primary : Color.clear, lineWidth: 1.5))
                        Text(dayLabels[index % 7])
                            .font(.system(size: 12, weight: isToday ? .bold : .medium))
                            .foregroundStyle(isToday ? SayColor.primary : SayColor.sub)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            SayProgressBar(value: store.weeklyGoalProgress, height: 6)
        }
    }

    // MARK: - 바로 연습

    private var quickActions: some View {
        let weak = store.prioritizedReview
        return VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "바로 연습")
            LazyVGrid(columns: columns, spacing: Space.m) {
                actionTile(
                    icon: todayScenario.icon,
                    title: "오늘의 회화",
                    detail: store.talkedToday ? "\(todayScenario.title) · 완료" : "\(todayScenario.title) · +\(XP.talk) XP",
                    done: store.talkedToday
                ) {
                    router.startTalk(todayScenario)
                }
                actionTile(icon: "infinity", title: "무한 연습", detail: "10문제씩 끝없이", done: false) {
                    router.session = .practice
                }
                actionTile(icon: "mic.fill", title: "발음 연습", detail: "듣고 따라 말하기", done: false) {
                    router.session = .pronunciation
                }
                actionTile(
                    icon: "arrow.triangle.2.circlepath",
                    title: "약점 복습",
                    detail: weak.isEmpty ? "복습할 표현 없음" : "약한 표현 \(min(weak.count, 8))개",
                    done: false
                ) {
                    if weak.isEmpty { router.tab = 3 } else { router.session = .review(Array(weak.prefix(8))) }
                }
            }
            if let insight = store.insights.first {
                HStack(alignment: .top, spacing: Space.s) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                    Text(insight.text)
                        .font(SayFont.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(SayColor.primary)
            }
        }
    }

    private func actionTile(icon: String, title: String, detail: String, done: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(SayColor.primary)
                        .frame(width: 42, height: 42)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                    Spacer()
                    if done {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(SayColor.success)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.text)
                    Text(detail)
                        .font(SayFont.small)
                        .foregroundStyle(SayColor.sub)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SayColor.light)
            .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }

    // MARK: - 오늘의 표현 · 단어

    @ViewBuilder
    private var expressionCard: some View {
        if let phrase = todayPhrase {
            VStack(alignment: .leading, spacing: Space.m) {
                SectionTitle(title: "오늘의 표현")
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(alignment: .top, spacing: Space.m) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(phrase.en)
                                .font(SayFont.english)
                                .foregroundStyle(SayColor.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(phrase.ko)
                                .font(SayFont.body)
                                .foregroundStyle(SayColor.sub)
                        }
                        Spacer(minLength: 0)
                        CircleIconButton(icon: "speaker.wave.2.fill", size: 44, tint: .white, background: SayColor.primary) {
                            speaker.speak(phrase.en)
                        }
                        .accessibilityLabel("표현 듣기")
                    }
                    if let word = todayWord {
                        Divider().overlay(SayColor.line)
                        Button {
                            speaker.speak(word.en)
                        } label: {
                            HStack(spacing: Space.s) {
                                Text("오늘의 단어")
                                    .font(SayFont.small)
                                    .foregroundStyle(SayColor.sub)
                                Text(word.en)
                                    .font(SayFont.bodyBold)
                                    .foregroundStyle(SayColor.text)
                                Text(word.ko)
                                    .font(SayFont.body)
                                    .foregroundStyle(SayColor.primary)
                                Spacer()
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(SayColor.primary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(Space.l)
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
                        .stroke(SayColor.line, lineWidth: 1)
                )
            }
        }
    }

    // MARK: - 리그

    private var leagueCard: some View {
        Button {
            showLeague = true
        } label: {
            HStack(spacing: Space.m) {
                Image(systemName: store.league.icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(SayColor.primary)
                    .frame(width: 46, height: 46)
                    .background(SayColor.light)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("주간 리그 · \(store.league.name)")
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.text)
                    Text(store.isLoggedIn ? "이번 주 \(store.weeklyXP) XP · 순위 보기" : "계정을 만들면 순위를 겨룰 수 있어요")
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.sub)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SayColor.locked)
            }
            .padding(Space.l)
            .overlay(
                RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
                    .stroke(SayColor.line, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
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
}
