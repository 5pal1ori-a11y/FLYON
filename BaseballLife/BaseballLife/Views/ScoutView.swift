import SwiftUI

struct ScoutView: View {
    @Environment(GameStore.self) private var store
    @State private var confirm: Player? = nil
    @State private var message: String? = nil
    @State private var showRates = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScreenHeader(title: "스카우트", subtitle: "고교 1학년 유망주를 찾아 키워 보세요")

                Card {
                    HStack(spacing: 12) {
                        Image(systemName: "binoculars.fill").font(.system(size: 22)).foregroundStyle(Theme.gold).frame(width: 40)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("선수단 \(store.state.players.count)/\(GameData.maxRoster)명").font(Theme.body(15, .heavy))
                            Text("영입한 선수는 고1부터 은퇴까지 직접 키웁니다. 잠재력이 높을수록 더 빨리, 더 높이 성장해요.")
                                .font(Theme.body(12)).foregroundStyle(Theme.sub)
                        }
                    }
                }

                ForEach(store.state.prospects) { p in
                    prospectCard(p)
                }

                Button {
                    if store.refreshProspects() {
                        message = nil
                    } else {
                        message = "스타가 부족해요. (필요: \(GameData.scoutRefreshCost))"
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text("다른 유망주 찾기")
                        StarCost(amount: GameData.scoutRefreshCost, size: 13).foregroundStyle(Theme.gold)
                    }
                }
                .buttonStyle(SecondaryButtonStyle())

                if let message {
                    Text(message).font(Theme.body(13, .bold)).foregroundStyle(Theme.bad)
                }

                DisclosureGroup(isExpanded: $showRates) {
                    VStack(spacing: 6) {
                        ForEach(GameData.potentialRates, id: \.0) { item in
                            HStack {
                                GradeBadge(grade: item.0, size: 22)
                                Text("잠재력 \(item.0.label)").font(Theme.body(13))
                                Spacer()
                                Text("\(item.1)%").font(Theme.body(13, .bold)).monospacedDigit()
                            }
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text("유망주 잠재력 확률").font(Theme.body(13, .bold)).foregroundStyle(.white)
                }
                .tint(Theme.sub)
                .padding(14)
                .panel(14)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .alert("이 선수를 영입할까요?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button("영입하고 야구 인생 시작") {
                if let p = confirm, let id = store.recruit(p.id) {
                    store.activeCareer = PlayerRef(id: id)
                }
                confirm = nil
            }
            Button("취소", role: .cancel) { confirm = nil }
        } message: {
            Text(confirm.map { "\($0.club) 1학년 \($0.name) (\($0.position.label))" } ?? "")
        }
    }

    private func prospectCard(_ p: Player) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                    Image(systemName: p.position.icon).font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.9))
                }
                .frame(width: 54, height: 54)

                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(Theme.body(18, .heavy))
                    Text("\(p.club) 1학년 · \(p.position.label)").font(Theme.body(12)).foregroundStyle(Theme.sub)
                }
                Spacer()
                VStack(spacing: 2) {
                    GradeBadge(grade: p.potential, size: 36)
                    Text("잠재력").font(Theme.body(10)).foregroundStyle(Theme.sub)
                }
            }
            MiniSkills(player: p)
            HStack {
                Text("현재 OVR \(p.overall)").font(Theme.body(13, .bold)).monospacedDigit()
                Spacer()
                Button {
                    if store.rosterFull {
                        message = "선수단이 가득 찼어요. 은퇴한 선수가 생기면 자리가 납니다."
                    } else {
                        confirm = p
                    }
                } label: {
                    Text("영입하기")
                        .font(Theme.body(14, .heavy))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .background(Theme.gold, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .panel(18)
    }
}
