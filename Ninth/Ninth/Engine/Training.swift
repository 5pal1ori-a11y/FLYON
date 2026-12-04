import Foundation

// 주간 훈련 계획 · 훈련 시설 · 성장 리포트 · 성장 방향 · 목표

enum Facility: String, Codable, CaseIterable, Identifiable {
    case cage, bullpen, field, gym, mind, lounge

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cage: return "타격장"
        case .bullpen: return "불펜"
        case .field: return "그라운드"
        case .gym: return "웨이트룸"
        case .mind: return "분석실"
        case .lounge: return "회복실"
        }
    }

    var note: String {
        switch self {
        case .cage: return "티배팅부터 라이브 배팅까지"
        case .bullpen: return "구속·제구·변화구를 다듬는 곳"
        case .field: return "수비·송구·주루 훈련"
        case .gym: return "근력과 유연성, 부상 예방"
        case .mind: return "영상 분석과 정신력 훈련"
        case .lounge: return "휴식과 회복"
        }
    }

    var icon: String {
        switch self {
        case .cage: return "figure.baseball"
        case .bullpen: return "baseball"
        case .field: return "baseball.diamond.bases"
        case .gym: return "dumbbell"
        case .mind: return "play.rectangle"
        case .lounge: return "bed.double"
        }
    }

    static func list(pitcher: Bool) -> [Facility] {
        pitcher ? [.bullpen, .field, .gym, .mind, .lounge] : [.cage, .field, .gym, .mind, .lounge]
    }
}

