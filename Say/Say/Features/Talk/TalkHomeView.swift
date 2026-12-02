import SwiftUI

// AI 회화 탭: 상황을 고르면 바로 대화가 시작된다.

struct TalkHomeView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var router: Router

    private let columns = [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible(), spacing: Space.m)]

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
                    Text("상황을 고르면 AI가 먼저 말을 걸어요.")
                        .font(SayFont.body)
                        .foregroundStyle(SayColor.sub)
                }

                HStack(spacing: Space.s) {
                    StatPill(icon: "bubble.left.and.bubble.right.fill", text: "대화 \(store.data.talkCount)회")
                    StatPill(icon: "clock.fill", text: "\(store.data.talkSeconds / 60)분")
                    StatPill(icon: "chart.bar.fill", text: "Level \(store.currentLevel)")
                }

                if !TutorAPI.isConfigured {
                    Label("AI 회화 서버가 아직 연결되지 않았어요.", systemImage: "exclamationmark.triangle.fill")
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.danger)
                }

                LazyVGrid(columns: columns, spacing: Space.m) {
                    ForEach(ordered) { scenario in
                        Button {
                            router.session = .talk(scenario, mission: nil)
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

                Text("대화 난이도는 지금 학습 레벨에 맞춰져요. 3번 이상 주고받으면 \(XP.talk) XP를 받아요. 말한 내용은 답을 만드는 데만 쓰고 저장하지 않아요.")
                    .font(SayFont.small)
                    .foregroundStyle(SayColor.sub)
                    .lineSpacing(3)
            }
            .pagePadding()
            .padding(.top, Space.s)
            .padding(.bottom, Space.xxl)
        }
        .background(SayColor.background)
        .statusBarCover()
    }
}
