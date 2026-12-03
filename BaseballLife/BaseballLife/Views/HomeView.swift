import SwiftUI

struct HomeView: View {
    @Environment(GameStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                if store.canClaimDaily { dailyCard }
                fieldCard
                statsRow
                playersSection
                coachSummary
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
    }

    private var header: some View {
        HStack(spacing: 12) {
            TeamLogo(symbol: store.state.logoSymbol, color: store.state.logoColor, size: 54)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.state.teamName).font(Theme.title(24)).lineLimit(1).minimumScaleFactor(0.7)
                Text("고교 유망주를 빅리거로!").font(Theme.body(13)).foregroundStyle(Theme.sub)
            }
            Spacer()
            StarChip(stars: store.state.stars)
        }
    }

    private var dailyCard: some View {
        Button {
            withAnimation(.spring) { store.claimDaily() }
        } label: {
            HStack(spacing: 12) {
                Text("🎁").font(.system(size: 30))
                VStack(alignment: .leading, spacing: 2) {
                    Text("오늘의 출석 보너스").font(Theme.body(16, .heavy))
                    Text("눌러서 스타 \(GameStore.dailyStars)개 받기").font(Theme.body(12)).foregroundStyle(.black.opacity(0.6))
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold))
            }
            .foregroundStyle(.black.opacity(0.85))
            .padding(16)
            .background(LinearGradient(colors: [Theme.gold, Color(red: 1.0, green: 0.62, blue: 0.30)], startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// 야구장 그림. 베이스 위에 육성 중인 선수가 선다.
    private var fieldCard: some View {
        let players = Array(store.state.players.prefix(4))
        return ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.08, green: 0.38, blue: 0.24), Color(red: 0.05, green: 0.24, blue: 0.17)],
                                     startPoint: .top, endPoint: .bottom))
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let side = min(w, h) * 0.62
                let cx = w / 2
                let cy = h * 0.52
                ZStack {
                    Diamond().fill(Theme.dirt.opacity(0.85))
                        .frame(width: side, height: side).position(x: cx, y: cy)
                    Diamond().fill(Theme.grass)
                        .frame(width: side * 0.62, height: side * 0.62).position(x: cx, y: cy)
                    Circle().fill(Theme.dirt).frame(width: side * 0.14, height: side * 0.14).position(x: cx, y: cy)
                    // 1루, 2루, 3루
                    baseSpot(player: players.count > 1 ? players[1] : nil).position(x: cx + side / 2, y: cy)
                    baseSpot(player: players.count > 2 ? players[2] : nil).position(x: cx, y: cy - side / 2)
                    baseSpot(player: players.count > 3 ? players[3] : nil).position(x: cx - side / 2, y: cy)
                    // 홈
                    VStack(spacing: 2) {
                        if let p = players.first {
                            Text(p.name).font(Theme.body(10, .bold)).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.black.opacity(0.45), in: Capsule())
                        }
                        HomePlate().fill(.white).frame(width: 22, height: 22)
                    }
                    .position(x: cx, y: cy + side / 2 - (players.isEmpty ? 0 : 8))
                }
            }
            VStack {
                HStack {
                    Label("육성 중 \(store.state.players.count)/\(GameData.maxRoster)명", systemImage: "figure.baseball")
                        .font(Theme.body(12, .bold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color.black.opacity(0.35), in: Capsule())
                    Spacer()
                }
                Spacer()
            }
            .padding(12)
        }
        .frame(height: 230)
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func baseSpot(player: Player?) -> some View {
        VStack(spacing: 2) {
            if let p = player {
                Text(p.name).font(Theme.body(10, .bold)).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.black.opacity(0.45), in: Capsule())
            }
            Rectangle().fill(.white).frame(width: 14, height: 14).rotationEffect(.degrees(45))
        }
    }

    private var statsRow: some View {
        let best = store.state.players.map { $0.league }.max { $0.weight < $1.weight }
        return HStack(spacing: 10) {
            statTile("총 연봉", Money.text(store.totalSalary), "wonsign.circle.fill", Theme.gold)
            statTile("최고 무대", best?.short ?? "-", "flag.checkered", Color(red: 0.4, green: 0.8, blue: 1.0))
            statTile("명예의 전당", "\(store.state.legends.count)명", "trophy.fill", Color(red: 1.0, green: 0.55, blue: 0.8))
        }
    }

    private func statTile(_ title: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).foregroundStyle(color).font(.system(size: 18))
            Text(value).font(Theme.body(15, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(Theme.body(11)).foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var playersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("지금 키우는 선수").font(Theme.title(18))
            if store.state.players.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("아직 선수가 없어요").font(Theme.body(16, .bold))
                        Text("스카우트에서 고교 유망주를 영입하면 야구 인생이 시작됩니다.")
                            .font(Theme.body(13)).foregroundStyle(Theme.sub)
                        Button("스카우트하러 가기 →") { withAnimation { store.tab = .scout } }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(store.state.players) { p in
                            Button { store.activeCareer = PlayerRef(id: p.id) } label: { playerTile(p) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func playerTile(_ p: Player) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                GradeBadge(grade: p.overallGrade, size: 30)
                Spacer()
                Text("OVR \(p.overall)").font(Theme.body(13, .heavy)).monospacedDigit()
            }
            Text(p.name).font(Theme.body(17, .heavy))
            Text("\(p.position.label) · \(p.stageLabel)").font(Theme.body(12)).foregroundStyle(Theme.sub)
            LeagueTag(league: p.league)
            HStack(spacing: 4) {
                Image(systemName: p.trainingLeft > 0 ? "dumbbell.fill" : "play.circle.fill")
                Text(p.trainingLeft > 0 ? "훈련 \(p.trainingLeft)회 남음" : "시즌 시작 대기")
            }
            .font(Theme.body(11, .bold))
            .foregroundStyle(p.trainingLeft > 0 ? Theme.gold : Color(red: 0.4, green: 0.9, blue: 0.6))
        }
        .padding(14)
        .frame(width: 168, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(p.league.color.opacity(0.35), lineWidth: 1))
    }

    private var coachSummary: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("장착한 코치").font(Theme.title(16))
                    Spacer()
                    Button("코치 뽑기 →") { withAnimation { store.tab = .coach } }
                        .font(Theme.body(13, .bold)).foregroundStyle(Theme.gold)
                }
                if store.state.equipped.isEmpty {
                    Text("코치를 장착하면 훈련 성공률과 보상이 올라가요.")
                        .font(Theme.body(13)).foregroundStyle(Theme.sub)
                } else {
                    ForEach(store.state.equipped, id: \.self) { id in
                        if let c = GameData.coach(id) {
                            let level = store.state.coaches.first(where: { $0.id == id })?.level ?? 1
                            HStack(spacing: 10) {
                                Text(c.emoji).font(.system(size: 22))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(c.name) · \(c.skillName)").font(Theme.body(13, .bold))
                                    Text(c.describe(level: level)).font(Theme.body(11)).foregroundStyle(Theme.sub)
                                }
                                Spacer()
                                GradeBadge(grade: c.grade, size: 24)
                            }
                        }
                    }
                }
            }
        }
    }
}