enum Drill: String, Codable, CaseIterable, Identifiable {
    // 타자
    case tee, cageBP, liveBP, contactDrill, powerDrill, eyeDrill, buntDrill, situational
    // 투수
    case bullpenPitch, veloDrill, commandDrill, breakingDrill, newPitch, mechanics, pitcherStamina, gameMgmt
    // 공통
    case fieldingDrill, throwingDrill, runningDrill, weights, flexibility, mentalDrill, video, rest

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tee: return "티배팅"
        case .cageBP: return "배팅 케이지"
        case .liveBP: return "라이브 배팅"
        case .contactDrill: return "컨택 훈련"
        case .powerDrill: return "장타 훈련"
        case .eyeDrill: return "선구안 훈련"
        case .buntDrill: return "번트 훈련"
        case .situational: return "상황별 타격"
        case .bullpenPitch: return "불펜 피칭"
        case .veloDrill: return "구속 훈련"
        case .commandDrill: return "제구 훈련"
        case .breakingDrill: return "변화구 훈련"
        case .newPitch: return "구종 추가"
        case .mechanics: return "투구 폼 교정"
        case .pitcherStamina: return "체력 훈련"
        case .gameMgmt: return "경기 운영 훈련"
        case .fieldingDrill: return "수비 훈련"
        case .throwingDrill: return "송구 훈련"
        case .runningDrill: return "주루 훈련"
        case .weights: return "웨이트 트레이닝"
        case .flexibility: return "유연성 훈련"
        case .mentalDrill: return "정신력 훈련"
        case .video: return "영상 분석"
        case .rest: return "휴식"
        }
    }

    var purpose: String {
        switch self {
        case .tee: return "기본 스윙 궤도를 잡는 가벼운 훈련"
        case .cageBP: return "많은 공을 치며 타격 감각을 고르게 올린다"
        case .liveBP: return "실전 투구를 상대하는 강도 높은 훈련"
        case .contactDrill: return "정확히 맞히는 능력을 집중적으로 키운다"
        case .powerDrill: return "타구에 힘을 싣는 스윙을 만든다"
        case .eyeDrill: return "볼과 스트라이크를 가려내는 눈을 기른다"
        case .buntDrill: return "번트와 작전 수행 능력을 익힌다"
        case .situational: return "득점권·접전 상황을 가정한 타격"
        case .bullpenPitch: return "전 구종을 고르게 던지는 기본 투구"
        case .veloDrill: return "구속과 공 끝의 힘을 끌어올린다"
        case .commandDrill: return "원하는 곳에 던지는 능력을 다듬는다"
        case .breakingDrill: return "변화구의 각과 완성도를 높인다"
        case .newPitch: return "새 구종을 익힌다. 시간이 걸리지만 폭이 넓어진다"
        case .mechanics: return "투구 폼을 고쳐 제구와 부상 내성을 얻는다"
        case .pitcherStamina: return "긴 이닝을 버티는 체력과 회복력"
        case .gameMgmt: return "위기 대처와 타자 상대 요령"
        case .fieldingDrill: return "포지션 수비 범위와 포구"
        case .throwingDrill: return "송구의 세기와 정확도"
        case .runningDrill: return "주루 판단과 도루 스타트"
        case .weights: return "근력을 키운다. 피로가 크다"
        case .flexibility: return "몸을 풀어 부상을 막고 피로를 던다"
        case .mentalDrill: return "집중력과 압박을 견디는 힘"
        case .video: return "상대와 자신을 분석한다. 몸의 부담이 없다"
        case .rest: return "쉬면서 피로를 턴다"
        }
    }

    var facility: Facility {
        switch self {
        case .tee, .cageBP, .liveBP, .contactDrill, .powerDrill, .eyeDrill, .buntDrill, .situational: return .cage
        case .bullpenPitch, .veloDrill, .commandDrill, .breakingDrill, .newPitch, .mechanics, .gameMgmt: return .bullpen
        case .fieldingDrill, .throwingDrill, .runningDrill: return .field
        case .weights, .flexibility, .pitcherStamina: return .gym
        case .mentalDrill, .video: return .mind
        case .rest: return .lounge
        }
    }

    /// 성장 대상 능력치와 가중치
    var targets: [(Attr, Double)] {
        switch self {
        case .tee: return [(.contact, 0.8), (.avoidK, 0.6)]
        case .cageBP: return [(.contact, 0.8), (.power, 0.6), (.avoidK, 0.4)]
        case .liveBP: return [(.contact, 0.9), (.eye, 0.7), (.vsLeftBat, 0.7), (.clutch, 0.3)]
        case .contactDrill: return [(.contact, 1.5), (.avoidK, 0.9)]
        case .powerDrill: return [(.power, 1.7)]
        case .eyeDrill: return [(.eye, 1.6), (.avoidK, 0.6)]
        case .buntDrill: return [(.bunt, 1.8), (.teamwork, 0.4)]
        case .situational: return [(.clutch, 1.3), (.contact, 0.5), (.focus, 0.4)]
        case .bullpenPitch: return [(.control, 0.7), (.stuff, 0.6), (.breaking, 0.5), (.velocity, 0.3)]
        case .veloDrill: return [(.velocity, 1.4), (.stuff, 0.8)]
        case .commandDrill: return [(.control, 1.7), (.vsLeftPit, 0.4)]
        case .breakingDrill: return [(.breaking, 1.7), (.stuff, 0.4)]
        case .newPitch: return [(.breaking, 1.1), (.adaptability, 0.7), (.gameSense, 0.5)]
        case .mechanics: return [(.control, 0.9), (.durability, 0.7), (.velocity, 0.3)]
        case .pitcherStamina: return [(.stamina, 1.6), (.recovery, 0.9)]
        case .gameMgmt: return [(.gameSense, 1.3), (.composure, 1.0), (.pickoff, 0.7)]
        case .fieldingDrill: return [(.fielding, 1.5), (.catching, 0.9)]
        case .throwingDrill: return [(.arm, 1.7)]
        case .runningDrill: return [(.speed, 1.2), (.steal, 1.2)]
        case .weights: return [(.power, 0.9), (.velocity, 0.5), (.stamina, 0.6), (.durability, 0.4)]
        case .flexibility: return [(.durability, 1.1), (.recovery, 0.7)]
        case .mentalDrill: return [(.mental, 1.2), (.focus, 1.0), (.composure, 0.6), (.clutch, 0.4)]
        case .video: return [(.eye, 0.5), (.gameSense, 0.6), (.adaptability, 0.7), (.focus, 0.4)]
        case .rest: return []
        }
    }

    /// 한 번 훈련할 때의 피로 변화
    var load: Double { rawLoad * 2.2 }

    private var rawLoad: Double {
        switch self {
        case .rest: return -14
        case .flexibility: return -4
        case .video: return 0
        case .tee, .mentalDrill, .buntDrill: return 3
        case .cageBP, .eyeDrill, .commandDrill, .mechanics, .gameMgmt, .fieldingDrill, .throwingDrill, .newPitch: return 5
        case .contactDrill, .situational, .bullpenPitch, .breakingDrill, .runningDrill: return 6
        case .liveBP, .powerDrill, .pitcherStamina: return 8
        case .veloDrill, .weights: return 10
        }
    }

    /// 부상 위험 0(없음)~3(높음)
    var risk: Int {
        switch self {
        case .rest, .video, .flexibility, .mentalDrill, .tee: return 0
        case .veloDrill, .weights: return 3
        case .liveBP, .powerDrill, .pitcherStamina, .runningDrill, .breakingDrill: return 2
        default: return 1
        }
    }

    var riskLabel: String { ["없음", "낮음", "보통", "높음"][risk] }

    var forPitcher: Bool {
        switch self {
        case .tee, .cageBP, .liveBP, .contactDrill, .powerDrill, .eyeDrill, .buntDrill, .situational, .runningDrill: return false
        default: return true
        }
    }

    var forBatter: Bool {
        switch self {
        case .bullpenPitch, .veloDrill, .commandDrill, .breakingDrill, .newPitch, .mechanics, .pitcherStamina, .gameMgmt: return false
        default: return true
        }
    }

    static func list(_ f: Facility, pitcher: Bool) -> [Drill] {
        allCases.filter { $0.facility == f && (pitcher ? $0.forPitcher : $0.forBatter) }
    }

    static func defaultPlan(pitcher: Bool) -> [Drill] {
        pitcher ? [.bullpenPitch, .commandDrill, .rest, .video] : [.cageBP, .fieldingDrill, .rest, .video]
    }
}

