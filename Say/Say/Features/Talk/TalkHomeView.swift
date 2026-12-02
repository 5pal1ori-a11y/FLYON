import SwiftUI

// AI 회화 탭: 상황별 회화, 자유 회화, 역할극, 발음 연습 네 가지 모드.

private enum TalkMode: String, CaseIterable, Identifiable {
    case situation = "상황별"
    case free = "자유 회화"
    case role = "역할극"
    case pronunciation = "발음"

    var id: String { rawValue }
}

struct TalkHomeView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router

    @State private var mode: TalkMode = .situation
    @State private var topic = ""
    @FocusState private var topicFocused: Bool

    private let columns = [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible(), spacing: Space.m)]
    private let topicIdeas = ["영화", "음악", "여행", "음식", "학교생활", "운동", "게임", "주말 계획", "반려동물", "꿈과 진로"]

    /// 온보딩에서 고른 관심 주제를 앞에 둔다.
    private var ordered: [Scenario] {
        let preferred = Scenario.all.filter { store.data.topics.contains($0.id) }
        let rest = Scenario.all.filter { !store.data.topics.contains($0.id) }
        return preferred + rest
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AI 회화")
                        .font(SayFont.display)
                        .foregroundStyle(SayColor.text)
                    Text("대화 \(store.data.talkCount)회 · \(store.data.talkSeconds / 60)분 · Level \(store.currentLevel)")
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.sub)
                }

                modePicker

                if !TutorAPI.isConfigured, mode != .pronunciation {
                    Label("AI 회화 서버가 아직 연결되지 않았어요.", systemImage: "exclamationmark.triangle.fill")
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.danger)
                }

                switch mode {
                case .situation: situations
                case .free: freeTalk
                case .role: rolePlay
                case .pronunciation: pronunciation
                }
            }
            .pagePadding()
            .padding(.top, Space.s)
            .padding(.bottom, Space.xxl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(SayColor.background)
        .statusBarCover()
        .onAppear {
            if DebugShot.screen == "talk-free" { mode = .free }
            if DebugShot.screen == "talk-role" { mode = .role }
        }
    }

    private var modePicker: some View {
        HStack(spacing: 4) {
            ForEach(TalkMode.allCases) { item in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { mode = item }
                    topicFocused = false
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 14, weight: mode == item ? .bold : .medium))
                        .foregroundStyle(mode == item ? Color.white : SayColor.sub)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(mode == item ? SayColor.primary : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(4)
        .background(SayColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
    }

    // MARK: - 상황별 회화

    private var situations: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            LazyVGrid(columns: columns, spacing: Space.m) {
                ForEach(ordered) { scenario in
                    Button {
                        router.startTalk(scenario)
                    } label: {
                        VStack(alignment: .leading, spacing: Space.m) {
                            Image(systemName: scenario.icon)
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(SayColor.primary)
                                .frame(width: 46, height: 46)
                                .background(SayColor.light)
                                .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(scenario.title)
                                    .font(SayFont.bodyBold)
                                    .foregroundStyle(SayColor.text)
                                Text(scenario.subtitle)
                                    .font(SayFont.small)
                                    .foregroundStyle(SayColor.sub)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                            }
                        }
                        .padding(Space.l)
                        .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
                                .stroke(SayColor.line, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            footnote("상황을 고르면 AI가 먼저 말을 걸어요. 3번 이상 주고받으면 \(XP.talk) XP를 받아요.")
        }
    }

    // MARK: - 자유 회화

    private var freeTalk: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("어떤 이야기를 해 볼까요?")
                .font(SayFont.heading)
                .foregroundStyle(SayColor.text)
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(topicIdeas, id: \.self) { idea in
                    Button {
                        topic = idea
                        topicFocused = false
                    } label: {
                        Text(idea)
                            .font(SayFont.bodyBold)
                            .foregroundStyle(topic == idea ? Color.white : SayColor.text)
                            .padding(.horizontal, 14)
                            .frame(height: 42)
                            .background(topic == idea ? SayColor.primary : SayColor.surface)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            TextField("직접 입력 (예: 좋아하는 가수)", text: $topic)
                .font(SayFont.body)
                .focused($topicFocused)
                .submitLabel(.done)
                .padding(.horizontal, Space.l)
                .frame(height: 52)
                .background(SayColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            Button(topic.trimmingCharacters(in: .whitespaces).isEmpty ? "주제 없이 시작 · AI가 먼저 질문해요" : "이 주제로 대화 시작") {
                topicFocused = false
                router.startTalk(Scenario.free, topic: String(topic.trimmingCharacters(in: .whitespaces).prefix(40)))
            }
            .buttonStyle(PrimaryButtonStyle())
            footnote("주제는 AI에게 그대로 전달돼요. 이름, 학교, 연락처 같은 개인정보는 넣지 말아 주세요.")
        }
    }

    // MARK: - 역할극

    private var rolePlay: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("내가 직원이 되어 볼까요?")
                .font(SayFont.heading)
                .foregroundStyle(SayColor.text)
                .padding(.bottom, Space.xs)
            ForEach(Scenario.all.filter { Scenario.swappable[$0.id] != nil }) { scenario in
                let roles = Scenario.swappable[scenario.id] ?? ("", "")
                Button {
                    router.startTalk(scenario, swap: true)
                } label: {
                    HStack(spacing: Space.m) {
                        Image(systemName: scenario.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(SayColor.primary)
                            .frame(width: 46, height: 46)
                            .background(SayColor.light)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(scenario.title)
                                .font(SayFont.bodyBold)
                                .foregroundStyle(SayColor.text)
                            Text("나: \(roles.0) · AI: \(roles.1)")
                                .font(SayFont.caption)
                                .foregroundStyle(SayColor.sub)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(SayColor.locked)
                    }
                    .padding(.vertical, Space.s)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                Divider().overlay(SayColor.line)
            }
            footnote("AI가 손님이나 지원자가 되어 말을 걸어요. 힌트 버튼을 누르면 직원 입장에서 쓸 표현을 추천해 줘요.")
                .padding(.top, Space.s)
        }
    }

    // MARK: - 발음 연습

    private var pronunciation: some View {
        let scores = store.data.pronunciation ?? []
        let weak = store.data.reviewItems.filter { $0.kind == .pronunciation }.count
        return VStack(alignment: .leading, spacing: Space.l) {
            Text("문장을 듣고 따라 말해 보세요")
                .font(SayFont.heading)
                .foregroundStyle(SayColor.text)
            HStack(spacing: Space.s) {
                StatPill(icon: "mic.fill", text: "연습 \(scores.count)문장")
                if !scores.isEmpty {
                    StatPill(icon: "scope", text: "평균 \(scores.reduce(0, +) / scores.count)점", tint: SayColor.success)
                }
                if weak > 0 {
                    StatPill(icon: "exclamationmark.circle.fill", text: "약한 문장 \(weak)개", tint: SayColor.warning)
                }
            }
            Button("발음 연습 시작") {
                router.session = .pronunciation
            }
            .buttonStyle(PrimaryButtonStyle())
            footnote("말한 문장을 글자로 인식해서, 목표 문장의 단어를 얼마나 알아들을 수 있게 말했는지 단어별로 표시해요. 소리의 억양이나 강세까지 분석하지는 않아요.")
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(SayFont.small)
            .foregroundStyle(SayColor.sub)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}
