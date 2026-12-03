import SwiftUI

struct LockerRoomView: View {
    @Environment(GameStore.self) private var store
    @State private var filter = 0
    @State private var editing = false

    private var shown: [Player] {
        switch filter {
        case 1: return store.pitchers
        case 2: return store.hitters
        default: return store.state.players
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScreenHeader(title: "락커룸", subtitle: "우리 팀과 선수단")
                teamCard
                summary
                Picker("구분", selection: $filter) {
                    Text("전체 \(store.state.players.count)").tag(0)
                    Text("투수 \(store.pitchers.count)").tag(1)
                    Text("타자 \(store.hitters.count)").tag(2)
                }
                .pickerStyle(.segmented)

                if shown.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("등록된 선수가 없어요").font(Theme.body(16, .bold))
                            Text("스카우트에서 유망주를 영입해 보세요.").font(Theme.body(13)).foregroundStyle(Theme.sub)
                        }
                    }
                } else {
                    ForEach(shown) { p in
                        Button { store.activeCareer = PlayerRef(id: p.id) } label: { row(p) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $editing) {
            TeamEditView()
                .environment(store)
                .presentationDetents([.large])
                .preferredColorScheme(.dark)
        }
    }

    private var teamCard: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 10) {
                TeamLogo(symbol: store.state.logoSymbol, color: store.state.logoColor, size: 96)
                Text(store.state.teamName).font(Theme.title(26)).lineLimit(1).minimumScaleFactor(0.6)
                Text("창단 이래 \(store.state.legends.count)명의 은퇴 선수 배출")
                    .font(Theme.body(12)).foregroundStyle(Theme.sub)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)

            Button { editing = true } label: {
                Label("편집", systemImage: "pencil")
                    .font(Theme.body(12, .bold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.white.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(12)
        }
        .background(
            LinearGradient(colors: [GameData.logoColors[min(store.state.logoColor, GameData.logoColors.count - 1)].opacity(0.35), Theme.card],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.cardStroke, lineWidth: 1))
    }

    private var summary: some View {
        HStack(spacing: 10) {
            tile("선수", "\(store.state.players.count)/\(GameData.maxRoster)")
            tile("평균 OVR", "\(store.averageOverall)")
            tile("총 연봉", Money.text(store.totalSalary))
        }
    }

    private func tile(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(Theme.body(16, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(Theme.body(11)).foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func row(_ p: Player) -> some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(p.league.color.opacity(0.2))
                        Text("\(p.backNumber)").font(Theme.body(17, .heavy)).foregroundStyle(p.league.color)
                    }
                    .frame(width: 46, height: 46)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(p.name).font(Theme.body(17, .heavy))
                            Text(p.role.label).font(Theme.body(10, .bold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.white.opacity(0.12), in: Capsule())
                        }
                        Text("\(p.position.label) · \(p.stageLabel) · \(p.club)")
                            .font(Theme.body(12)).foregroundStyle(Theme.sub).lineLimit(1)
                    }
                    Spacer()
                    VStack(spacing: 2) {
                        GradeBadge(grade: p.overallGrade, size: 32)
                        Text("\(p.overall)").font(Theme.body(11, .bold)).monospacedDigit()
                    }
                }
                MiniSkills(player: p)
                HStack {
                    LeagueTag(league: p.league)
                    Spacer()
                    Text("연봉 \(Money.text(p.salary))").font(Theme.body(12, .bold)).foregroundStyle(Theme.gold)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.sub)
                }
            }
        }
    }
}

struct TeamEditView: View {
    @Environment(GameStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var symbol = 0
    @State private var color = 0

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(spacing: 20) {
                    Text("팀 꾸미기").font(Theme.title(22)).padding(.top, 24)
                    TeamLogo(symbol: symbol, color: color, size: 110)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("팀명 (최대 12자)").font(Theme.body(13, .bold)).foregroundStyle(Theme.sub)
                        TextField("팀 이름", text: $name)
                            .font(Theme.body(18, .bold))
                            .padding(14)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .submitLabel(.done)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("로고").font(Theme.body(13, .bold)).foregroundStyle(Theme.sub)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 8), spacing: 10) {
                            ForEach(GameData.logoSymbols.indices, id: \.self) { i in
                                Button { symbol = i } label: {
                                    Text(GameData.logoSymbols[i]).font(.system(size: 22))
                                        .frame(maxWidth: .infinity).frame(height: 40)
                                        .background(symbol == i ? Theme.gold.opacity(0.35) : Theme.card,
                                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("팀 컬러").font(Theme.body(13, .bold)).foregroundStyle(Theme.sub)
                        HStack(spacing: 10) {
                            ForEach(GameData.logoColors.indices, id: \.self) { i in
                                Button { color = i } label: {
                                    Circle().fill(GameData.logoColors[i])
                                        .frame(height: 34)
                                        .overlay(Circle().stroke(Color.white, lineWidth: color == i ? 3 : 0))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Button("저장") {
                        store.setTeam(name: name, symbol: symbol, color: color)
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 30)
            }
        }
        .foregroundStyle(.white)
        .onAppear {
            name = store.state.teamName
            symbol = store.state.logoSymbol
            color = store.state.logoColor
        }
    }
}