/// 성장 방향
enum Archetype: String, Codable, CaseIterable, Identifiable {
    case contactHitter, powerHitter, eyeHitter, speedHitter
    case flame, commandPitcher, breakingPitcher, crafty

    var id: String { rawValue }

    var label: String {
        switch self {
        case .contactHitter: return "컨택형 타자"
        case .powerHitter: return "파워형 타자"
        case .eyeHitter: return "선구안형 타자"
        case .speedHitter: return "호타준족형 타자"
        case .flame: return "강속구형"
        case .commandPitcher: return "제구형"
        case .breakingPitcher: return "변화구형"
        case .crafty: return "경기 운영형"
        }
    }

    var note: String {
        switch self {
        case .contactHitter: return "컨택·삼진 회피 성장↑"
        case .powerHitter: return "파워·클러치 성장↑"
        case .eyeHitter: return "선구안·좌투수 상대 성장↑"
        case .speedHitter: return "주루·도루·수비 성장↑"
        case .flame: return "구속·구위 성장↑"
        case .commandPitcher: return "제구·좌타자 상대 성장↑"
        case .breakingPitcher: return "변화구·구위 성장↑"
        case .crafty: return "경기 운영·위기관리·체력 성장↑"
        }
    }

    var attrs: [Attr] {
        switch self {
        case .contactHitter: return [.contact, .avoidK]
        case .powerHitter: return [.power, .clutch]
        case .eyeHitter: return [.eye, .vsLeftBat]
        case .speedHitter: return [.speed, .steal, .fielding]
        case .flame: return [.velocity, .stuff]
        case .commandPitcher: return [.control, .vsLeftPit]
        case .breakingPitcher: return [.breaking, .stuff]
        case .crafty: return [.gameSense, .composure, .stamina]
        }
    }

    static func options(pitcher: Bool) -> [Archetype] {
        pitcher ? [.flame, .commandPitcher, .breakingPitcher, .crafty] : [.contactHitter, .powerHitter, .eyeHitter, .speedHitter]
    }
}

struct AttrGain: Codable, Identifiable {
    var attr: Attr
    var before: Double
    var after: Double
    var id: Int { attr.rawValue }
}

/// 한 주가 끝날 때 만들어지는 성장 결과
struct WeekReport: Codable, Identifiable {
    var id: Int
    var year: Int
    var week: Int
    var drills: [Drill]
    var gains: [AttrGain]
    var ovrBefore: Double
    var ovrAfter: Double
    var fatigueBefore: Double
    var fatigueAfter: Double
    var efficiency: Double          // 0~1.2 훈련 효율
    var coach: String
    var recommend: String
    var games: String
    var notes: [String]
}

