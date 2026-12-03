import SwiftUI

func awardText(mvp: Int, allStar: Int) -> String {
    var parts: [String] = []
    if mvp > 0 { parts.append("MVP \(mvp)회") }
    if allStar > 0 { parts.append("올스타 \(allStar)회") }
    return parts.joined(separator: " · ")
}

private enum CareerSheet: Identifiable {
    case season(SeasonResult)
    case farewell(Legend)
    case contract(ContractOffer)

    var id: UUID {
        switch self {
        case .season(let r): return r.id
        case .farewell(let l): return l.id
        case .contract(let o): return o.id
        }
    }
}

struct CareerView: View {
    let playerID: UUID
    @Environment(GameStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var last: TrainingResult? = nil
    @State private var sheet: CareerSheet? = nil
    @State private var confirmRetire = false
    @State private var confirmSkip = false

    var body: some View {
        ZStack {
            Theme.background
            if let p = store.player(playerID) {
                content(p)
            } else {
                VStack(spacing: 14) {
                    Text("선수가 그라운드를 떠났습니다").font(Theme.body(16, .bold))
                    Button("닫기") { dismiss() }.buttonStyle(PrimaryButtonStyle()).frame(width: 160)
                }
            }
        }
        .foregroundStyle(.white)
        .onAppear {
            #if DEBUG
            if store.demoScreen == "season" || store.demoScreen == "quarter" {
                store.demoScreen = store.demoScreen == "quarter" ? "hold" : nil
                startSeason()
            } else if store.demoScreen == "sign" {
                store.demoScreen = nil
                if let o = store.player(playerID)?.pendingOffers?.first { sheet = .contract(o) }
            }
            #endif
        }
        .sensoryFeedback(.impact, trigger: last?.id)
        .sheet(item: $sheet, onDismiss: {
            if store.player(playerID) == nil { dismiss() }
        }) { s in
            Group {
                switch s {
                case .season(let r): SeasonResultView(result: r, playerID: playerID)
                case .farewell(let l): FarewellView(legend: l)
                case .contract(let o): ContractSignView(offer: o, playerID: playerID)
                }
            }
            .environment(store)
            .preferredColorScheme(.dark)
            .interactiveDismissDisabled()
        }
    }

    private func content(_ p: Player) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                Spacer()
                Text("야구 인생").font(.system(size: 16, weight: .semibold))
                Spacer()
                StarChip(stars: store.state.stars)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)

            ScrollView {
                VStack(spacing: 14) {
                    header(p)
                    ladder(p)
                    if let offers = p.pendingOffers, !offers.isEmpty {
                        negotiation(p, offers)
                    }
                    if !p.isFreeAgent {
                        training(p)
                        seasonButton(p)
                    }
                    history(p)
                    if p.league != .highSchool {
                        Button("은퇴 선언하기") { confirmRetire = true }
                            .font(Theme.body(13, .bold))
                            .foregroundStyle(Theme.bad)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .alert("정말 은퇴할까요?", isPresented: $confirmRetire) {
            Button("은퇴한다", role: .destructive) {
                if let legend = store.retire(playerID) { sheet = .farewell(legend) }
            }
            Button("조금 더 뛴다", role: .cancel) {}
        } message: {
            Text("\(p.name) 선수의 커리어가 끝나고 명예의 전당에 기록됩니다.")
        }
        .alert("남은 훈련을 건너뛸까요?", isPresented: $confirmSkip) {
            Button("건너뛰고 시즌 시작") { startSeason() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("훈련 \(p.trainingLeft)회가 남아 있어요. 쓰지 않은 훈련은 사라집니다.")
        }
    }

    private func startSeason() {
        last = nil
        if let r = store.playSeason(playerID) { sheet = .season(r) }
    }

    // MARK: 선수 카드

    private func header(_ p: Player) -> some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 2) {
                    Text("\(p.backNumber)").font(.system(size: 26, weight: .bold)).monospacedDigit()
                    Text(p.role.label).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.sub)
                }
                .frame(width: 62, height: 70)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(p.league.color.opacity(0.5), lineWidth: 1))

