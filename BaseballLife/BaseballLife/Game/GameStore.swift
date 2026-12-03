import SwiftUI
import Observation

// MARK: - 결과 타입

struct TrainingResult: Identifiable {
    enum Kind { case success, great, fail, guarded }
    let id = UUID()
    let skill: Skill
    let delta: Int
    let kind: Kind
}

struct StatItem: Identifiable {
    let name: String
    let value: String
    var id: String { name }
}

/// 한 분기가 끝난 시점의 누적 기록
struct QuarterStat: Identifiable {
    let index: Int            // 1...4
    let form: Int             // -1 부진, 0 무난, 1 상승세
    let items: [StatItem]
    var id: Int { index }
}

struct SeasonResult: Identifiable {
    let id = UUID()
    var playerName: String
    var age: Int
    var league: League
    var grade: Grade
    var statLine: String
    var quarters: [QuarterStat] = []
    var awards: [String] = []
    var movement: String = ""
    var movedUp: Bool? = nil          // true 승격, false 강등, nil 유지
    var newLeague: League
    var nextSalary: Int = 0
    var signingBonus: Int = 0
    var stars: Int = 0
    var event: String? = nil
    var agingNote: String? = nil
    var offer: League? = nil          // 미국 진출 제안
    var retired: Legend? = nil
}

struct PullResult: Identifiable {
    let id = UUID()
    let coach: Coach
    let isNew: Bool
    let level: Int
    let refund: Int
}

struct PlayerRef: Identifiable, Hashable {
    let id: UUID
}

struct Bonuses {
    var successAll = 0
    var successSkill = [Int](repeating: 0, count: 6)
    var gainAll = 0
    var gainSkill = [Int](repeating: 0, count: 6)
    var failGuard = 0
    var great = 0
    var extra = 0
    var salary = 0
    var star = 0
    var aging = 0
    var season = 0
}

enum AppTab: Int {
    case locker, scout, home, coach, hall
}

// MARK: - 스토어

@Observable
final class GameStore {
    private static let saveKey = "baseballlife.state.v1"

