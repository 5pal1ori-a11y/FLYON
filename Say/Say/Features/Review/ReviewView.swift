import SwiftUI

// 복습: 틀린 기록을 그대로 늘어놓지 않고, 약한 것부터 우선순위를 정해 보여 준다.

struct ReviewView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router
    @StateObject private var speaker = Speaker()

    private var weak: [ReviewItem] { store.prioritizedReview }
    private var wrongItems: [ReviewItem] { weak.filter { $0.kind == .wrong } }
    private var pronunciationItems: [ReviewItem] { weak.filter { $0.kind == .pronunciation } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                Text("복습")
                    .font(SayFont.display)
                    .foregroundStyle(SayColor.text)

                recommended

                if !store.insights.isEmpty {
                    VStack(alignment: .leading, spacing: Space.m) {
                        SectionTitle(title: "학습 분석")
                        ForEach(store.insights) { insight in
                            HStack(alignment: .top, spacing: Space.m) {
                                Image(systemName: insight.icon)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(SayColor.primary)
                                    .frame(width: 24)
                                Text(insight.text)
                                    .font(SayFont.body)
                                    .foregroundStyle(SayColor.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                itemSection(title: "자주 틀리는 표현", items: wrongItems, empty: "틀린 문제가 생기면 여기에 모여요.")
                itemSection(title: "발음 연습이 필요한 문장", items: pronunciationItems, empty: "말하기에서 놓친 문장이 여기에 모여요.")
                savedWords
                correctionSection
            }
            .pagePadding()
            .padding(.top, Space.s)
            .padding(.bottom, Space.xxl)
        }
        .background(SayColor.background)
        .statusBarCover()
        .onDisappear { speaker.stop() }
    }

    // MARK: - 오늘의 추천 복습

    private var recommended: some View {
        let count = min(weak.count, 8)
        return VStack(alignment: .leading, spacing: Space.l) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("맞춤 추천 복습")
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.primary)
                    Text(count > 0 ? "약한 표현 \(count)개를 다시 연습해요" : "지금은 복습할 표현이 없어요")
                        .font(SayFont.heading)
                        .foregroundStyle(SayColor.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(count > 0 ? "많이 틀리고 최근에 틀린 순서로 골랐어요." : "레슨을 풀다가 틀린 표현이 자동으로 모여요.")
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.sub)
                }
                Spacer()
            }
            if count > 0 {
                Button("복습 시작 · +\(XP.review) XP") {
                    router.session = .review(Array(weak.prefix(8)))
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            HStack(spacing: Space.s) {
                StatPill(icon: "checkmark.circle.fill", text: "복습 완료 \(store.data.reviewSessions)회", tint: SayColor.success)
                if !store.data.lastReviewDay.isEmpty {
                    StatPill(icon: "calendar", text: "최근 \(store.data.lastReviewDay == store.todayKey ? "오늘" : store.data.lastReviewDay)")
                }
            }
        }
        .padding(Space.page)
        .background(SayColor.light)
        .clipShape(RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
    }

    // MARK: - 목록

    private func itemSection(title: String, items: [ReviewItem], empty: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionTitle(title: title, trailing: items.isEmpty ? nil : "\(items.count)개")
            if items.isEmpty {
                Text(empty)
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
                    .padding(.top, Space.xs)
            }
            ForEach(Array(items.prefix(6))) { item in
                HStack(spacing: Space.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.en)
                            .font(SayFont.bodyBold)
                            .foregroundStyle(SayColor.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(item.ko)
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.sub)
                    }
                    Spacer(minLength: Space.s)
                    Text("\(item.misses)회")
                        .font(SayFont.small)
                        .foregroundStyle(SayColor.danger)
                    CircleIconButton(icon: "speaker.wave.2.fill", size: 36, tint: SayColor.primary, background: SayColor.light) {
                        speaker.speak(item.en)
                    }
                }
                .padding(.vertical, Space.s)
                Divider().overlay(SayColor.line)
            }
        }
    }

    private var savedWords: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionTitle(title: "저장한 단어", trailing: store.data.savedWords.isEmpty ? nil : "\(store.data.savedWords.count)개")
            if store.data.savedWords.isEmpty {
                Text("AI 회화 중 모르는 단어를 누르면 저장할 수 있어요.")
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
                    .padding(.top, Space.xs)
            }
            ForEach(store.data.savedWords) { word in
                HStack(spacing: Space.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: Space.s) {
                            Text(word.word)
                                .font(SayFont.bodyBold)
                                .foregroundStyle(SayColor.text)
                            Text(word.ko)
                                .font(SayFont.body)
                                .foregroundStyle(SayColor.primary)
                        }
                        if !word.example.isEmpty {
                            Text(word.example)
                                .font(SayFont.caption)
                                .foregroundStyle(SayColor.sub)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: Space.s)
                    CircleIconButton(icon: "speaker.wave.2.fill", size: 36, tint: SayColor.primary, background: SayColor.light) {
                        speaker.speak(word.word)
                    }
                    CircleIconButton(icon: "trash", size: 36, tint: SayColor.sub) {
                        withAnimation(.easeInOut(duration: 0.2)) { store.removeWord(word) }
                    }
                    .accessibilityLabel("단어 삭제")
                }
                .padding(.vertical, Space.s)
                Divider().overlay(SayColor.line)
            }
        }
    }

    private var correctionSection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "회화 교정 기록", trailing: store.data.corrections.isEmpty ? nil : "최근 \(min(store.data.corrections.count, 5))개")
            if store.data.corrections.isEmpty {
                Text("AI 회화에서 교정받은 문장이 여기에 모여요.")
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
            }
            ForEach(Array(store.data.corrections.prefix(5))) { record in
                CorrectionRow(record: record)
            }
        }
    }
}
