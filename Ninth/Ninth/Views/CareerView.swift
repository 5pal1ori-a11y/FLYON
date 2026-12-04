import SwiftUI

struct CareerView: View {
    @Environment(GameStore.self) private var store
    /// 0 = 선수(프로필·능력치·기록·성장·부상), 1 = 커리어(계약·관계·타임라인)
    var mode = 0
    @State private var tab = 0

    private var tabs: [String] { mode == 0 ? ["프로필", "능력치", "기록", "성장", "부상"] : ["계약", "인간관계", "타임라인"] }
    private var pages: [Int] { mode == 0 ? [0, 1, 2, 3, 5] : [4, 6, 7] }

    var body: some View {
        if let c = store.career, let u = store.user {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    if mode == 0 {
                        AvatarView(hue: u.teamID.map { store.save.world.teams[$0].hue } ?? 0.42, label: u.pos.short, size: 58)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(mode == 0 ? u.name : "커리어").font(.system(size: 26, weight: .bold))
                        Text("\(c.generation)세대 · \(u.age)세 · \(u.pos.label) · \(u.throwsHand.arm)\(u.bats.bat)")
                            .font(.system(size: 13)).foregroundStyle(Theme.sub)
                    }
                    Spacer(minLength: 0)
                    if mode == 1 {
                        Button { store.sheet = .menu } label: {
                            Label("메뉴", systemImage: "square.grid.2x2").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.navy)
                                .padding(.horizontal, 12).frame(height: 34).background(Theme.panel, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 12)

                ChipTabs(items: tabs, selection: $tab)
                    .padding(.bottom, 10)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch pages[min(tab, pages.count - 1)] {
                        case 0: overview(c, u)
                        case 1: attributes(u)
                        case 2: records(c, u)
                        case 3: growth(c, u)
                        case 4: contract(c, u)
                        case 5: injuries(u)
                        case 6: relations(c, u)
                        default: timeline(c)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 110)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    // MARK: 개요

    @ViewBuilder
    private func overview(_ c: Career, _ u: Player) -> some View {
        Panel(title: "프로필") {
            HStack(spacing: 12) {
                GradeBadge(grade: u.grade, size: 50)
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.stage.label + (c.role.map { " · " + $0.label } ?? "")).font(.system(size: 15, weight: .semibold))
                    Text("\(u.talent.label) · \(u.growth.label)").font(.system(size: 12)).foregroundStyle(Theme.sub)
                }
            }
            KeyValue(key: "출신", value: "\(u.origin) · \(u.school)")
            KeyValue(key: "신체", value: "\(u.height)cm · \(u.weight)kg")
            KeyValue(key: "성격", value: "\(u.personality.label) — \(u.personality.note)")
            if let t = u.traits.first { KeyValue(key: "특성", value: "\(t) — \(PlayerCard.traitNote(t))") }
            if let tid = store.save.followTeam { KeyValue(key: "소속", value: store.save.world.teams[tid].name) }
        }
        if c.stage == .staff {
            Panel(title: "지도자 능력치", trailing: "평판 \(Int(c.reputation))") {
                ForEach(c.ratings.list, id: \.0) { item in AttrRow(name: item.0, value: item.1) }
                KeyValue(key: "경력", value: "\(c.staffYears)년")
                if c.staffW + c.staffL > 0 { KeyValue(key: "지휘 전적", value: "\(c.staffW)승 \(c.staffL)패 · 우승 \(c.staffTitles)회") }
            }
        }
        Panel(title: "수상 내역", trailing: "\(u.awards.count)개") {
            if u.awards.isEmpty {
                Text("아직 수상 기록이 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
            ForEach(Array(u.awards.reversed().enumerated()), id: \.offset) { _, a in
                HStack(spacing: 8) {
                    Image(systemName: "trophy.fill").font(.system(size: 11)).foregroundStyle(Theme.gold)
                    Text(a).font(.system(size: 13))
                }
            }
        }
    }

    // MARK: 능력치

    @ViewBuilder
    private func attributes(_ u: Player) -> some View {
        Panel(title: u.isPitcher ? "투수 능력치" : "타자 능력치") {
            ForEach(u.relevantAttrs, id: \.rawValue) { k in AttrRow(name: k.label, value: u[k]) }
        }
        Panel(title: "공통 능력치") {
            ForEach(Attr.common, id: \.rawValue) { k in AttrRow(name: k.label, value: u[k]) }
        }
        Panel(title: "코치 평가", trailing: "숨겨진 능력은 평가로만 짐작할 수 있습니다") {
            ForEach(coachNotes(u), id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "quote.opening").font(.system(size: 10)).foregroundStyle(Theme.dim)
                    Text(line).font(.system(size: 13))
                }
            }
        }
    }

    private func coachNotes(_ u: Player) -> [String] {
        func word(_ v: Double, _ hi: String, _ mid: String, _ lo: String) -> String { v >= 62 ? hi : (v >= 42 ? mid : lo) }
        let lo = Grade.of(u.hidden.potential - 6).rawValue
        let hi = Grade.of(u.hidden.potential + 4).rawValue
        var out = ["성장 한계는 \(lo == hi ? lo : lo + "~" + hi)급으로 보입니다."]
        out.append(word(u.hidden.trainEff, "가르치면 금방 자기 것으로 만듭니다.", "훈련 습득은 평균 수준입니다.", "새 기술을 익히는 데 시간이 걸립니다."))
        out.append(word(u.hidden.pressure, "압박이 클수록 눈빛이 달라집니다.", "큰 경기에서도 평소만큼은 합니다.", "긴장하면 몸이 굳는 편입니다."))
        out.append(word(100 - u.hidden.injuryProne, "몸이 튼튼해 잔부상이 적습니다.", "몸 관리는 무난합니다.", "부상 관리에 신경 써야 합니다."))
        out.append(word(u.hidden.recovery, "회복이 빠릅니다.", "회복 속도는 보통입니다.", "피로가 오래 남는 편입니다."))
        return out
    }

    // MARK: 기록

    @ViewBuilder
    private func records(_ c: Career, _ u: Player) -> some View {
        Panel(title: "이번 시즌") {
            if u.season.pa > 0 || u.season.bf > 0 { statGrid(u.season, pitcher: u.isPitcher) }
            if c.subLine.pa > 0 || c.subLine.bf > 0 {
                Text(store.save.subLevelName).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.sub)
                statGrid(c.subLine, pitcher: u.isPitcher)
            }
            if u.season.pa == 0 && u.season.bf == 0 && c.subLine.pa == 0 && c.subLine.bf == 0 {
                Text("기록이 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
        }
        Panel(title: "프로 통산") {
            statGrid(u.career, pitcher: u.isPitcher)
        }
        Panel(title: "연도별 기록") {
            if u.history.isEmpty {
                Text("시즌이 끝나면 기록이 쌓입니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
            ForEach(u.history.reversed()) { h in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("\(String(h.year)) · \(h.age)세").font(.system(size: 13, weight: .semibold))
                        Chip(text: h.level)
                        Spacer()
                        GradeBadge(grade: Grade.of(h.ovr), size: 22)
                    }
                    Text(h.team).font(.system(size: 12)).foregroundStyle(Theme.sub)
                    Text(Player.summary(h.line, pitcher: u.isPitcher)).font(.system(size: 12))
                    if !h.awards.isEmpty { Text(h.awards.joined(separator: ", ")).font(.system(size: 11)).foregroundStyle(Theme.gold) }
                }
                .padding(.vertical, 3)
            }
        }
    }

    private func statGrid(_ s: StatLine, pitcher: Bool) -> some View {
        let items: [(String, String)] = pitcher
            ? [("경기", "\(s.pg)"), ("승", "\(s.w)"), ("패", "\(s.l)"), ("세이브", "\(s.sv)"), ("홀드", "\(s.hld)"),
               ("이닝", s.ipText), ("ERA", String(format: "%.2f", s.era)), ("WHIP", String(format: "%.2f", s.whip)),
               ("탈삼진", "\(s.soa)"), ("볼넷", "\(s.bba)"), ("투구 수", "\(s.pitches)"), ("WAR", String(format: "%.1f", s.war(pitcher: true)))]
            : [("경기", "\(s.g)"), ("타율", StatLine.fmt3(s.avg)), ("출루율", StatLine.fmt3(s.obp)), ("장타율", StatLine.fmt3(s.slg)),
               ("OPS", StatLine.fmt3(s.ops)), ("안타", "\(s.h)"), ("홈런", "\(s.hr)"), ("타점", "\(s.rbi)"),
               ("득점", "\(s.r)"), ("도루", "\(s.sb)"), ("볼넷", "\(s.bb)"), ("삼진", "\(s.so)"), ("WAR", String(format: "%.1f", s.war(pitcher: false)))]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 10) {
            ForEach(items, id: \.0) { item in
                VStack(spacing: 3) {
                    Text(item.1).font(.system(size: 15, weight: .bold, design: .rounded))
                    Text(item.0).font(.system(size: 10)).foregroundStyle(Theme.dim)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    // MARK: 성장

    @ViewBuilder
    private func growth(_ c: Career, _ u: Player) -> some View {
        if c.stage == .staff {
            Panel(title: "성장") {
                Text("현역에서 물러났습니다. 지도자 능력치는 시즌을 치르며 성장합니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
        } else {
            Panel(title: "성장 방향") {
                if let a = c.archetype {
                    Text(a.label).font(.system(size: 16, weight: .bold))
                    Text(a.note).font(.system(size: 12)).foregroundStyle(Theme.sub)
                } else if c.archetypeReady {
                    SolidButton(title: "성장 방향 선택", icon: "arrow.triangle.branch") { store.sheet = .archetype }
                } else {
                    Text("종합 능력치가 52를 넘으면 성장 방향을 고를 수 있습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
                }
                if !c.weekNote.isEmpty { Text("최근: " + c.weekNote).font(.system(size: 12)).foregroundStyle(Theme.sub) }
                SolidButton(title: "훈련 계획 짜기", icon: "dumbbell", filled: false) { store.tab = .training }
            }
            Panel(title: "종합 능력치 변화") {
                OvrChart(values: c.ovrHistory.count > 1 ? c.ovrHistory : u.ovrLog + [u.ovr])
                    .frame(height: 120)
                Text(coachNotes(u)[0]).font(.system(size: 12)).foregroundStyle(Theme.sub)
                Text("전성기 예상: \(u.growth.peakAge)세 전후 (\(u.growth.label))").font(.system(size: 12)).foregroundStyle(Theme.sub)
            }
            Panel(title: "포지션") {
                KeyValue(key: "현재", value: u.pos.label)
                if let alt = u.altPos {
                    Meter(name: "\(alt.label) 전환 훈련", value: u.altProf, color: Theme.accent)
                } else {
                    let options = u.isPitcher ? [Position.sp, .rp].filter { $0 != u.pos } : Position.batters.filter { $0 != u.pos }
                    Menu {
                        ForEach(options, id: \.rawValue) { p in
                            Button(p.label) {
                                store.save.startPositionChange(p)
                                store.persist()
                            }
                        }
                    } label: {
                        HStack {
                            Text(u.isPitcher ? "보직 변경" : "포지션 전환 훈련 시작").font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 12))
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    // MARK: 계약·경제

    @ViewBuilder
    private func contract(_ c: Career, _ u: Player) -> some View {
        Panel(title: "계약") {
            if c.stage == .pro, let tid = u.teamID {
                let rules = store.save.world.leagues[store.save.world.teams[tid].league]
                KeyValue(key: "구단", value: store.save.world.teams[tid].name)
                KeyValue(key: "연봉", value: SaveGame.won(u.salary))
                KeyValue(key: "남은 계약", value: "\(u.contractYears)년")
                KeyValue(key: "프로 연차", value: "\(u.proYears)년 (FA 자격 \(rules.faYears)년)")
            } else if c.stage == .staff, let r = c.role {
                KeyValue(key: "직책", value: r.label)
                KeyValue(key: "연봉", value: SaveGame.won(r.pay))
            } else {
                Text("아직 프로 계약이 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
        }
        Panel(title: "개인 자산") {
            KeyValue(key: "보유 자금", value: SaveGame.won(c.money))
            KeyValue(key: "누적 수입", value: SaveGame.won(c.earnings))
            Text("연봉은 시즌이 끝날 때 들어옵니다(생활비 15%, 에이전트 수수료 제외).").font(.system(size: 12)).foregroundStyle(Theme.dim)
        }
        if c.stage != .staff {
            Panel(title: "에이전트", trailing: c.agent?.name ?? "없음") {
                ForEach(Agent.all) { a in
                    Button {
                        store.save.hire(c.agent?.id == a.id ? nil : a)
                        store.persist()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(a.name).font(.system(size: 14, weight: .semibold))
                                Text(a.note).font(.system(size: 12)).foregroundStyle(Theme.sub).multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Image(systemName: c.agent?.id == a.id ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(c.agent?.id == a.id ? Theme.good : Theme.dim)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Panel(title: "지출") {
                shopRow("trainer", "개인 트레이너", "15주 동안 훈련 효과 +20%")
                shopRow("rehab", "회복 프로그램", "피로 -40, 부상 기간 30% 단축")
                shopRow("gear", "새 장비", "자신감 +10")
            }
        }
    }

    private func shopRow(_ key: String, _ name: String, _ note: String) -> some View {
        let price = store.save.price(key)
        return HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 14, weight: .semibold))
                Text(note).font(.system(size: 12)).foregroundStyle(Theme.sub)
            }
            Spacer()
            Button {
                if store.save.buy(key) { store.say("\(name) 구매 완료"); store.persist() } else { store.say("자금이 부족합니다") }
            } label: {
                Text(SaveGame.won(price))
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Theme.panel2, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 부상

    @ViewBuilder
    private func injuries(_ u: Player) -> some View {
        Panel(title: "현재 상태") {
            if let inj = u.injury {
                HStack(spacing: 8) {
                    Image(systemName: "cross.case.fill").foregroundStyle(Theme.bad)
                    Text(inj.name).font(.system(size: 15, weight: .semibold))
                }
                Meter(name: "재활 진행", value: Double(inj.total - inj.daysLeft) / Double(max(1, inj.total)) * 100, color: Theme.accent, note: "복귀까지 \(inj.daysLeft)일")
                Text(inj.severity >= 3 ? "큰 부상입니다. 수술과 긴 재활이 필요합니다." : (inj.severity == 2 ? "치료와 재활이 필요합니다." : "가벼운 부상입니다. 곧 복귀합니다."))
                    .font(.system(size: 12)).foregroundStyle(Theme.sub)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.good)
                    Text("건강합니다").font(.system(size: 15, weight: .semibold))
                }
            }
            Meter(name: "피로", value: u.fatigue, color: u.fatigue > 60 ? Theme.bad : Theme.good)
        }
        Panel(title: "부상 이력") {
            if u.injuryLog.isEmpty { Text("부상 이력이 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub) }
            ForEach(Array(u.injuryLog.reversed().enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 13))
            }
        }
    }

    // MARK: 인간관계

    @ViewBuilder
    private func relations(_ c: Career, _ u: Player) -> some View {
        Panel(title: "인간관계") {
            Meter(name: "감독의 신뢰", value: c.trust, color: Theme.accent)
            Meter(name: "동료와의 관계", value: c.chem, color: Theme.good)
            Meter(name: "팬 인기", value: c.fans, color: Theme.gold)
            Text("감독의 신뢰가 높으면 1군 기회를 더 쉽게 얻습니다. 인생 이벤트의 선택에 따라 관계가 변합니다.")
                .font(.system(size: 12)).foregroundStyle(Theme.dim)
        }
        if !store.save.generations.isEmpty {
            Panel(title: "세대의 계보") {
                ForEach(store.save.generations) { g in
                    KeyValue(key: "\(g.id)세대", value: "\(g.name) · \(g.pos) · \(g.years)")
                }
                KeyValue(key: "\(c.generation)세대", value: "\(u.name) (현재)")
            }
        }
    }

    // MARK: 타임라인

    @ViewBuilder
    private func timeline(_ c: Career) -> some View {
        Panel(title: "커리어 타임라인") {
            ForEach(c.timeline) { item in
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 2) {
                        Text(String(item.year)).font(.system(size: 12, weight: .bold))
                        Text("\(item.age)세").font(.system(size: 10)).foregroundStyle(Theme.dim)
                    }
                    .frame(width: 42)
                    Rectangle().fill(Theme.line).frame(width: 1)
                    Text(item.text).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 3)
            }
        }
    }
}

/// 여러 줄로 감기는 선택 버튼
struct FlowButtons: View {
    let items: [String]
    let selected: Int
    let onPick: (Int) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                Button {
                    onPick(i)
                } label: {
                    Text(items[i])
                        .font(.system(size: 13, weight: selected == i ? .semibold : .regular))
                        .foregroundStyle(selected == i ? Color.white : Theme.sub)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(selected == i ? AnyShapeStyle(Theme.silverGradient) : AnyShapeStyle(Theme.panel2),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct OvrChart: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let lo = (values.min() ?? 0) - 3
            let hi = (values.max() ?? 100) + 3
            let span = max(1, hi - lo)
            let stepX = values.count > 1 ? geo.size.width / CGFloat(values.count - 1) : 0
            ZStack {
                ForEach(0..<4, id: \.self) { i in
                    Rectangle().fill(Theme.line).frame(height: 1)
                        .position(x: geo.size.width / 2, y: geo.size.height * CGFloat(i) / 3)
                }
                Path { p in
                    for (i, v) in values.enumerated() {
                        let pt = CGPoint(x: CGFloat(i) * stepX, y: geo.size.height * CGFloat(1 - (v - lo) / span))
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                if let last = values.last {
                    Circle().fill(Theme.accent).frame(width: 7, height: 7)
                        .position(x: CGFloat(values.count - 1) * stepX, y: geo.size.height * CGFloat(1 - (last - lo) / span))
                }
            }
        }
    }
}