                VStack(alignment: .leading, spacing: 5) {
                    Text(p.name).font(.system(size: 24, weight: .bold)).tracking(-0.3)
                    Text("\(p.position.label) · \(p.stageLabel) · \(p.club)")
                        .font(.system(size: 12)).foregroundStyle(Theme.sub).lineLimit(1).minimumScaleFactor(0.8)
                    LeagueTag(league: p.league)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(p.overall)").font(.system(size: 34, weight: .bold)).monospacedDigit()
                        .contentTransition(.numericText())
                    HStack(spacing: 5) {
                        Text("종합").font(.system(size: 10)).foregroundStyle(Theme.sub)
                        GradeBadge(grade: p.overallGrade, size: 22)
                    }
                }
            }
            HStack(spacing: 0) {
                infoCell("잠재력", p.potential.label, p.potential.color)
                divider
                infoCell("연봉", Money.text(p.salary), .white)
                divider
                infoCell("계약", contractText(p), .white)
                divider
                infoCell("통산 수입", Money.text(p.careerEarnings), .white)
            }
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if p.mvp > 0 || p.allStar > 0 {
                Label(awardText(mvp: p.mvp, allStar: p.allStar), systemImage: "trophy.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.gold)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if p.strikes > 0 {
                Label("방출 경고 중 — 이번 시즌 성적이 중요합니다", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.bad)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .panel(20)
    }

    private var divider: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1, height: 26)
    }

    private func contractText(_ p: Player) -> String {
        if p.league == .highSchool { return "-" }
        if p.isFreeAgent { return "FA" }
        let y = p.contractYears ?? 2
        return y <= 1 ? "마지막 해" : "\(y)년 남음"
    }

    private func infoCell(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 13, weight: .semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.system(size: 10)).foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
    }

    // MARK: 리그 사다리

    private func ladder(_ p: Player) -> some View {
        HStack(spacing: 0) {
            ForEach(League.allCases, id: \.rawValue) { l in
                let current = l == p.league
                VStack(spacing: 5) {
                    Circle()
                        .fill(current ? l.color : Color.white.opacity(0.14))
                        .frame(width: current ? 10 : 6, height: current ? 10 : 6)
                        .frame(height: 12)
                    Text(l.short)
                        .font(.system(size: 9, weight: current ? .semibold : .regular))
                        .foregroundStyle(current ? Color.white : Theme.sub)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 10)
        .panel(14)
    }

    // MARK: 계약 협상

    private func negotiation(_ p: Player, _ offers: [ContractOffer]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(p.isFreeAgent ? "FA 계약 협상" : "영입 제안").font(Theme.title(18))
                Spacer()
                Text("\(offers.count)건").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.gold)
            }
            Text(p.isFreeAgent
                 ? "소속팀이 없습니다. 제안 중 하나에 사인해야 다음 시즌을 뛸 수 있어요."
                 : "지금 팀에 남아도 됩니다. 제안을 받아들이려면 계약서에 사인하세요.")
                .font(.system(size: 12)).foregroundStyle(Theme.sub)

            ForEach(offers) { o in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(o.club).font(.system(size: 16, weight: .semibold))
                            Text(o.note).font(.system(size: 11)).foregroundStyle(Theme.sub)
                        }
                        Spacer()
                        LeagueTag(league: o.league)
                    }
                    HStack(spacing: 0) {
                        infoCell("기간", "\(o.years)년", .white)
                        divider
                        infoCell("연봉", Money.text(o.salary), .white)
                        divider
                        infoCell("계약금", Money.text(o.bonus), .white)
                        divider
                        infoCell("총액", Money.text(o.total), Theme.gold)
                    }
                    Button {
                        sheet = .contract(o)
                    } label: {
                        Label("계약서 보기", systemImage: "signature")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(Theme.gold, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(14)
                .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if !p.isFreeAgent {
                Button("제안을 거절하고 팀에 남는다") {
                    withAnimation { store.declineOffers(playerID) }
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.sub)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
            }
        }
        .padding(16)
        .panel(20, stroke: Theme.gold.opacity(0.4))
    }

    // MARK: 훈련

    private func training(_ p: Player) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("훈련").font(Theme.title(18))
                Spacer()
                Text("남은 횟수 \(p.trainingLeft)/\(max(store.trainingPerYear, p.trainingLeft))")
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(p.trainingLeft > 0 ? Theme.gold : Theme.sub)
            }

            resultBanner(p)

            VStack(spacing: 0) {
                ForEach(Skill.allCases) { s in
                    trainingRow(p, s)
                    if s != .mental {
                        Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
                    }
                }
            }

            Text("성공하면 능력치가 오르고(대성공 \(store.greatChance)% 확률로 2배), 실패하면 1~3 떨어집니다. 능력치가 높을수록 성공률이 낮아집니다.")
                .font(.system(size: 11)).foregroundStyle(Theme.sub)
        }
        .padding(16)
        .panel(20)
    }

    private func resultBanner(_ p: Player) -> some View {
        Group {
            if let r = last {
                let name = r.skill.name(for: p.role)
                let text: String = {
                    switch r.kind {
                    case .great: return "대성공  \(name) +\(r.delta)"
                    case .success: return "성공  \(name) +\(r.delta)"
                    case .guarded: return "실패했지만 코치가 막았습니다  \(name) 변화 없음"
                    case .fail: return "실패  \(name) \(r.delta)"
                    }
                }()
                let icon: String = {
                    switch r.kind {
                    case .great: return "sparkles"
                    case .success: return "arrow.up.circle.fill"
                    case .guarded: return "shield.fill"
                    case .fail: return "arrow.down.circle.fill"
                    }
                }()
                let color: Color = {
                    switch r.kind {
                    case .great: return Theme.gold
                    case .success: return Theme.good
                    case .guarded: return Color(red: 0.55, green: 0.75, blue: 0.95)
                    case .fail: return Theme.bad
                    }
                }()
                Label(text, systemImage: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .id(r.id)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            } else {
                Text(p.trainingLeft > 0 ? "키우고 싶은 능력치를 눌러 훈련하세요" : "훈련을 모두 마쳤습니다. 시즌을 시작하세요.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func trainingRow(_ p: Player, _ s: Skill) -> some View {
        let chance = store.successChance(for: p, skill: s)
        let enabled = p.trainingLeft > 0
        return Button {
            let r = store.train(playerID, skill: s)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { last = r }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: s.icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(s.color)
                    .frame(width: 30, height: 30)
                    .background(s.color.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(s.name(for: p.role)).font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text("\(p.skill(s))").font(.system(size: 15, weight: .semibold)).monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    SkillBar(value: p.skill(s), color: s.color, height: 4)
                }
                VStack(spacing: 1) {
                    Text("\(chance)%").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    Text("성공률").font(.system(size: 9)).foregroundStyle(Theme.sub)
                }
                .frame(width: 52, height: 38)
                .background(Color.white.opacity(enabled ? 0.08 : 0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(s.color.opacity(enabled ? 0.55 : 0), lineWidth: 1))
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: 시즌

    private func seasonButton(_ p: Player) -> some View {
        VStack(spacing: 8) {
            if p.trainingLeft == 0 {
                Button("\(p.league.name) 시즌 시작") { startSeason() }
                    .buttonStyle(PrimaryButtonStyle())
            } else {
                Button("남은 훈련을 건너뛰고 시즌 시작") { confirmSkip = true }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                    .padding(.vertical, 6)
            }
        }
    }

    // MARK: 기록

    private func history(_ p: Player) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("시즌 기록").font(Theme.title(18))
            if p.history.isEmpty {
                Text("아직 치른 시즌이 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
            } else {
                ForEach(p.history.reversed()) { h in
                    HStack(alignment: .top, spacing: 12) {
                        GradeBadge(grade: h.grade, size: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text("\(h.age)세").font(.system(size: 13, weight: .semibold))
                                Text(h.league.name).font(.system(size: 11, weight: .medium)).foregroundStyle(h.league.color)
                                if h.salary > 0 {
                                    Text(Money.text(h.salary)).font(.system(size: 11)).foregroundStyle(Theme.sub)
                                }
                            }
                            Text(h.statLine).font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.8))
                            if !h.note.isEmpty {
                                Text(h.note).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.gold)
                            }
                        }
                        Spacer()
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(20)
    }
}

// MARK: - 계약서 사인

struct ContractSignView: View {
    let offer: ContractOffer
    let playerID: UUID
    @Environment(GameStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var strokes: [[CGPoint]] = []
    @State private var drawing = false
    @State private var stamped = false

    private var signed: Bool { strokes.reduce(0) { $0 + $1.count } >= 8 }

    var body: some View {
        ZStack {
            Theme.background
            VStack(spacing: 16) {
                HStack {
                    Button("닫기") { dismiss() }
                        .font(.system(size: 15)).foregroundStyle(Theme.sub)
                    Spacer()
                }
                .padding(.top, 18)

                // 계약서
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 4) {
                        Text("선수 계약서").font(.system(size: 20, weight: .bold, design: .serif))
                        Text("PLAYER CONTRACT").font(.system(size: 9, weight: .medium)).tracking(2).opacity(0.5)
                    }
                    .frame(maxWidth: .infinity)

                    Rectangle().fill(Color.black.opacity(0.15)).frame(height: 1)

                    term("구단", offer.club)
                    term("소속 리그", offer.league.name)
                    term("선수", store.player(playerID)?.name ?? "")
                    term("계약 기간", "\(offer.years)년")
                    term("연봉", Money.text(offer.salary))
                    term("계약금", Money.text(offer.bonus))
                    term("총액", Money.text(offer.total))

                    Rectangle().fill(Color.black.opacity(0.15)).frame(height: 1)

                    HStack {
                        Text("선수 서명").font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if !strokes.isEmpty && !stamped {
                            Button("다시 쓰기") { strokes = [] }
                                .font(.system(size: 12)).foregroundStyle(Color.black.opacity(0.5))
                        }
                    }
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.04))
                        if strokes.isEmpty {
                            Text("여기에 손가락으로 사인하세요").font(.system(size: 13)).foregroundStyle(Color.black.opacity(0.3))
                        }
                        Canvas { ctx, _ in
                            for stroke in strokes {
                                var path = Path()
                                if stroke.count == 1, let pt = stroke.first {
                                    path.addEllipse(in: CGRect(x: pt.x - 1.5, y: pt.y - 1.5, width: 3, height: 3))
                                } else {
                                    path.addLines(stroke)
                                }
                                ctx.stroke(path, with: .color(Color(red: 0.08, green: 0.12, blue: 0.35)),
                                           style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                            }
                        }
                        VStack {
                            Spacer()
                            Rectangle().fill(Color.black.opacity(0.25)).frame(height: 1).padding(.horizontal, 18).padding(.bottom, 22)
                        }
                        if stamped {
                            Text("계약 체결")
                                .font(.system(size: 18, weight: .heavy)).tracking(2)
                                .foregroundStyle(Color(red: 0.75, green: 0.15, blue: 0.15))
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(red: 0.75, green: 0.15, blue: 0.15), lineWidth: 2.5))
                                .rotationEffect(.degrees(-12))
                                .transition(.scale(scale: 2.2).combined(with: .opacity))
                        }
                    }
                    .frame(height: 130)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                guard !stamped else { return }
                                if drawing, !strokes.isEmpty {
                                    strokes[strokes.count - 1].append(v.location)
                                } else {
                                    strokes.append([v.location])
                                    drawing = true
                                }
                            }
                            .onEnded { _ in drawing = false }
                    )
                }
                .padding(20)
                .foregroundStyle(Color(red: 0.10, green: 0.11, blue: 0.14))
                .background(Color(red: 0.96, green: 0.95, blue: 0.91), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .shadow(color: .black.opacity(0.5), radius: 20, y: 10)

                Spacer(minLength: 0)

                Button(signed ? "계약 체결" : "서명하면 계약할 수 있습니다") { conclude() }
                    .buttonStyle(PrimaryButtonStyle(enabled: signed && !stamped))
                    .disabled(!signed || stamped)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 20)
        }
        .foregroundStyle(.white)
        .sensoryFeedback(.success, trigger: stamped)
        .onAppear {
            #if DEBUG
            if UserDefaults.standard.string(forKey: "screenshotScreen") == "sign" {
                strokes = [[CGPoint(x: 40, y: 80), CGPoint(x: 60, y: 40), CGPoint(x: 75, y: 85), CGPoint(x: 95, y: 45),
                            CGPoint(x: 115, y: 80), CGPoint(x: 150, y: 60), CGPoint(x: 190, y: 72), CGPoint(x: 240, y: 55)]]
            }
            #endif
        }
    }

    private func term(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).opacity(0.55)
            Spacer()
            Text(value).font(.system(size: 14, weight: .semibold))
        }
    }

    private func conclude() {
        guard signed, !stamped else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { stamped = true }
        Task {
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            store.sign(playerID, offerID: offer.id)
            dismiss()
        }
    }
}

