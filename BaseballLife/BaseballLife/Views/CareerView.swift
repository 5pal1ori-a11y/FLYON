import SwiftUI

func awardText(mvp: Int, allStar: Int) -> String {
    var parts: [String] = []
    if mvp > 0 { parts.append("🏆 MVP \(mvp)회") }
    if allStar > 0 { parts.append("🌟 올스타 \(allStar)회") }
    return parts.joined(separator: " · ")
}

private enum CareerSheet: Identifiable {
    case season(SeasonResult)
    case farewell(Legend)

    var id: UUID {
        switch self {
        case .season(let r): return r.id
        case .farewell(let l): return l.id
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
                VStack(spacing: 12) {
                    Text("👋").font(.system(size: 50))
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
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                Spacer()
                Text("야구 인생").font(Theme.title(17))
                Spacer()
                StarChip(stars: store.state.stars)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)

            ScrollView {
                VStack(spacing: 14) {
                    header(p)
                    ladder(p)
                    training(p)
                    seasonButton(p)
                    history(p)
                    if p.league != .highSchool {
                        Button("은퇴 선언하기") { confirmRetire = true }
                            .font(Theme.body(13, .bold))
                            .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.55))
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 18)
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
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(colors: [p.league.color.opacity(0.7), p.league.color.opacity(0.25)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    VStack(spacing: 0) {
                        Image(systemName: p.position.icon).font(.system(size: 20, weight: .semibold))
                        Text("\(p.backNumber)").font(Theme.title(24))
                    }
                }
                .frame(width: 74, height: 84)

                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(Theme.title(24))
                    Text("\(p.position.label) · \(p.stageLabel)").font(Theme.body(13)).foregroundStyle(Theme.sub)
                    Text(p.club).font(Theme.body(13, .bold))
                    LeagueTag(league: p.league)
                }
                Spacer()
                VStack(spacing: 4) {
                    Text("\(p.overall)").font(Theme.title(34)).monospacedDigit()
                        .contentTransition(.numericText())
                    GradeBadge(grade: p.overallGrade, size: 28)
                    Text("종합").font(Theme.body(10)).foregroundStyle(Theme.sub)
                }
            }
            HStack(spacing: 8) {
                infoPill("잠재력", p.potential.label, p.potential.color)
                infoPill("연봉", Money.text(p.salary), Theme.gold)
                infoPill("통산 수입", Money.text(p.careerEarnings), Color(red: 0.5, green: 0.9, blue: 0.65))
            }
            if p.mvp > 0 || p.allStar > 0 {
                Text(awardText(mvp: p.mvp, allStar: p.allStar))
                    .font(Theme.body(12, .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if p.strikes > 0 {
                Text("⚠️ 방출 경고 중 — 이번 시즌 성적이 중요합니다")
                    .font(Theme.body(12, .bold)).foregroundStyle(Color(red: 1, green: 0.6, blue: 0.4))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(p.league.color.opacity(0.4), lineWidth: 1))
    }

    private func infoPill(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(Theme.body(13, .heavy)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(Theme.body(10)).foregroundStyle(Theme.sub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: 리그 사다리

    private func ladder(_ p: Player) -> some View {
        HStack(spacing: 0) {
            ForEach(League.allCases, id: \.rawValue) { l in
                let current = l == p.league
                VStack(spacing: 4) {
                    Circle()
                        .fill(current ? l.color : Color.white.opacity(0.15))
                        .frame(width: current ? 16 : 9, height: current ? 16 : 9)
                        .overlay(Circle().stroke(Color.white, lineWidth: current ? 2 : 0))
                        .frame(height: 18)
                    Text(l.short)
                        .font(Theme.body(9, current ? .heavy : .medium))
                        .foregroundStyle(current ? l.color : Theme.sub)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 10)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: 훈련

    private func training(_ p: Player) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("훈련").font(Theme.title(18))
                Spacer()
                Text("남은 횟수 \(p.trainingLeft)/\(max(store.trainingPerYear, p.trainingLeft))")
                    .font(Theme.body(13, .heavy))
                    .foregroundStyle(p.trainingLeft > 0 ? Theme.gold : Theme.sub)
            }

            resultBanner(p)

            ForEach(Skill.allCases) { s in
                trainingRow(p, s)
            }

            Text("성공하면 능력치가 오르고(대성공 \(store.greatChance)% 확률로 2배), 실패하면 1~3 떨어집니다. 능력치가 높을수록 성공률이 낮아져요.")
                .font(Theme.body(11)).foregroundStyle(Theme.sub)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.cardStroke, lineWidth: 1))
    }

    private func resultBanner(_ p: Player) -> some View {
        Group {
            if let r = last {
                let name = r.skill.name(for: p.role)
                let text: String = {
                    switch r.kind {
                    case .great: return "💥 대성공! \(name) +\(r.delta)"
                    case .success: return "✅ 성공! \(name) +\(r.delta)"
                    case .guarded: return "🛡️ 실패했지만 코치가 막아 줬다! \(name) 변화 없음"
                    case .fail: return "❌ 실패… \(name) \(r.delta)"
                    }
                }()
                let color: Color = {
                    switch r.kind {
                    case .great: return Theme.gold
                    case .success: return Color(red: 0.4, green: 0.9, blue: 0.6)
                    case .guarded: return Color(red: 0.5, green: 0.8, blue: 1.0)
                    case .fail: return Color(red: 1.0, green: 0.45, blue: 0.45)
                    }
                }()
                Text(text)
                    .font(Theme.body(14, .heavy))
                    .foregroundStyle(color)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .id(r.id)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            } else {
                Text(p.trainingLeft > 0 ? "키우고 싶은 능력치를 눌러 훈련하세요" : "훈련을 모두 마쳤어요. 시즌을 시작하세요!")
                    .font(Theme.body(13, .bold))
                    .foregroundStyle(Theme.sub)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func trainingRow(_ p: Player, _ s: Skill) -> some View {
        let chance = store.successChance(for: p, skill: s)
        let enabled = p.trainingLeft > 0
        return Button {
            let r = store.train(playerID, skill: s)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { last = r }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: s.icon)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(s.color)
                    .frame(width: 34, height: 34)
                    .background(s.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(s.name(for: p.role)).font(Theme.body(14, .heavy))
                        Spacer()
                        Text("\(p.skill(s))").font(Theme.body(15, .heavy)).monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    SkillBar(value: p.skill(s), color: s.color)
                }
                VStack(spacing: 1) {
                    Text("\(chance)%").font(Theme.body(13, .heavy)).monospacedDigit()
                    Text("성공률").font(Theme.body(9)).foregroundStyle(.black.opacity(0.6))
                }
                .foregroundStyle(.black.opacity(0.85))
                .frame(width: 54, height: 38)
                .background(enabled ? s.color : Color.white.opacity(0.25), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .padding(8)
            .background(Color.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(enabled ? 1 : 0.6)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    // MARK: 시즌

    private func seasonButton(_ p: Player) -> some View {
        VStack(spacing: 8) {
            if p.trainingLeft == 0 {
                Button("⚾️ \(p.league.name) 시즌 시작") { startSeason() }
                    .buttonStyle(PrimaryButtonStyle())
            } else {
                Button("남은 훈련을 건너뛰고 시즌 시작") { confirmSkip = true }
                    .font(Theme.body(13, .bold))
                    .foregroundStyle(Theme.sub)
                    .padding(.vertical, 6)
            }
        }
    }

    // MARK: 기록

    private func history(_ p: Player) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("시즌 기록").font(Theme.title(18))
            if p.history.isEmpty {
                Text("아직 치른 시즌이 없어요.").font(Theme.body(13)).foregroundStyle(Theme.sub)
            } else {
                ForEach(p.history.reversed()) { h in
                    HStack(spacing: 10) {
                        GradeBadge(grade: h.grade, size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("\(h.age)세").font(Theme.body(13, .heavy))
                                Text(h.league.name).font(Theme.body(11, .bold)).foregroundStyle(h.league.color)
                                if h.salary > 0 {
                                    Text(Money.text(h.salary)).font(Theme.body(11)).foregroundStyle(Theme.sub)
                                }
                            }
                            Text(h.statLine).font(Theme.body(12)).foregroundStyle(Color.white.opacity(0.85))
                            if !h.note.isEmpty {
                                Text(h.note).font(Theme.body(11, .bold)).foregroundStyle(Theme.gold)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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
            LinearGradient(colors: [(finished ? result.grade.color : result.league.color).opacity(0.35), Theme.bgTop, Theme.bgTop],
                           startPoint: .top, endPoint: .bottom)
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
                            .font(.system(size: 120, weight: .black, design: .rounded))
                            .foregroundStyle(LinearGradient(colors: [.white, result.grade.color], startPoint: .top, endPoint: .bottom))
                            .shadow(color: result.grade.color.opacity(0.7), radius: 24)
                            .scaleEffect(shown ? 1 : 0.2)
                            .opacity(shown ? 1 : 0)
                        if !result.awards.isEmpty {
                            Text(result.awards.joined(separator: "   "))
                                .font(Theme.body(15, .heavy)).foregroundStyle(Theme.gold)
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
            Text(quarter == 0 ? "⚾️ 개막! 1분기 진행 중…" : "⚾️ \(quarter + 1)분기 진행 중…")
                .font(Theme.title(20))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(LinearGradient(colors: [result.league.color.opacity(0.7), Theme.gold], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(14, geo.size.width * progress))
                    HStack(spacing: 0) {
                        ForEach(1..<4, id: \.self) { _ in
                            Spacer()
                            Rectangle().fill(Color.black.opacity(0.35)).frame(width: 2)
                        }
                        Spacer()
                    }
                }
            }
            .frame(height: 14)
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
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.cardStroke, lineWidth: 1))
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
                            Text(q.form > 0 ? "🔥" : (q.form < 0 ? "🥶" : "🙂")).font(.system(size: 16))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.cardStroke, lineWidth: 1))
    }

    private func formChip(_ form: Int) -> some View {
        let color = form > 0 ? Color(red: 1.0, green: 0.55, blue: 0.35) : (form < 0 ? Color(red: 0.5, green: 0.75, blue: 1.0) : Theme.sub)
        return Text(form > 0 ? "🔥 상승세" : (form < 0 ? "🥶 부진" : "🙂 무난"))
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
                        .foregroundStyle(result.movedUp == true ? Color(red: 0.4, green: 0.9, blue: 0.6)
                                         : (result.movedUp == false ? Color(red: 1, green: 0.5, blue: 0.5) : Theme.sub))
                    Text(result.movement).font(Theme.body(14, .bold))
                }
                if result.signingBonus > 0 {
                    line("계약금", Money.text(result.signingBonus))
                }
                if result.retired == nil {
                    line("다음 시즌 연봉", Money.text(result.nextSalary))
                }
                line("획득 스타", "⭐️ +\(result.stars)")
                if let e = result.event {
                    Text("📰 \(e)").font(Theme.body(13)).foregroundStyle(Color.white.opacity(0.9))
                }
                if let a = result.agingNote {
                    Text("⏳ \(a)").font(Theme.body(13)).foregroundStyle(Color(red: 1, green: 0.7, blue: 0.5))
                }
            }
        }

        if let legend = result.retired {
            LegendSummary(legend: legend)
            Button("명예의 전당으로") { dismiss() }.buttonStyle(PrimaryButtonStyle())
        } else if let offer = result.offer {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("✈️ 미국 진출 제안").font(Theme.body(16, .heavy))
                    Text("\(offer.name)에서 시작해 메이저리그에 도전할 수 있습니다. 처음엔 연봉이 줄지만 빅리그에 오르면 수십 배가 됩니다.")
                        .font(Theme.body(13)).foregroundStyle(Theme.sub)
                }
            }
            Button("미국 도전! (\(offer.name))") {
                store.acceptOffer(playerID, league: offer)
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            Button("KBO리그에 남는다") { dismiss() }
                .buttonStyle(PrimaryButtonStyle(color: Color(red: 0.6, green: 0.7, blue: 0.85)))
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
                Text("커리어 등급").font(Theme.body(13, .bold)).foregroundStyle(Theme.sub)
                GradeBadge(grade: legend.careerGrade, size: 64)
                Text(legend.summary).font(Theme.body(14, .bold)).multilineTextAlignment(.center)
                Text("\(legend.seasons)시즌 · 최고 무대 \(legend.bestLeague.name) · 최고 OVR \(legend.peakOverall)")
                    .font(Theme.body(12)).foregroundStyle(Theme.sub)
                Text("통산 수입 \(Money.text(legend.earnings))").font(Theme.body(14, .heavy)).foregroundStyle(Theme.gold)
                if legend.mvp > 0 || legend.allStar > 0 {
                    Text(awardText(mvp: legend.mvp, allStar: legend.allStar)).font(Theme.body(13, .bold))
                }
                Text("은퇴 보너스 ⭐️ +\(legend.careerGrade.points * 30)").font(Theme.body(13, .heavy))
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
                Text("🎓").font(.system(size: 60)).padding(.top, 36)
                Text("\(legend.name) 은퇴").font(Theme.title(26))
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
