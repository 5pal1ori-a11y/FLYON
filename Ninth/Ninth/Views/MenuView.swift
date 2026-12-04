import SwiftUI

struct MenuView: View {
    @Environment(GameStore.self) private var store
    @State private var route: Route? = nil

    enum Route: String, Identifiable, CaseIterable {
        case cards, hall, history, news, online, check, settings
        var id: String { rawValue }

        var title: String {
            switch self {
            case .cards: return "선수 카드"
            case .hall: return "명예의 전당 · 세대 기록"
            case .history: return "리그 역사"
            case .news: return "뉴스"
            case .online: return "온라인 리그"
            case .check: return "경기 엔진 검증"
            case .settings: return "설정 · 안내"
            }
        }

        var icon: String {
            switch self {
            case .cards: return "rectangle.stack"
            case .hall: return "building.columns"
            case .history: return "book.closed"
            case .news: return "newspaper"
            case .online: return "globe"
            case .check: return "gauge.with.dots.needle.33percent"
            case .settings: return "gearshape"
            }
        }

        var note: String {
            switch self {
            case .cards: return "다음 세대의 출발점. 스카우트로 새 카드를 찾습니다"
            case .hall: return "이전 세대와 전설들의 기록"
            case .history: return "역대 우승팀과 지난 시즌 수상자"
            case .news: return "리그와 내 커리어 소식"
            case .online: return "준비 중"
            case .check: return "밸런스 통계 · 재현 테스트"
            case .settings: return "새 게임, 이용 안내"
            }
        }
    }

    var body: some View {
        Screen(title: "메뉴", subtitle: "스카우트 포인트 \(store.save.points)") {
            ForEach(Route.allCases) { r in
                Button {
                    route = r
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: r.icon).font(.system(size: 18)).foregroundStyle(Theme.silver).frame(width: 30)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(r.title).font(.system(size: 15, weight: .semibold))
                            Text(r.note).font(.system(size: 12)).foregroundStyle(Theme.sub)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim)
                    }
                    .padding(15)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .panel()
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(item: $route) { r in
            MenuDetail(route: r)
                .environment(store)
                .preferredColorScheme(.light)
        }
    }
}

struct MenuDetail: View {
    @Environment(GameStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let route: MenuView.Route
    @State private var drawn: PlayerCard? = nil
    @State private var checkLines: [String] = []
    @State private var checking = false
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(route.title).font(.system(size: 22, weight: .bold))
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).frame(width: 32, height: 32)
                            .background(Theme.panel2, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                switch route {
                case .cards: cards
                case .hall: hall
                case .history: history
                case .news: news
                case .online: online
                case .check: check
                case .settings: settings
                }
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
        .background(Theme.bg)
        .foregroundStyle(Theme.ink)
    }

    // MARK: 카드