// MARK: - 시즌 진행 + 결산

struct SeasonResultView: View {
    let result: SeasonResult
    let playerID: UUID
    @Environment(GameStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var quarter = 0          // 끝난 분기 수 (0...4)
    @State private var progress = 0.0       // 시즌 진행률 (0...1)
    @State private var shown = false        // 최종 등급 공개

    private var finished: Bool { quarter >= 4 || result.quarters.isEmpty }

    private var currentItems: [StatItem] {
        if quarter > 0, quarter <= result.quarters.count { return result.quarters[quarter - 1].items }
        return (result.quarters.first?.items ?? []).map { StatItem(name: $0.name, value: "-") }
    }

    var body: some View {
        ZStack {
            Theme.background
            LinearGradient(colors: [(finished ? result.grade.color : result.league.color).opacity(0.22), .clear],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 6) {
                        Text("\(result.playerName) · \(result.age)세 시즌").font(Theme.body(15, .bold)).foregroundStyle(Theme.sub)
                        LeagueTag(league: result.league)
                    }
                    .padding(.top, 28)

                    if finished {
                        Text(result.grade.label)
                            .font(.system(size: 110, weight: .bold))
                            .foregroundStyle(result.grade.color)
                            .shadow(color: result.grade.color.opacity(0.45), radius: 28)
                            .scaleEffect(shown ? 1 : 0.2)
                            .opacity(shown ? 1 : 0)
                        if !result.awards.isEmpty {
                            Label(result.awards.joined(separator: " · "), systemImage: "trophy.fill")
                                .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.gold)
                        }
                    } else {
                        progressCard
                    }

                    statsCard

                    if finished {
                        summary
                    } else {
                        Button("결과 바로 보기") { finish() }
                            .font(Theme.body(13, .bold))
                            .foregroundStyle(Theme.sub)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(.white)
        .task { await run() }
        .sensoryFeedback(.impact, trigger: quarter)
        .sensoryFeedback(.success, trigger: shown)
    }

    private func run() async {
        if result.quarters.isEmpty { finish(); return }
        for q in 1...4 {
            if quarter >= 4 { return }
            withAnimation(.linear(duration: 1.25)) { progress = Double(q) / 4.0 }
            try? await Task.sleep(nanoseconds: 1_350_000_000)
            if quarter >= 4 { return }
            #if DEBUG
            if store.demoScreen == "hold", q == 3 { return }
            #endif
            if q < 4 {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { quarter = q }
            }
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        finish()
    }

    private func finish() {
        guard !shown else { return }
        progress = 1
        quarter = 4
        withAnimation(.spring(response: 0.55, dampingFraction: 0.55).delay(0.1)) { shown = true }
    }

    // MARK: 진행률

    private var progressCard: some View {
        VStack(spacing: 12) {
            Text(quarter == 0 ? "개막 · 1분기 진행 중" : "\(quarter + 1)분기 진행 중")
                .font(.system(size: 18, weight: .semibold))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule()
                        .fill(Theme.gold)
                        .frame(width: max(8, geo.size.width * progress))
                    HStack(spacing: 0) {
                        ForEach(1..<4, id: \.self) { _ in
                            Spacer()
                            Rectangle().fill(Color.black.opacity(0.35)).frame(width: 2)
                        }
                        Spacer()
                    }
                }
            }
            .frame(height: 8)
            HStack(spacing: 0) {
                ForEach(1...4, id: \.self) { q in
                    Text("\(q)분기")
                        .font(Theme.body(11, quarter + 1 == q ? .heavy : .medium))
                        .foregroundStyle(quarter >= q ? Theme.gold : (quarter + 1 == q ? Color.white : Theme.sub))
                        .frame(maxWidth: .infinity)
                }
            }
            Text("시즌 진행률 \(Int((progress * 100).rounded()))%")
                .font(Theme.body(12, .bold)).foregroundStyle(Theme.sub).monospacedDigit()
        }
        .padding(16)
        .panel(20)
    }

    // MARK: 누적 기록

    private var statsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(finished ? "시즌 최종 기록" : (quarter == 0 ? "현재 기록" : "\(quarter)분기까지 기록"))
                    .font(Theme.title(16))
                Spacer()
                if quarter > 0, quarter <= result.quarters.count {
                    formChip(result.quarters[quarter - 1].form)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(currentItems) { item in
                    VStack(spacing: 3) {
                        Text(item.value)
                            .font(Theme.body(19, .heavy)).monospacedDigit()
                            .contentTransition(.numericText())
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(item.name).font(Theme.body(11)).foregroundStyle(Theme.sub)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            if quarter > 0 {
                HStack(spacing: 6) {
                    ForEach(result.quarters.prefix(quarter)) { q in
                        VStack(spacing: 2) {
                            Text("\(q.index)분기").font(Theme.body(10)).foregroundStyle(Theme.sub)
                            Image(systemName: q.form > 0 ? "arrow.up.right" : (q.form < 0 ? "arrow.down.right" : "arrow.right"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(q.form > 0 ? Theme.good : (q.form < 0 ? Theme.bad : Theme.sub))
                                .frame(height: 16)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
        .padding(16)
        .panel(20)
    }

    private func formChip(_ form: Int) -> some View {
        let color = form > 0 ? Theme.good : (form < 0 ? Theme.bad : Theme.sub)
        return Label(form > 0 ? "상승세" : (form < 0 ? "부진" : "무난"),
                     systemImage: form > 0 ? "arrow.up.right" : (form < 0 ? "arrow.down.right" : "arrow.right"))
            .font(Theme.body(11, .heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
    }

    // MARK: 결산

    @ViewBuilder
    private var summary: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: result.movedUp == true ? "arrow.up.circle.fill"
                          : (result.movedUp == false ? "arrow.down.circle.fill" : "equal.circle.fill"))
                        .foregroundStyle(result.movedUp == true ? Theme.good : (result.movedUp == false ? Theme.bad : Theme.sub))
                    Text(result.movement).font(Theme.body(14, .bold))
                }
                if result.signingBonus > 0 {
                    line("계약금", Money.text(result.signingBonus))
                }
                if result.retired == nil {
                    line("다음 시즌 연봉", Money.text(result.nextSalary))
                }
                line("획득 스타", "+\(result.stars)")
                if let e = result.event {
                    Label(e, systemImage: "newspaper").font(.system(size: 13)).foregroundStyle(Color.white.opacity(0.85))
                }
                if let a = result.agingNote {
                    Label(a, systemImage: "hourglass").font(.system(size: 13)).foregroundStyle(Theme.bad)
                }
            }
        }

        if let legend = result.retired {
            LegendSummary(legend: legend)
            Button("명예의 전당으로") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        } else if result.negotiation {
            Button("계약 제안 확인하기") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        } else {
            Button("다음 시즌으로") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(Theme.body(13)).foregroundStyle(Theme.sub)
            Spacer()
            Text(value).font(Theme.body(14, .heavy)).foregroundStyle(Theme.gold)
        }
    }
}

struct LegendSummary: View {
    let legend: Legend

    var body: some View {
        Card {
            VStack(spacing: 10) {
                Text("커리어 등급").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.sub)
                GradeBadge(grade: legend.careerGrade, size: 60)
                Text(legend.summary).font(.system(size: 14, weight: .semibold)).multilineTextAlignment(.center)
                Text("\(legend.seasons)시즌 · 최고 무대 \(legend.bestLeague.name) · 최고 OVR \(legend.peakOverall)")
                    .font(.system(size: 12)).foregroundStyle(Theme.sub)
                Text("통산 수입 \(Money.text(legend.earnings))").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.gold)
                if legend.mvp > 0 || legend.allStar > 0 {
                    Text(awardText(mvp: legend.mvp, allStar: legend.allStar)).font(.system(size: 13, weight: .semibold))
                }
                HStack(spacing: 4) {
                    Text("은퇴 보너스")
                    StarCost(amount: legend.careerGrade.points * 30, size: 13).foregroundStyle(Theme.gold)
                }
                .font(.system(size: 13))
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct FarewellView: View {
    let legend: Legend
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.background
            VStack(spacing: 18) {
                Image(systemName: "hands.clap.fill").font(.system(size: 40, weight: .light)).foregroundStyle(Theme.gold)
                    .padding(.top, 44)
                Text("\(legend.name) 은퇴").font(.system(size: 26, weight: .bold))
                LegendSummary(legend: legend)
                Spacer()
                Button("명예의 전당으로") { dismiss() }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
        .foregroundStyle(.white)
    }
}
