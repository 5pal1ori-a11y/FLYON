import SwiftUI

/// 선수의 현재 생활을 보여 주는 메인 화면
struct HomeView: View {
    @Environment(GameStore.self) private var store

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let c = store.career, let u = store.user {
                    hero(c, u)
                    if let e = c.pending { eventCard(e) }
                    if c.archetypeReady { archetypeCard }
                    if let g = store.save.goal { goalCard(g) }
                    weekCard(c, u)
                    if let r = c.lastReport { growthCard(r, c) }
                    recordCard(c, u)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image("Logo").resizable().scaledToFit().frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("NINTH").font(.system(size: 17, weight: .heavy)).kerning(4).foregroundStyle(Theme.navy)
                Text(store.weekText).font(.system(size: 11)).foregroundStyle(Theme.sub)
            }
            Spacer()
            iconButton("shield.lefthalf.filled", "리그") { store.sheet = .club }
            iconButton("square.grid.2x2", "메뉴") { store.sheet = .menu }
        }
        .padding(.top, 8)
    }

    private func iconButton(_ icon: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium))
                Text(title).font(.system(size: 9, weight: .medium))
            }
            .foregroundStyle(Theme.navy)
            .frame(width: 46, height: 42)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func hero(_ c: Career, _ u: Player) -> some View {
        let team = u.teamID.map { store.save.world.teams[$0] }
        let hue = team?.hue ?? 0.42
        return HStack(spacing: 14) {
            AvatarView(hue: hue, label: u.pos.short, size: 92)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(u.name).font(.system(size: 22, weight: .bold))
                    Chip(text: "\(c.generation)세대", color: Theme.navy)
                }
                Text("\(u.age)세 · \(u.pos.label) · \(u.throwsHand.arm)\(u.bats.bat)")
                    .font(.system(size: 13)).foregroundStyle(Theme.sub)
                Text(team?.name ?? (c.stage == .highSchool ? "\(c.school) \(c.stageYear)학년" : c.school))
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 6) {
                    Chip(text: c.stage.label + (c.role.map { " · " + $0.label } ?? ""), color: Theme.accent)
                    if let a = c.archetype { Chip(text: a.label, color: Theme.gold) }
                    if u.injury != nil { Chip(text: "부상", color: Theme.bad) }
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 2) {
                Text("\(Int(u.ovr))").font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(Theme.grade(u.grade))
                Text("종합 \(u.grade.rawValue)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.sub)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(20)
    }

    private func eventCard(_ e: LifeEvent) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "bell.badge.fill").font(.system(size: 12)).foregroundStyle(Theme.gold)
                Text(e.title).font(.system(size: 15, weight: .bold))
            }
            Text(e.body).font(.system(size: 13)).foregroundStyle(Theme.sub)
            SolidButton(title: e.a, filled: false) { store.resolveEvent(true) }
            SolidButton(title: e.b, filled: false) { store.resolveEvent(false) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.gold.opacity(0.09), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.gold.opacity(0.45), lineWidth: 1))
    }

    private var archetypeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("성장 방향을 정할 때입니다").font(.system(size: 15, weight: .bold))
            Text("어떤 선수로 클지 선택하면 그 방향의 능력치가 더 빨리 자랍니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
            SolidButton(title: "성장 방향 선택", icon: "arrow.triangle.branch") { store.sheet = .archetype }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.accent.opacity(0.4), lineWidth: 1))
    }

    private func goalCard(_ g: Goal) -> some View {
        Panel(title: "지금의 목표", trailing: "\(Int(g.progress * 100))%") {
            Text(g.title).font(.system(size: 16, weight: .bold))
            Text(g.detail).font(.system(size: 12)).foregroundStyle(Theme.sub)
            Bar(value: g.progress, color: Theme.accent, height: 7)
        }
    }

    private func weekCard(_ c: Career, _ u: Player) -> some View {
        @Bindable var store = store
        return Panel(title: "이번 주", trailing: store.save.lastNote.isEmpty ? nil : "직전: " + store.save.lastNote) {
            if c.stage != .staff {
                HStack(spacing: 6) {
                    ForEach(Array(c.plan.prefix(SaveGame.planSlots).enumerated()), id: \.offset) { _, d in
                        VStack(spacing: 4) {
                            Image(systemName: d.facility.icon).font(.system(size: 14)).foregroundStyle(d == .rest ? Theme.dim : Theme.accent)
                            Text(d.label).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    Button { store.tab = .training } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.3").font(.system(size: 14))
                            Text("계획").font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(Color.white)
                        .frame(width: 50)
                        .padding(.vertical, 8)
                        .background(Theme.navy, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Meter(name: "피로", value: u.fatigue, color: u.fatigue > 60 ? Theme.bad : (u.fatigue > 30 ? Theme.gold : Theme.good))
                Meter(name: "자신감", value: u.confidence, color: Theme.navy)
            }
            HStack {
                Image(systemName: "calendar").font(.system(size: 12)).foregroundStyle(Theme.sub)
                Text("다음 경기: " + store.todayText).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            SolidButton(title: "이번 주 진행", icon: "play.fill") { store.runWeek() }
            Toggle(isOn: $store.participate) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("경기 직접 참여").font(.system(size: 13, weight: .semibold))
                    Text("득점권·접전 등 주요 순간에 멈춰 선택합니다").font(.system(size: 11)).foregroundStyle(Theme.sub)
                }
            }
            .tint(Theme.accent)
            HStack(spacing: 10) {
                SolidButton(title: "하루만", filled: false) { store.nextDay() }
                SolidButton(title: "시즌 끝까지 자동", filled: false) { store.advance(days: 400) }
            }
        }
    }

    private func growthCard(_ r: WeekReport, _ c: Career) -> some View {
        Panel(title: "성장 현황", trailing: "\(r.week)주차 결과") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(format: "%.1f", r.ovrAfter)).font(.system(size: 26, weight: .heavy, design: .rounded))
                Text(String(format: "%+.2f", r.ovrAfter - r.ovrBefore))
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(r.ovrAfter >= r.ovrBefore ? Theme.good : Theme.bad)
                Spacer()
                Button { store.sheet = .report } label: {
                    Text("자세히").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            if c.ovrHistory.count > 1 {
                OvrChart(values: c.ovrHistory).frame(height: 70)
            }
            ForEach(r.gains.prefix(3)) { g in
                HStack {
                    Text(g.attr.label).font(.system(size: 13)).foregroundStyle(Theme.sub)
                    Spacer()
                    Text(String(format: "%.1f → %.1f", g.before, g.after)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    Text(String(format: "+%.1f", g.after - g.before)).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.good).frame(width: 40, alignment: .trailing)
                }
            }
        }
    }

    private func recordCard(_ c: Career, _ u: Player) -> some View {
        Panel(title: "최근 성적") {
            if u.season.pa > 0 || u.season.bf > 0 {
                KeyValue(key: "1군", value: u.seasonSummary)
            }
            if c.subLine.pa > 0 || c.subLine.bf > 0 {
                KeyValue(key: store.save.subLevelName, value: Player.summary(c.subLine, pitcher: u.isPitcher))
            }
            if u.season.pa + u.season.bf + c.subLine.pa + c.subLine.bf == 0 {
                Text("아직 출전 기록이 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
            KeyValue(key: "보유 자금", value: SaveGame.won(c.money))
            KeyValue(key: "코치가 본 잠재력", value: store.save.potentialEstimate)
        }
    }
}

/// 선수 캐릭터(팀 색 모자와 유니폼)
struct AvatarView: View {
    let hue: Double
    var label: String = ""
    var size: CGFloat = 80

    var body: some View {
        let team = Theme.team(hue)
        let skin = Color(red: 0.96, green: 0.82, blue: 0.70)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(team.opacity(0.14))
            // 유니폼
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .fill(Color.white)
                .frame(width: size * 0.66, height: size * 0.44)
                .overlay(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous).stroke(team, lineWidth: size * 0.03))
                .offset(y: size * 0.34)
            Text(label).font(.system(size: size * 0.15, weight: .heavy, design: .rounded)).foregroundStyle(team).offset(y: size * 0.31)
            // 얼굴
            Circle().fill(skin).frame(width: size * 0.42, height: size * 0.42).offset(y: -size * 0.06)
            Circle().fill(Theme.ink).frame(width: size * 0.04, height: size * 0.04).offset(x: -size * 0.075, y: -size * 0.04)
            Circle().fill(Theme.ink).frame(width: size * 0.04, height: size * 0.04).offset(x: size * 0.075, y: -size * 0.04)
            Capsule().fill(Theme.ink.opacity(0.55)).frame(width: size * 0.10, height: size * 0.018).offset(y: size * 0.055)
            // 모자
            Capsule().fill(team).frame(width: size * 0.46, height: size * 0.20).offset(y: -size * 0.22)
            Capsule().fill(team).frame(width: size * 0.30, height: size * 0.07).offset(x: size * 0.16, y: -size * 0.15)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}