struct Goal {
    var title: String
    var detail: String
    var progress: Double
}

extension SaveGame {
    static let weekLength = 6
    static let planSlots = 4

    var weekNumber: Int { world.day / SaveGame.weekLength + 1 }
    var weeksInSeason: Int { max(1, world.seasonDays / SaveGame.weekLength) }
    var dayInWeek: Int { world.day % SaveGame.weekLength }

    /// 이번 주 계획이 몸에 주는 부담(피로 합)
    static func planLoad(_ plan: [Drill]) -> Double { plan.reduce(0) { $0 + $1.load } }

    /// 예상 성장 효율(피로 기준)
    func efficiencyNow() -> Double {
        guard let u = user else { return 1 }
        return u.fatigue > 75 ? 0.5 : (u.fatigue > 55 ? 0.75 : (u.fatigue < 25 ? 1.1 : 1.0))
    }

    /// 한 주 훈련을 계산해 능력치에 반영하고 성장 결과를 남긴다.
    mutating func runWeeklyTraining() {
        guard var c = career else { return }
        var p = world.players[c.pid]
        let pitcher = p.isPitcher
        var plan = c.plan.filter { pitcher ? $0.forPitcher : $0.forBatter }
        if plan.isEmpty { plan = Drill.defaultPlan(pitcher: pitcher) }
        var rep = WeekReport(id: c.reportSeq + 1, year: world.year, week: max(1, world.day / SaveGame.weekLength), drills: plan, gains: [],
                             ovrBefore: p.ovr, ovrAfter: p.ovr, fatigueBefore: p.fatigue, fatigueAfter: p.fatigue,
                             efficiency: 0, coach: "", recommend: "",
                             games: (c.weekLine.pa + c.weekLine.bf > 0) ? Player.summary(c.weekLine, pitcher: pitcher) : "출전 없음", notes: [])
        c.reportSeq += 1
        c.weekLine = StatLine()

        if p.injury != nil {
            p.fatigue = clamp(p.fatigue - 10, 0, 100)
            rep.fatigueAfter = p.fatigue
            rep.coach = "지금은 재활이 먼저다. 서두르지 말자."
            rep.recommend = "부상에서 돌아올 때까지 훈련은 쉽니다."
            rep.notes = ["부상 재활 중 — 훈련을 쉬었습니다."]
            c.weekNote = rep.notes[0]
            world.players[c.pid] = p
            c.lastReport = rep
            c.ovrHistory.append(p.ovr)
            career = c
            return
        }

        let peak = p.growth.peakAge
        var ageF = 1.0
        if p.age > peak + 4 { ageF = 0.2 } else if p.age > peak { ageF = 0.45 }
        switch p.growth {
        case .early: ageF *= p.age <= 21 ? 1.25 : 0.85
        case .late: ageF *= p.age <= 23 ? 0.8 : 1.2
        case .balanced: break
        }
        let coach = p.teamID.map { world.teams[$0].coachRating + world.teams[$0].facility * 0.2 } ?? (50 + c.schoolEdge * 4)
        let gapF = clamp((p.hidden.potential - p.ovr) / 12, 0.12, 1.2)
        let trainer = c.trainerWeeks > 0 ? 1.2 : 1.0
        let condF = 0.9 + (p.confidence - 50) / 400
        let base = 0.62 * ageF * (0.6 + p.hidden.trainEff / 125) * (0.8 + p[.diligence] / 250) * (0.8 + coach / 300) * gapF * trainer * condF

        var before: [Attr: Double] = [:]
        for k in Attr.allCases { before[k] = p[k] }
        var effSum = 0.0
        var worked = 0
        var maxRisk = 0
        var r = SeededRNG(seed: SeededRNG.mix(world.seed, UInt64(world.year), UInt64(world.day), 6060))
        var counts: [Drill: Int] = [:]

        for d in plan {
            let fatigueF = p.fatigue > 75 ? 0.5 : (p.fatigue > 55 ? 0.75 : (p.fatigue < 25 ? 1.1 : 1.0))
            if d != .rest {
                // 같은 훈련을 되풀이하면 효과가 줄어든다
                let nth = counts[d, default: 0]
                counts[d] = nth + 1
                let repeatF = nth == 0 ? 1.0 : (nth == 1 ? 0.8 : 0.6)
                let wsum = d.targets.reduce(0) { $0 + $1.1 }
                // 한 번의 훈련이 주는 총 성장량은 비슷하게, 배분만 훈련마다 다르게
                let unit = base * fatigueF * repeatF * 1.45 / max(1, wsum)
                for (k, w) in d.targets {
                    var g = unit * w
                    if let a = c.archetype, a.attrs.contains(k) { g *= 1.35 }
                    if k == .durability || Attr.common.contains(k) { g *= 0.7 }
                    p[k] += g
                }
                // 기본기: 훈련을 하면 다른 능력치도 조금씩 오른다
                for k in p.relevantAttrs { p[k] += base * fatigueF * 0.03 }
                effSum += fatigueF * repeatF
                worked += 1
                maxRisk = max(maxRisk, d.risk)
                // 훈련 중 부상
                let riskP = Double(d.risk) * 0.004 * (p.fatigue > 70 ? 3.0 : (p.fatigue > 50 ? 1.5 : 0.6)) * (0.6 + p.hidden.injuryProne / 100)
                if p.injury == nil && r.chance(riskP) {
                    let days = r.int(5, 18)
                    p.injury = Injury(name: "훈련 중 근육 손상", daysLeft: days, severity: 1, total: days)
                    p.injuryLog.append("\(world.year)년 훈련 중 근육 손상 (\(days)일)")
                    rep.notes.append("\(d.label) 도중 다쳤습니다. \(days)일 결장.")
                }
            }
            p.fatigue = clamp(p.fatigue + d.load, 0, 100)
        }

        if let alt = p.altPos {
            p.altProf = min(100, p.altProf + 5)
            if p.altProf >= 100 {
                let old = p.pos
                p.pos = alt
                p.altPos = nil
                p.altProf = 0
                rep.notes.append("\(old.label)에서 \(alt.label)(으)로 포지션을 바꿨습니다.")
                world.players[c.pid] = p
                career = c
                mark("\(old.label)에서 \(alt.label)(으)로 포지션을 바꿨습니다.")
                c = career ?? c
                if let tid = p.teamID { world.autoLineup(tid) }
            }
        }

        var gains: [AttrGain] = []
        for k in p.relevantAttrs {
            let b = before[k] ?? p[k]
            if p[k] - b >= 0.05 { gains.append(AttrGain(attr: k, before: b, after: p[k])) }
        }
        gains.sort { ($0.after - $0.before) > ($1.after - $1.before) }
        rep.gains = Array(gains.prefix(8))
        rep.ovrAfter = p.ovr
        rep.fatigueAfter = p.fatigue
        rep.efficiency = worked > 0 ? effSum / Double(worked) : 0

        // 코치 평가와 다음 훈련 추천
        let delta = rep.ovrAfter - rep.ovrBefore
        if worked == 0 {
            rep.coach = "푹 쉬었구나. 다음 주에는 몸을 움직여 보자."
        } else if rep.efficiency < 0.7 {
            rep.coach = "몸이 무거워 보인다. 지친 상태의 훈련은 절반도 남지 않는다."
        } else if delta >= 0.5 {
            rep.coach = "이번 주 훈련 내용이 아주 좋았다. 이 흐름을 이어 가자."
        } else if gapF <= 0.2 {
            rep.coach = "기량이 거의 완성 단계다. 이제는 유지와 경기 감각이 중요하다."
        } else if ageF < 0.5 {
            rep.coach = "예전만큼 빠르게 늘지는 않는다. 몸 관리에 더 신경 쓰자."
        } else {
            rep.coach = "꾸준히 쌓이고 있다. 약점을 하나씩 지워 나가자."
        }
        if p.fatigue > 65 {
            rep.recommend = "피로가 높습니다. 다음 주에는 휴식이나 유연성 훈련을 넣으세요."
        } else if let weak = p.coreAttrs.min(by: { p[$0] < p[$1] }), let d = Drill.allCases.first(where: { dr in
            (pitcher ? dr.forPitcher : dr.forBatter) && dr.targets.first?.0 == weak }) {
            rep.recommend = "가장 약한 \(weak.label)을(를) 보완할 \(d.label)을(를) 추천합니다."
        } else {
            rep.recommend = "지금 계획을 유지해도 좋습니다."
        }

        if c.trainerWeeks > 0 { c.trainerWeeks -= 1 }
        c.chem += (50 + p[.teamwork] * 0.3 - c.chem) * 0.04
        c.weekNote = worked == 0 ? "휴식 주간 · 피로 \(Int(rep.fatigueBefore)) → \(Int(rep.fatigueAfter))"
            : "훈련 \(worked)회 → 종합 \(String(format: "%+.2f", delta))"
        world.players[c.pid] = p
        c.lastReport = rep
        c.ovrHistory.append(p.ovr)
        if c.ovrHistory.count > 400 { c.ovrHistory.removeFirst(c.ovrHistory.count - 400) }

        // 성장 방향 선택 시점
        if c.archetype == nil && !c.archetypeOffered && p.ovr >= 52 {
            c.archetypeOffered = true
            c.archetypeReady = true
        }
        // 인생 이벤트
        if c.pending == nil {
            var e = SeededRNG(seed: SeededRNG.mix(world.seed, UInt64(world.year), UInt64(world.day), 7070))
            if e.chance(0.38) { c.pending = SaveGame.rollEvent(p, c, rng: &e) }
        }
        career = c
    }