    @ViewBuilder
    private var cards: some View {
        Panel(title: "스카우트", trailing: "보유 포인트 \(store.save.points)") {
            Text("스카우트 포인트 \(SaveGame.drawCost)으로 선수 카드 한 장을 찾습니다. 포인트는 시즌 완주·수상·우승·기록 달성으로만 얻으며 판매하지 않습니다.")
                .font(.system(size: 12)).foregroundStyle(Theme.sub)
            HStack(spacing: 6) {
                ForEach(CardGrade.allCases.reversed(), id: \.rawValue) { g in
                    VStack(spacing: 2) {
                        Text(g.rawValue).font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(Theme.card(g))
                        Text("\(Int(g.drawRate))%").font(.system(size: 10)).foregroundStyle(Theme.sub)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
            SolidButton(title: "카드 찾기 (\(SaveGame.drawCost) 포인트)", icon: "binoculars") {
                if let c = store.drawCard() { drawn = c } else { store.say("스카우트 포인트가 부족합니다") }
            }
            if let c = drawn {
                HStack {
                    Spacer()
                    PlayerCardView(card: c, selected: true)
                    Spacer()
                }
                .padding(.top, 4)
            }
        }
        Panel(title: "보유 카드", trailing: "\(store.save.cards.count)장") {
            Text("카드는 다음 세대를 시작할 때 고릅니다. 등급은 출발 능력치와 잠재력 범위의 차이일 뿐, 낮은 등급도 크게 성장할 수 있습니다.")
                .font(.system(size: 12)).foregroundStyle(Theme.dim)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(store.save.cards) { c in PlayerCardView(card: c) }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: 명예의 전당

    @ViewBuilder
    private var hall: some View {
        Panel(title: "세대 기록") {
            if store.save.generations.isEmpty {
                Text("첫 세대의 인생이 진행 중입니다. 야구계를 완전히 떠나면 이곳에 기록이 남고, 다음 세대가 시작됩니다.")
                    .font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
            ForEach(store.save.generations.reversed()) { g in
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(g.id)세대 \(g.name)").font(.system(size: 15, weight: .bold))
                    Text("\(g.pos) · \(g.years)").font(.system(size: 12)).foregroundStyle(Theme.sub)
                    Text(g.summary).font(.system(size: 12))
                    if !g.second.isEmpty { Text(g.second).font(.system(size: 12)).foregroundStyle(Theme.accent) }
                    if !g.awards.isEmpty { Text("수상 \(g.awards.count)회").font(.system(size: 11)).foregroundStyle(Theme.gold) }
                }
                .padding(.vertical, 3)
            }
        }
        Panel(title: "명예의 전당", trailing: "\(store.save.world.hall.count)명") {
            if store.save.world.hall.isEmpty {
                Text("아직 헌액된 선수가 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
            ForEach(store.save.world.hall) { h in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(h.name).font(.system(size: 14, weight: .semibold))
                        if let g = h.generation { Chip(text: "\(g)세대", color: Theme.gold) }
                    }
                    Text("\(h.pos) · \(h.years)").font(.system(size: 11)).foregroundStyle(Theme.dim)
                    Text(h.summary).font(.system(size: 12)).foregroundStyle(Theme.sub)
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: 리그 역사

    @ViewBuilder
    private var history: some View {
        let w = store.save.world
        Panel(title: "역대 우승") {
            if w.champions.isEmpty { Text("첫 시즌이 진행 중입니다.").font(.system(size: 13)).foregroundStyle(Theme.sub) }
            ForEach(Array(w.champions.reversed())) { c in
                KeyValue(key: "\(String(c.year)) \(c.league)", value: c.team)
            }
        }
        Panel(title: "지난 시즌 수상") {
            if w.awardNotes.isEmpty { Text("시즌이 끝나면 수상자가 기록됩니다.").font(.system(size: 13)).foregroundStyle(Theme.sub) }
            ForEach(w.awardNotes, id: \.self) { a in Text(a).font(.system(size: 13)) }
        }
    }

    private var news: some View {
        Panel {
            ForEach(store.save.world.news) { n in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Chip(text: n.tag)
                        Text("\(String(n.year)) · \(n.day + 1)일차").font(.system(size: 10)).foregroundStyle(Theme.dim)
                    }
                    Text(n.title).font(.system(size: 14, weight: .semibold))
                    if !n.body.isEmpty { Text(n.body).font(.system(size: 12)).foregroundStyle(Theme.sub) }
                }
                .padding(.vertical, 3)
            }
        }
    }

    private var online: some View {
        Panel(title: "준비 중") {
            Text("온라인 리그·유저 간 경기·유저 구단·거래·랭킹은 서버가 필요한 기능이라 이번 버전에는 들어 있지 않습니다.")
                .font(.system(size: 13))
            Text("경기 엔진은 처음부터 서버에서도 그대로 돌릴 수 있게 화면과 분리해 만들었습니다. 같은 시드와 같은 작전이면 같은 결과가 나오므로, 온라인에서는 서버가 결과를 확정하고 앱은 그 결과만 보여 주는 구조로 확장합니다.")
                .font(.system(size: 12)).foregroundStyle(Theme.sub)
        }
    }

    // MARK: 엔진 검증

    @ViewBuilder
    private var check: some View {
        Panel(title: "밸런스·재현 테스트") {
            Text("가상 리그로 300경기를 돌려 타율·득점·삼진 분포를 확인하고, 같은 시드로 경기를 다시 돌려 결과가 똑같은지 검사합니다. 내 저장 데이터에는 영향을 주지 않습니다.")
                .font(.system(size: 12)).foregroundStyle(Theme.sub)
            SolidButton(title: checking ? "실행 중…" : "검증 실행", icon: "play.fill") {
                if checking { return }
                checking = true
                Task.detached(priority: .userInitiated) {
                    let rep = EngineCheck.run(games: 300, seasons: 0, careerYears: 0)
                    await MainActor.run {
                        checkLines = rep.lines + [rep.ok ? "결과: 정상" : "결과: 확인 필요"]
                        checking = false
                    }
                }
            }
            ForEach(checkLines, id: \.self) { l in Text(l).font(.system(size: 12, design: .monospaced)) }
        }
    }

    // MARK: 설정

    @ViewBuilder
    private var settings: some View {
        Panel(title: "안내") {
            Text("· 이 게임의 리그·구단·선수는 모두 가상입니다. 실제 리그·구단·선수와 관련이 없습니다.")
            Text("· 결제와 광고가 없습니다. 선수 카드는 게임 안에서 얻는 스카우트 포인트로만 얻습니다.")
            Text("· 모든 데이터는 이 기기에만 저장됩니다. 계정·네트워크 통신이 없습니다.")
            Text("· 중계와 뉴스 문장은 경기 엔진이 확정한 결과만으로 만들어집니다.")
        }
        .font(.system(size: 13))
        Panel(title: "버전") {
            KeyValue(key: "NINTH", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-")
            KeyValue(key: "경기 엔진", value: "v\(Match.engineVersion)")
            KeyValue(key: "세계 시드", value: String(store.save.world.seed, radix: 36))
        }
        Panel(title: "새 게임") {
            Text("세계와 모든 세대의 기록을 지우고 처음부터 시작합니다. 되돌릴 수 없습니다.").font(.system(size: 12)).foregroundStyle(Theme.sub)
            SolidButton(title: "모든 데이터 지우고 새로 시작", icon: "trash", filled: false) { confirmReset = true }
        }
        .confirmationDialog("정말 모든 기록을 지울까요?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("지우고 새로 시작", role: .destructive) {
                store.resetAll()
                dismiss()
            }
            Button("취소", role: .cancel) {}
        }
    }
}