    var state: GameState
    var tab: AppTab = .home
    var activeCareer: PlayerRef? = nil
    /// 화면 캡처용 데모 모드(디버그 빌드 + 실행 인자 -screenshotScreen)에서는 저장하지 않는다
    @ObservationIgnored private var persist = true
    @ObservationIgnored var demoScreen: String? = nil

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.saveKey),
           let decoded = try? JSONDecoder().decode(GameState.self, from: data) {
            state = decoded
        } else {
            state = GameState()
        }
        if state.prospects.isEmpty {
            state.prospects = (0..<3).map { _ in Self.makeProspect() }
            save()
        }
        #if DEBUG
        if let screen = UserDefaults.standard.string(forKey: "screenshotScreen") { applyDemo(screen) }
        #endif
    }

    #if DEBUG
    private func applyDemo(_ screen: String) {
        persist = false
        demoScreen = screen
        func make(_ name: String, _ pos: Position, _ pot: Grade, _ age: Int, _ league: League, _ club: String,
                  _ base: Int, _ salary: Int, _ left: Int, _ no: Int) -> Player {
            let offs = [6, -3, 2, -5, 4, 0]
            var p = Player(name: name, position: pos, potential: pot, club: club,
                           skills: (0..<6).map { base + offs[$0] }, trainingLeft: left, backNumber: no)
            p.age = age; p.league = league; p.salary = salary
            return p
        }
        var s = GameState()
        s.teamName = "드림 아카데미"
        s.logoSymbol = 1
        s.stars = 2480
        var ace = make("한도윤", .starter, .s, 24, .kbo, "서울 썬더스", 74, 68000, 5, 18)
        ace.careerEarnings = 152000
        ace.allStar = 1
        ace.history = [
            SeasonRecord(age: 19, league: .highSchool, club: "한빛고", grade: .a, statLine: "9승 2패 · ERA 2.31 · 121탈삼진", salary: 0, note: ""),
            SeasonRecord(age: 21, league: .futures, club: "서울 썬더스", grade: .s, statLine: "14승 4패 · ERA 2.68 · 152탈삼진", salary: 4200, note: "🏅 리그 최우수선수"),
            SeasonRecord(age: 23, league: .kbo, club: "서울 썬더스", grade: .a, statLine: "13승 7패 · ERA 3.12 · 168탈삼진", salary: 42000, note: "🌟 올스타"),
        ]
        s.players = [
            ace,
            make("강준혁", .outfielder, .a, 28, .major, "LA 선셋츠", 86, 1520000, 12, 7),
            make("윤시우", .closer, .b, 21, .futures, "부산 웨이브즈", 50, 3600, 0, 41),
            make("박지호", .infielder, .c, 17, .highSchool, "미르고", 29, 0, 12, 3),
        ]
        s.coaches = [OwnedCoach(id: "s1", level: 2, copies: 2), OwnedCoach(id: "a3"), OwnedCoach(id: "a1", level: 3, copies: 3),
                     OwnedCoach(id: "b3"), OwnedCoach(id: "c1"), OwnedCoach(id: "d4"), OwnedCoach(id: "e2")]
        s.equipped = ["s1", "a3", "a1"]
        s.legends = [
            Legend(name: "최성민", position: .catcher, careerGrade: .a, peakOverall: 88, bestLeague: .major, seasons: 21,
                   earnings: 9_800_000, mvp: 1, allStar: 6, retiredAge: 38, summary: "38세에 스스로 은퇴를 선언했다."),
            Legend(name: "이동욱", position: .reliever, careerGrade: .c, peakOverall: 66, bestLeague: .kbo, seasons: 12,
                   earnings: 310_000, mvp: 0, allStar: 0, retiredAge: 31, summary: "퓨처스리그에서 방출 통보를 받고 유니폼을 벗었다."),
        ]
        s.prospects = (0..<3).map { _ in Self.makeProspect() }
        state = s
        switch screen {
        case "locker": tab = .locker
        case "scout": tab = .scout
        case "coach", "pull": tab = .coach
        case "hall": tab = .hall
        case "career", "season", "quarter": activeCareer = PlayerRef(id: ace.id)
        default: tab = .home
        }
    }
    #endif

    func save() {
        guard persist else { return }
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: Self.saveKey)
        }
    }

    func resetAll() {
        state = GameState()
        state.prospects = (0..<3).map { _ in Self.makeProspect() }
        activeCareer = nil
        save()
    }

    // MARK: 조회

    func player(_ id: UUID) -> Player? { state.players.first { $0.id == id } }

    var pitchers: [Player] { state.players.filter { $0.role == .pitcher } }
    var hitters: [Player] { state.players.filter { $0.role == .hitter } }
    var totalSalary: Int { state.players.reduce(0) { $0 + $1.salary } }
    var averageOverall: Int {
        state.players.isEmpty ? 0 : state.players.reduce(0) { $0 + $1.overall } / state.players.count
    }

    var bonuses: Bonuses {
        var b = Bonuses()
        for id in state.equipped {
            guard let c = GameData.coach(id), let o = state.coaches.first(where: { $0.id == id }) else { continue }
            let v = c.value(level: o.level)
            switch c.effect {
            case .successAll: b.successAll += v
            case .successSkill(let s, _): b.successSkill[s.rawValue] += v
            case .gainSkill(let s, _): b.gainSkill[s.rawValue] += v
            case .gainAll: b.gainAll += v
            case .failGuard: b.failGuard += v
            case .greatChance: b.great += v
            case .extraTraining: b.extra += v
            case .salaryBonus: b.salary += v
            case .starBonus: b.star += v
            case .agingSlow: b.aging += v
            case .seasonBoost: b.season += v
            }
        }
        b.failGuard = min(b.failGuard, 90)
        b.aging = min(b.aging, 90)
        return b
    }

    var trainingPerYear: Int { GameData.baseTraining + bonuses.extra }

    // MARK: 팀

    func setTeam(name: String, symbol: Int, color: Int) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { state.teamName = String(trimmed.prefix(12)) }
        state.logoSymbol = symbol
        state.logoColor = color
        save()
    }

    // MARK: 출석 보너스

    private var todayKey: String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    var canClaimDaily: Bool { state.lastDaily != todayKey }
    static let dailyStars = 150

    func claimDaily() {
        guard canClaimDaily else { return }
        state.lastDaily = todayKey
        state.stars += Self.dailyStars
        save()
    }

    // MARK: 스카우트

    static func potentialCap(_ g: Grade) -> Int {
        switch g {
        case .s: return 99
        case .a: return 96
        case .b: return 92
        case .c: return 88
        case .d: return 84
        case .e: return 80
        }
    }

    static func makeProspect() -> Player {
        let position = Position.allCases.randomElement() ?? .starter
        let potential = GameData.roll(GameData.potentialRates)
        let base = 20 + potential.rawValue * 2
        var skills = (0..<6).map { _ in base + Int.random(in: 0...14) }
        // 포지션 특기 하나는 조금 높게
        let favorite: Skill
        switch position {
        case .starter: favorite = .physical
        case .reliever: favorite = .technique
        case .closer: favorite = .power
        case .catcher: favorite = .defense
        case .infielder: favorite = .accuracy
        case .outfielder: favorite = .power
        }
        skills[favorite.rawValue] += 6
        return Player(
            name: GameData.randomName(),
            position: position,
            potential: potential,
            club: GameData.highSchools.randomElement() ?? "한빛고",
            skills: skills,
            trainingLeft: GameData.baseTraining,
            backNumber: Int.random(in: 1...99)
        )
    }

    var rosterFull: Bool { state.players.count >= GameData.maxRoster }

    @discardableResult
    func recruit(_ prospectID: UUID) -> UUID? {
        guard !rosterFull, let idx = state.prospects.firstIndex(where: { $0.id == prospectID }) else { return nil }
        var p = state.prospects[idx]
        p.trainingLeft = trainingPerYear
        state.prospects[idx] = Self.makeProspect()
        state.players.append(p)
        save()
        return p.id
    }

    func refreshProspects() -> Bool {
        guard state.stars >= GameData.scoutRefreshCost else { return false }
        state.stars -= GameData.scoutRefreshCost
        state.prospects = (0..<3).map { _ in Self.makeProspect() }
        save()
        return true
    }

    // MARK: 훈련

    func successChance(for player: Player, skill: Skill) -> Int {
        let b = bonuses
        let raw = 92.0 - Double(player.skill(skill)) * 0.55
        let total = Int(raw.rounded()) + b.successAll + b.successSkill[skill.rawValue]
        return max(15, min(97, total))
    }

    var greatChance: Int { min(60, 8 + bonuses.great) }

    func train(_ playerID: UUID, skill: Skill) -> TrainingResult? {
        guard let idx = state.players.firstIndex(where: { $0.id == playerID }) else { return nil }
        var p = state.players[idx]
        guard p.trainingLeft > 0 else { return nil }
        let b = bonuses
        let cap = Self.potentialCap(p.potential)
        let current = p.skills[skill.rawValue]
        p.trainingLeft -= 1

        let result: TrainingResult
        if Int.random(in: 0..<100) < successChance(for: p, skill: skill) {
            let potentialBonus = p.potential >= .s ? 2 : (p.potential >= .b ? 1 : 0)
            var gain = Int.random(in: 2...5) + potentialBonus + b.gainAll + b.gainSkill[skill.rawValue]
            let isGreat = Int.random(in: 0..<100) < greatChance
            if isGreat { gain *= 2 }
            let next = min(cap, current + gain)
            p.skills[skill.rawValue] = next
            result = TrainingResult(skill: skill, delta: next - current, kind: isGreat ? .great : .success)
        } else if Int.random(in: 0..<100) < b.failGuard {
            result = TrainingResult(skill: skill, delta: 0, kind: .guarded)
        } else {
            let next = max(1, current - Int.random(in: 1...3))
            p.skills[skill.rawValue] = next
            result = TrainingResult(skill: skill, delta: next - current, kind: .fail)
        }
        state.players[idx] = p
        save()
        return result
    }

    // MARK: 연봉

    func salaryFor(league: League, overall: Int, grade: Grade) -> Int {
        var base: Double
        switch league {
        case .highSchool: return 0
        case .futures: base = Double(min(6000, 3000 + max(0, overall - 40) * 60))
        case .kbo:
            let f = Double(max(0, overall - 55))
            base = 5000 + f * f * 150
        case .singleA: base = Double(2400 + max(0, overall - 50) * 40)
        case .doubleA: base = Double(3600 + max(0, overall - 55) * 50)
        case .tripleA: base = Double(6000 + max(0, overall - 60) * 120)
        case .major:
            let f = Double(max(0, overall - 76))
            base = 100000 + f * f * 14000
        }
        if league.isTop {
            let mult: Double
            switch grade {
            case .s: mult = 1.4
            case .a: mult = 1.2
            case .b: mult = 1.0
            case .c: mult = 0.9
            case .d: mult = 0.8
            case .e: mult = 0.7
            }
            base *= mult
        }
        base *= Double(100 + bonuses.salary) / 100.0
        return Int(base / 100.0) * 100
    }

    // MARK: 시즌 진행

    private static func gamesPerQuarter(_ league: League) -> Int {
        switch league {
        case .highSchool: return 8
        case .futures: return 25
        case .kbo: return 36
        case .singleA: return 33
        case .doubleA: return 34
        case .tripleA: return 36
        case .major: return 40
        }
    }

    private static func rate3(_ v: Double) -> String {
        let s = String(format: "%.3f", max(0, v))
        return s.hasPrefix("0") ? String(s.dropFirst()) : s
    }

    /// 시즌을 4분기로 나눠 누적 기록을 만든다. t(0~1)가 높을수록 좋은 성적.
    private func simulateSeason(for p: Player, league: League, t: Double) -> (quarters: [QuarterStat], line: String) {
        func r(_ v: Double) -> Int { Int(v.rounded()) }
        let gq = Self.gamesPerQuarter(league)
        let acc = Double(p.skill(.accuracy)), pow = Double(p.skill(.power))
        let tech = Double(p.skill(.technique)), phys = Double(p.skill(.physical))
        var quarters: [QuarterStat] = []
        var line = ""

        if p.role == .hitter {
            var g = 0, ab = 0, h = 0, hr = 0, bb = 0, d2 = 0, rbi = 0, sb = 0
            for q in 1...4 {
                let swing = Double.random(in: -0.16...0.16)
                let tq = max(-0.1, min(1.15, t + swing))
                let abq = r(Double(gq) * Double.random(in: 3.5...3.9))
                let hq = r(Double(abq) * (0.200 + tq * 0.125 + acc * 0.0003))
                let hrq = min(hq, max(0, r(pow / 100.0 * 46 * (0.35 + tq * 0.75) * Double(gq) / 144.0)))
                let bbq = max(0, r(Double(abq) * (0.05 + tech / 100.0 * 0.08 + tq * 0.03)))
                g += gq; ab += abq; h += hq; hr += hrq; bb += bbq
                d2 += r(Double(hq - hrq) * 0.22)
                rbi += max(0, r(Double(hrq) * 2.2 + Double(gq) * (0.12 + tq * 0.25)))
                sb += max(0, r(phys / 100.0 * 42 * (0.3 + tq * 0.7) * Double(gq) / 144.0))
                let avg = Double(h) / Double(max(ab, 1))
                let obp = Double(h + bb) / Double(max(ab + bb, 1))
                let slg = Double(h + d2 + 3 * hr) / Double(max(ab, 1))
                quarters.append(QuarterStat(index: q, form: swing > 0.07 ? 1 : (swing < -0.07 ? -1 : 0), items: [
                    StatItem(name: "타율", value: Self.rate3(avg)),
                    StatItem(name: "홈런", value: "\(hr)"),
                    StatItem(name: "타점", value: "\(rbi)"),
                    StatItem(name: "출루율", value: Self.rate3(obp)),
                    StatItem(name: "장타율", value: Self.rate3(slg)),
                    StatItem(name: "OPS", value: Self.rate3(obp + slg)),
                    StatItem(name: "안타", value: "\(h)"),
                    StatItem(name: "도루", value: "\(sb)"),
                    StatItem(name: "경기", value: "\(g)"),
                ]))
                line = "타율 \(Self.rate3(avg)) · \(hr)홈런 · \(rbi)타점 · OPS \(Self.rate3(obp + slg))"
            }
        } else {
            let isStarter = p.position == .starter
            let eraBase = isStarter ? 5.9 : (p.position == .closer ? 5.2 : 5.6)
            var g = 0, w = 0, l = 0, sv = 0, k = 0
            var ip = 0.0, er = 0.0, runners = 0.0
            for q in 1...4 {
                let swing = Double.random(in: -0.16...0.16)
                let tq = max(-0.1, min(1.15, t + swing))
                let apps = isStarter ? max(2, gq / 5) : max(3, r(Double(gq) * 0.42))
                let ipq = isStarter ? Double(apps) * (4.3 + tq * 2.4) : Double(apps) * 1.05
                let eraq = max(0.9, eraBase - tq * 3.75 + Double.random(in: -0.3...0.3))
                g += apps; ip += ipq; er += ipq * eraq / 9.0
                runners += ipq * max(0.8, 1.75 - tq * 0.75)
                k += max(0, r(ipq * (4.5 + tq * 3.5 + pow * 0.03) / 9.0))
                if isStarter {
                    w += max(0, r(Double(apps) * (0.18 + tq * 0.5)))
                    l += max(0, r(Double(apps) * (0.52 - tq * 0.38)))
                } else {
                    sv += max(0, r(Double(apps) * (p.position == .closer ? 0.2 + tq * 0.6 : 0.1 + tq * 0.55)))
                }
                let era = String(format: "%.2f", er * 9.0 / max(ip, 1))
                let whip = String(format: "%.2f", runners / max(ip, 1))
                var items: [StatItem] = []
                if isStarter {
                    items.append(StatItem(name: "승", value: "\(w)"))
                    items.append(StatItem(name: "패", value: "\(l)"))
                    line = "\(w)승 \(l)패 · ERA \(era) · \(k)탈삼진"
                } else {
                    let label = p.position == .closer ? "세이브" : "홀드"
                    items.append(StatItem(name: label, value: "\(sv)"))
                    line = "\(sv)\(label) · ERA \(era) · \(k)탈삼진"
                }
                items.append(StatItem(name: "평균자책", value: era))
                items.append(StatItem(name: "탈삼진", value: "\(k)"))
                items.append(StatItem(name: "이닝", value: "\(r(ip))"))
                items.append(StatItem(name: "WHIP", value: whip))
                items.append(StatItem(name: isStarter ? "선발" : "등판", value: "\(g)"))
                quarters.append(QuarterStat(index: q, form: swing > 0.07 ? 1 : (swing < -0.07 ? -1 : 0), items: items))
            }
        }
        return (quarters, line)
    }

    private static func grade(forDiff diff: Int) -> Grade {
        switch diff {
        case 14...: return .s
        case 7..<14: return .a
        case 1..<7: return .b
        case -6..<1: return .c
        case -13 ..< -6: return .d
        default: return .e
        }
    }

    private func careerScore(_ p: Player) -> Int {
        p.history.reduce(0) { $0 + $1.grade.points * $1.league.weight }
    }

    private func makeLegend(_ p: Player, peak: Int, reason: String) -> Legend {
        let score = careerScore(p)
        let g: Grade
        switch score {
        case 1000...: g = .s
        case 600..<1000: g = .a
        case 350..<600: g = .b
        case 180..<350: g = .c
        case 70..<180: g = .d
        default: g = .e
        }
        let best = p.history.map { $0.league }.max { $0.weight < $1.weight } ?? p.league
        return Legend(
            name: p.name, position: p.position, careerGrade: g, peakOverall: peak,
            bestLeague: best, seasons: p.history.count, earnings: p.careerEarnings,
            mvp: p.mvp, allStar: p.allStar, retiredAge: p.age, summary: reason
        )
    }

    private func peakOverall(_ p: Player) -> Int { max(p.overall, peaks[p.id] ?? 0) }
    private var peaks: [UUID: Int] {
        get {
            guard let d = UserDefaults.standard.dictionary(forKey: "baseballlife.peaks") as? [String: Int] else { return [:] }
            var out: [UUID: Int] = [:]
            for (k, v) in d { if let u = UUID(uuidString: k) { out[u] = v } }
            return out
        }
        set {
            var d: [String: Int] = [:]
            for (k, v) in newValue { d[k.uuidString] = v }
            UserDefaults.standard.set(d, forKey: "baseballlife.peaks")
        }
    }

    /// 한 시즌을 치르고 결과를 돌려준다.
    func playSeason(_ playerID: UUID) -> SeasonResult? {
        guard let idx = state.players.firstIndex(where: { $0.id == playerID }) else { return nil }
        var p = state.players[idx]
        let b = bonuses
        let league = p.league
        let ovr = p.overall

        // 최고 능력치 기록
        var pk = peaks
        pk[p.id] = max(pk[p.id] ?? 0, ovr)
        peaks = pk

        // 성적
        let mentalAdj = (p.skill(.mental) - 50) / 12
        let diff = ovr - league.requirement + Int.random(in: -9...9) + b.season + mentalAdj
        let grade = Self.grade(forDiff: diff)
        let t = Double(diff + 16) / 34.0
        let sim = simulateSeason(for: p, league: league, t: t)
        let line = sim.line

        var result = SeasonResult(playerName: p.name, age: p.age, league: league, grade: grade,
                                  statLine: line, newLeague: league)
        result.quarters = sim.quarters

        // 수상
        if league.isTop {
            if grade == .s { p.mvp += 1; p.allStar += 1; result.awards.append("🏆 리그 MVP"); result.awards.append("🌟 올스타") }
            else if grade == .a { p.allStar += 1; result.awards.append("🌟 올스타") }
        } else if grade == .s {
            result.awards.append(league == .highSchool ? "🏅 전국대회 최우수선수" : "🏅 리그 최우수선수")
        }

        // 올해 연봉 정산 + 기록
        p.careerEarnings += p.salary
        p.history.append(SeasonRecord(age: p.age, league: league, club: p.club, grade: grade,
                                      statLine: line, salary: p.salary, note: result.awards.joined(separator: " ")))

        // 스타 보상
        let stars = (grade.points * 4 + league.weight * 3) * (100 + b.star) / 100
        result.stars = stars
        state.stars += stars

        // 이동
        var newLeague = league
        var released = false
        var releaseReason = ""
        func promoteReady(_ next: League) -> Bool {
            grade >= .a || (grade == .b && ovr >= next.requirement + 2)
        }

        switch league {
        case .highSchool:
            if p.age >= 19 {
                p.club = GameData.koreanClubs.randomElement() ?? "서울 썬더스"
                if ovr >= 58 {
                    newLeague = .kbo; result.signingBonus = 50000
                    result.movement = "신인 드래프트 전체 1순위! \(p.club) 입단, 곧바로 1군 합류"
                } else if ovr >= 50 {
                    newLeague = .futures; result.signingBonus = 30000
                    result.movement = "신인 드래프트 1라운드 지명! \(p.club) 입단"
                } else if ovr >= 42 {
                    newLeague = .futures; result.signingBonus = 10000
                    result.movement = "신인 드래프트 \(Int.random(in: 2...4))라운드 지명, \(p.club) 입단"
                } else if ovr >= 34 {
                    newLeague = .futures; result.signingBonus = 5000
                    result.movement = "신인 드래프트 \(Int.random(in: 6...10))라운드 지명, \(p.club) 입단"
                } else {
                    newLeague = .futures; result.signingBonus = 1000
                    result.movement = "지명은 받지 못했지만 \(p.club)와 육성선수 계약!"
                }
                result.movedUp = true
                p.careerEarnings += result.signingBonus
            } else {
                result.movement = "한 학년 진급! 고\(min(3, p.age - 15))이 됩니다"
            }
        case .futures:
            if promoteReady(.kbo) {
                newLeague = .kbo; result.movedUp = true; p.strikes = 0
                result.movement = "1군 콜업! KBO리그 무대에 섭니다"
            } else if grade == .e || (grade == .d && p.age >= 30) {
                p.strikes += 1
                if p.strikes >= 2 {
                    released = true
                    releaseReason = "퓨처스리그에서 방출 통보를 받고 유니폼을 벗었다."
                } else {
                    result.movement = "⚠️ 방출 경고! 다음 시즌에도 부진하면 팀을 떠나야 합니다"
                }
            } else {
                result.movement = "퓨처스리그에서 한 시즌 더 담금질"
            }
        case .kbo:
            if grade >= .a {
                if grade == .s { result.offer = ovr >= 76 ? .tripleA : .doubleA }
                else { result.offer = ovr >= 70 ? .doubleA : .singleA }
                result.movement = "미국 구단 스카우트가 찾아왔습니다!"
            } else if grade == .e {
                newLeague = .futures; result.movedUp = false
                result.movement = "부진으로 2군(퓨처스리그) 강등…"
            } else {
                result.movement = "KBO리그 1군 잔류"
            }
        case .singleA:
            if promoteReady(.doubleA) {
                newLeague = .doubleA; result.movedUp = true; p.strikes = 0
                result.movement = "더블A 승격!"
            } else if grade == .e {
                p.strikes += 1
                if p.strikes >= 2 {
                    p.strikes = 0
                    p.club = GameData.koreanClubs.randomElement() ?? "서울 썬더스"
                    newLeague = ovr >= League.kbo.requirement - 2 ? .kbo : .futures
                    result.movedUp = false
                    result.movement = "미국 도전을 마치고 국내 복귀, \(p.club) 입단"
                } else {
                    result.movement = "⚠️ 방출 경고! 다음 시즌이 마지막 기회입니다"
                }
            } else {
                result.movement = "싱글A에서 한 시즌 더"
            }
        case .doubleA:
            if promoteReady(.tripleA) {
                newLeague = .tripleA; result.movedUp = true
                result.movement = "트리플A 승격! 빅리그가 눈앞입니다"
            } else if grade == .e {
                newLeague = .singleA; result.movedUp = false
                result.movement = "싱글A로 강등…"
            } else {
                result.movement = "더블A 잔류"
            }
        case .tripleA:
            if promoteReady(.major) {
                newLeague = .major; result.movedUp = true
                result.movement = "🎉 메이저리그 콜업! 꿈의 무대에 섭니다"
            } else if grade == .e {
                newLeague = .doubleA; result.movedUp = false
                result.movement = "더블A로 강등…"
            } else {
                result.movement = "트리플A 잔류"
            }
        case .major:
            if grade == .e {
                newLeague = .tripleA; result.movedUp = false
                result.movement = "마이너리그(트리플A) 강등…"
            } else {
                result.movement = "메이저리그 로스터 잔류"
            }
        }

        // 비시즌 사건
        if !released, Int.random(in: 0..<100) < 35 {
            let cap = Self.potentialCap(p.potential)
            func bump(_ s: Skill, _ d: Int) { p.skills[s.rawValue] = max(1, min(cap, p.skills[s.rawValue] + d)) }
            switch Int.random(in: 0..<8) {
            case 0:
                let s = Skill.allCases.randomElement() ?? .power
                bump(s, 3); result.event = "비시즌 개인 훈련에서 새 폼을 찾았다! \(s.name(for: p.role)) +3"
            case 1:
                bump(.physical, -3); result.event = "가벼운 부상으로 재활에 시간을 썼다. \(Skill.physical.name(for: p.role)) -3"
            case 2:
                bump(.mental, 3); result.event = "팬들의 응원 편지에 힘을 얻었다. 멘탈 +3"
            case 3:
                bump(.mental, -2); result.event = "슬럼프 걱정에 잠을 설쳤다… 멘탈 -2"
            case 4:
                bump(.technique, 4); result.event = "선배에게 비법을 전수받았다! \(Skill.technique.name(for: p.role)) +4"
            case 5:
                bump(.power, 3); result.event = "웨이트 트레이닝에 눈을 떴다. \(Skill.power.name(for: p.role)) +3"
            case 6:
                bump(.defense, 3); result.event = "수비 특훈 캠프에 참가했다. 수비 +3"
            default:
                state.stars += 30; result.stars += 30; result.event = "국가대표 상비군에 뽑혔다! 스타 +30"
            }
        }

        // 나이
        p.age += 1
        if !released, p.age >= 33 {
            let maxLoss = (p.age - 31) / 2 + 1
            var lost = 0
            for i in 0..<p.skills.count {
                if Int.random(in: 0..<100) < b.aging { continue }
                let loss = Int.random(in: 0...maxLoss)
                p.skills[i] = max(1, p.skills[i] - loss)
                lost += loss
            }
            if lost > 0 { result.agingNote = "세월의 흐름… 능력치 합계 -\(lost)" }
        }
        if !released, p.age >= 41 {
            released = true
            releaseReason = "마흔까지 그라운드를 지킨 뒤 박수 속에 은퇴했다."
        }

        if released {
            let legend = makeLegend(p, peak: peakOverall(p), reason: releaseReason)
            let bonus = legend.careerGrade.points * 30
            state.stars += bonus
            result.stars += bonus
            result.retired = legend
            result.movement = releaseReason
            state.legends.insert(legend, at: 0)
            state.players.remove(at: idx)
            save()
            return result
        }

        // 다음 시즌 준비
        if newLeague != league, newLeague.isUS != league.isUS, newLeague.isUS {
            p.club = GameData.usClubs.randomElement() ?? "뉴욕 스카이라이너스"
        }
        p.league = newLeague
        p.salary = salaryFor(league: newLeague, overall: p.overall, grade: grade)
        p.trainingLeft = trainingPerYear
        result.newLeague = newLeague
        result.nextSalary = p.salary
        state.players[idx] = p
        save()
        return result
    }

    /// KBO에서 받은 미국 진출 제안을 수락
    func acceptOffer(_ playerID: UUID, league: League) {
        guard let idx = state.players.firstIndex(where: { $0.id == playerID }) else { return }
        var p = state.players[idx]
        p.league = league
        p.club = GameData.usClubs.randomElement() ?? "뉴욕 스카이라이너스"
        p.strikes = 0
        p.salary = salaryFor(league: league, overall: p.overall, grade: .b)
        state.players[idx] = p
        save()
    }

    /// 자진 은퇴
    @discardableResult
    func retire(_ playerID: UUID) -> Legend? {
        guard let idx = state.players.firstIndex(where: { $0.id == playerID }) else { return nil }
        let p = state.players[idx]
        let legend = makeLegend(p, peak: peakOverall(p), reason: "\(p.age)세에 스스로 은퇴를 선언했다.")
        state.stars += legend.careerGrade.points * 30
        state.legends.insert(legend, at: 0)
        state.players.remove(at: idx)
        save()
        return legend
    }

    // MARK: 코치 뽑기

    func canPull(_ count: Int) -> Bool {
        state.stars >= (count >= 10 ? GameData.pullTenCost : GameData.pullCost * count)
    }

    func pull(_ count: Int) -> [PullResult] {
        guard canPull(count) else { return [] }
        state.stars -= (count >= 10 ? GameData.pullTenCost : GameData.pullCost * count)
        var results: [PullResult] = []
        for i in 0..<count {
            var grade = GameData.roll(GameData.pullRates)
            // 10회 뽑기: 마지막 한 장은 B등급 이상 보장
            if count >= 10, i == count - 1, grade < .b, !results.contains(where: { $0.coach.grade >= .b }) {
                grade = .b
            }
            let pool = GameData.coaches.filter { $0.grade == grade }
            guard let coach = pool.randomElement() else { continue }
            state.totalPulls += 1
            if let oi = state.coaches.firstIndex(where: { $0.id == coach.id }) {
                state.coaches[oi].copies += 1
                if state.coaches[oi].level < GameData.maxCoachLevel {
                    state.coaches[oi].level += 1
                    results.append(PullResult(coach: coach, isNew: false, level: state.coaches[oi].level, refund: 0))
                } else {
                    let refund = 20 + coach.grade.rawValue * 10
                    state.stars += refund
                    results.append(PullResult(coach: coach, isNew: false, level: GameData.maxCoachLevel, refund: refund))
                }
            } else {
                state.coaches.append(OwnedCoach(id: coach.id))
                results.append(PullResult(coach: coach, isNew: true, level: 1, refund: 0))
            }
        }
        save()
        return results
    }

    func isEquipped(_ id: String) -> Bool { state.equipped.contains(id) }

    /// 장착/해제. 자리가 없으면 false
    @discardableResult
    func toggleEquip(_ id: String) -> Bool {
        if let i = state.equipped.firstIndex(of: id) {
            state.equipped.remove(at: i)
        } else {
            guard state.equipped.count < GameData.maxEquipped else { return false }
            state.equipped.append(id)
        }
        save()
        return true
    }
}
