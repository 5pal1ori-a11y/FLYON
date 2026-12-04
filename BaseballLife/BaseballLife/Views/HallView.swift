import SwiftUI

struct HallView: View {
    @Environment(GameStore.self) private var store
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScreenHeader(title: "명예의 전당", subtitle: "은퇴한 선수들의 발자취")

                if store.state.legends.isEmpty {
                    Card {
                        VStack(spacing: 10) {
                            Image(systemName: "building.columns").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.sub)
                            Text("아직 은퇴한 선수가 없어요").font(Theme.body(16, .bold))
                            Text("선수가 은퇴하면 커리어 등급과 함께 이곳에 기록됩니다.")
                                .font(Theme.body(13)).foregroundStyle(Theme.sub).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    }
                } else {
                    ForEach(store.state.legends) { l in
                        legendCard(l)
                    }
                }

                guide

                Button("게임 처음부터 다시 시작", role: .destructive) { confirmReset = true }
                    .font(Theme.body(13, .bold))
                    .foregroundStyle(Theme.bad)
                    .padding(.top, 8)

                Text("이 게임에 나오는 선수·코치·구단은 모두 가상이며 실존 인물·단체와 관계가 없습니다.")
                    .font(Theme.body(11)).foregroundStyle(Theme.sub).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .alert("모든 기록을 지울까요?", isPresented: $confirmReset) {
            Button("지우고 다시 시작", role: .destructive) { store.resetAll() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("선수, 코치, 스타, 명예의 전당이 모두 사라집니다.")
        }
    }

    private func legendCard(_ l: Legend) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    GradeBadge(grade: l.careerGrade, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l.name).font(Theme.body(18, .heavy))
                        Text("\(l.position.label) · \(l.retiredAge)세 은퇴 · 프로 포함 \(l.seasons)시즌")
                            .font(Theme.body(12)).foregroundStyle(Theme.sub)
                    }
                    Spacer()
                    LeagueTag(league: l.bestLeague)
                }
                Text(l.summary).font(Theme.body(13))
                HStack(spacing: 14) {
                    Label("최고 OVR \(l.peakOverall)", systemImage: "chart.line.uptrend.xyaxis")
                    Label(Money.text(l.earnings), systemImage: "wonsign.circle")
                }
                .font(Theme.body(12, .bold)).foregroundStyle(Theme.gold)
                if l.mvp > 0 || l.allStar > 0 {
                    Text(awardText(mvp: l.mvp, allStar: l.allStar)).font(Theme.body(12, .bold))
                }
            }
        }
    }

    private var guide: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("게임 방법").font(Theme.title(16))
                guideRow("1", "스카우트에서 고1 유망주를 영입합니다.")
                guideRow("2", "매년 정해진 횟수만큼 6가지 능력치를 훈련합니다. 성공하면 오르고 실패하면 떨어져요.")
                guideRow("3", "시즌을 치르면 S~E 등급 성적표가 나오고, 성적에 따라 승격·강등됩니다.")
                guideRow("4", "고교 → 퓨처스리그 → KBO리그 → 싱글A → 더블A → 트리플A → 메이저리그에 도전하세요.")
                guideRow("5", "시즌 보상으로 받은 스타로 코치를 뽑아 장착하면 육성이 쉬워집니다.")
            }
        }
    }

    private func guideRow(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n).font(Theme.body(12, .heavy)).foregroundStyle(.black.opacity(0.8))
                .frame(width: 20, height: 20).background(Theme.gold, in: Circle())
            Text(text).font(Theme.body(13)).foregroundStyle(Color.white.opacity(0.85))
        }
    }
}