    mutating func chooseArchetype(_ a: Archetype) {
        guard var c = career else { return }
        c.archetype = a
        c.archetypeReady = false
        career = c
        mark("성장 방향을 '\(a.label)'(으)로 정했습니다.")
    }

    /// 코치가 본 잠재력(정확한 값은 공개하지 않는다)
    var potentialEstimate: String {
        guard let u = user else { return "-" }
        let lo = Grade.of(u.hidden.potential - 6).rawValue
        let hi = Grade.of(u.hidden.potential + 4).rawValue
        return lo == hi ? "\(hi)급" : "\(lo)~\(hi)급"
    }

    /// 지금 단계의 목표
    var goal: Goal? {
        guard let c = career, let u = user else { return nil }
        func prog(_ v: Double, _ from: Double, _ to: Double) -> Double { clamp((v - from) / max(1, to - from), 0, 1) }
        switch c.stage {
        case .highSchool:
            if c.stageYear == 1 { return Goal(title: "주전 경쟁에서 이기기", detail: "종합 능력치 40을 넘겨 주전을 굳히세요", progress: prog(u.ovr, 25, 40)) }
            if c.stageYear == 2 { return Goal(title: "스카우트의 눈에 들기", detail: "종합 48 이상이면 프로 스카우트가 주목합니다", progress: prog(u.ovr, 35, 48)) }
            return Goal(title: "프로 지명 받기", detail: "드래프트 전까지 종합 55를 목표로", progress: prog(u.ovr, 40, 55))
        case .college:
            return Goal(title: "드래프트 재도전", detail: "대학 무대에서 종합 58 이상으로 성장하세요", progress: prog(u.ovr, 42, 58))
        case .independent:
            return Goal(title: "프로 구단의 부름 받기", detail: "독립리그에서 종합 58 이상을 증명하세요", progress: prog(u.ovr, 45, 58))
        case .pro:
            if !world.userActive { return Goal(title: "1군 승격", detail: "2군에서 실력을 쌓아 1군 자리를 차지하세요", progress: prog(u.ovr, 50, 64)) }
            if u.ovr < 72 { return Goal(title: "주전 굳히기", detail: "종합 72 이상이면 리그 상위권 선수입니다", progress: prog(u.ovr, 60, 72)) }
            if u.awards.isEmpty { return Goal(title: "첫 개인 타이틀", detail: "시즌 수상에 도전하세요", progress: prog(u.ovr, 70, 82)) }
            return Goal(title: "전설로 남기", detail: "명예의 전당을 향해 기록을 쌓으세요", progress: prog(Double(u.awards.count), 0, 8))
        case .staff:
            return Goal(title: "지도자로 인정받기", detail: "평판을 쌓아 더 큰 자리에 도전하세요", progress: prog(c.reputation, 20, 80))
        }
    }
}

extension Player {
    /// 포지션의 핵심 능력치
    var coreAttrs: [Attr] {
        isPitcher ? [.velocity, .control, .stuff, .breaking, .stamina, .gameSense]
            : [.contact, .power, .eye, .speed, .fielding, .arm]
    }
}
