import Foundation

// NINTH 시뮬레이션 엔진의 기본 타입. 이 폴더(Engine)는 Foundation만 쓰고 화면(SwiftUI)을 모른다.

// MARK: - 시드 난수 (같은 시드 → 같은 결과)

struct SeededRNG: Codable {
    var state: UInt64

    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// 0 이상 1 미만
    mutating func unit() -> Double { Double(next() >> 11) * (1.0 / 9007199254740992.0) }
    mutating func int(_ lo: Int, _ hi: Int) -> Int { hi <= lo ? lo : lo + Int(next() % UInt64(hi - lo + 1)) }
    mutating func chance(_ p: Double) -> Bool { unit() < p }
    mutating func range(_ lo: Double, _ hi: Double) -> Double { lo + (hi - lo) * unit() }
    /// 정규분포 근사
    mutating func gauss(_ mean: Double, _ sd: Double) -> Double {
        let s = unit() + unit() + unit() + unit() - 2.0
        return mean + sd * s * 1.7320508
    }
    mutating func pick<T>(_ a: [T]) -> T { a[Int(next() % UInt64(a.count))] }

    static func mix(_ parts: UInt64...) -> UInt64 {
        var h: UInt64 = 0xCBF29CE484222325
        for p in parts {
            h ^= p &+ 0x9E3779B97F4A7C15 &+ (h << 6) &+ (h >> 2)
            h = h &* 0x100000001B3
        }
        return h == 0 ? 1 : h
    }
}

func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }

// MARK: - 능력치

enum Attr: Int, Codable, CaseIterable {
    case contact = 0, power, eye, avoidK, speed, steal, bunt, clutch, vsLeftBat, fielding, arm, catching
    case velocity, control, stuff, stamina, breaking, composure, pickoff, vsLeftPit, gameSense, recovery
    case mental, focus, leadership, drive, diligence, teamwork, adaptability, durability

    var label: String {
        switch self {
        case .contact: return "컨택"
        case .power: return "파워"
        case .eye: return "선구안"
        case .avoidK: return "삼진 회피"
        case .speed: return "주루"
        case .steal: return "도루"
        case .bunt: return "번트"
        case .clutch: return "클러치"
        case .vsLeftBat: return "좌투수 상대"
        case .fielding: return "수비"
        case .arm: return "송구"
        case .catching: return "포구"
        case .velocity: return "구속"
        case .control: return "제구"
        case .stuff: return "구위"
        case .stamina: return "체력"
        case .breaking: return "변화구"
        case .composure: return "위기관리"
        case .pickoff: return "견제"
        case .vsLeftPit: return "좌타자 상대"
        case .gameSense: return "경기 운영"
        case .recovery: return "회복력"
        case .mental: return "정신력"
        case .focus: return "집중력"
        case .leadership: return "리더십"
        case .drive: return "승부욕"
        case .diligence: return "성실성"
        case .teamwork: return "팀워크"
        case .adaptability: return "적응력"
        case .durability: return "부상 내성"
        }
    }

    static let batting: [Attr] = [.contact, .power, .eye, .avoidK, .speed, .steal, .bunt, .clutch, .vsLeftBat, .fielding, .arm, .catching]
    static let pitching: [Attr] = [.velocity, .control, .stuff, .stamina, .breaking, .composure, .pickoff, .vsLeftPit, .gameSense, .recovery]
    static let common: [Attr] = [.mental, .focus, .leadership, .drive, .diligence, .teamwork, .adaptability, .durability]
}

enum Grade: String, Codable, CaseIterable {
    case S, A, B, C, D

    /// 표시 등급 구간. 밸런스 조정 시 여기만 바꾼다.
    static func of(_ v: Double) -> Grade {
        if v >= 90 { return .S }
        if v >= 80 { return .A }
        if v >= 65 { return .B }
        if v >= 45 { return .C }
        return .D
    }
}

enum Position: String, Codable, CaseIterable {
    case sp, rp, c, b1, b2, b3, ss, lf, cf, rf, dh

    var label: String {
        switch self {
        case .sp: return "선발 투수"
        case .rp: return "구원 투수"
        case .c: return "포수"
        case .b1: return "1루수"
        case .b2: return "2루수"
        case .b3: return "3루수"
        case .ss: return "유격수"
        case .lf: return "좌익수"
        case .cf: return "중견수"
        case .rf: return "우익수"
        case .dh: return "지명타자"
        }
    }

    var short: String {
        switch self {
        case .sp: return "SP"
        case .rp: return "RP"
        case .c: return "C"
        case .b1: return "1B"
        case .b2: return "2B"
        case .b3: return "3B"
        case .ss: return "SS"
        case .lf: return "LF"
        case .cf: return "CF"
        case .rf: return "RF"
        case .dh: return "DH"
        }
    }

    var isPitcher: Bool { self == .sp || self == .rp }
    static let fielders: [Position] = [.c, .b1, .b2, .b3, .ss, .lf, .cf, .rf]
    static let batters: [Position] = [.c, .b1, .b2, .b3, .ss, .lf, .cf, .rf, .dh]
}

enum Hand: String, Codable, CaseIterable {
    case right, left, both
    var bat: String { self == .right ? "우타" : (self == .left ? "좌타" : "양타") }
    var arm: String { self == .left ? "좌투" : "우투" }
}

enum Personality: String, Codable, CaseIterable {
    case challenger, diligent, calm, competitive, selfish, leader

    var label: String {
        switch self {
        case .challenger: return "도전적"
        case .diligent: return "성실함"
        case .calm: return "침착함"
        case .competitive: return "승부사"
        case .selfish: return "자기중심적"
        case .leader: return "리더형"
        }
    }

    var note: String {
        switch self {
        case .challenger: return "새로운 무대에 빨리 적응한다"
        case .diligent: return "훈련 효율이 높다"
        case .calm: return "압박 상황에서 흔들리지 않는다"
        case .competitive: return "중요한 순간에 더 강해진다"
        case .selfish: return "개인 성적은 좋지만 팀과 부딪히기 쉽다"
        case .leader: return "동료의 신뢰를 빨리 얻는다"
        }
    }
}

enum GrowthType: String, Codable, CaseIterable {
    case early, balanced, late
    var label: String { self == .early ? "조기 성장형" : (self == .balanced ? "균형 성장형" : "대기만성형") }
    var peakAge: Int { self == .early ? 25 : (self == .balanced ? 27 : 29) }
}

enum Talent: String, Codable, CaseIterable {
    case contactHitter, slugger, speedster, defender, fireballer, commander, breaker, workhorse

    var label: String {
        switch self {
        case .contactHitter: return "타격형"
        case .slugger: return "파워형"
        case .speedster: return "주루형"
        case .defender: return "수비형"
        case .fireballer: return "강속구형"
        case .commander: return "제구형"
        case .breaker: return "변화구형"
        case .workhorse: return "이닝이터형"
        }
    }

    var forPitcher: Bool { self == .fireballer || self == .commander || self == .breaker || self == .workhorse }

    var boosts: [Attr] {
        switch self {
        case .contactHitter: return [.contact, .avoidK, .eye]
        case .slugger: return [.power, .clutch]
        case .speedster: return [.speed, .steal, .bunt]
        case .defender: return [.fielding, .arm, .catching]
        case .fireballer: return [.velocity, .stuff]
        case .commander: return [.control, .gameSense]
        case .breaker: return [.breaking, .composure]
        case .workhorse: return [.stamina, .recovery, .durability]
        }
    }

    static func options(pitcher: Bool) -> [Talent] { allCases.filter { $0.forPitcher == pitcher } }
}

enum CardGrade: String, Codable, CaseIterable {
    case C, B, A, S, SS

    var startLevel: Double {
        switch self {
        case .C: return 29
        case .B: return 32
        case .A: return 35
        case .S: return 38
        case .SS: return 41
        }
    }

    /// 잠재력 범위. 낮은 등급도 상한이 열려 있다(장기 성장을 지나치게 막지 않는다).
    var potential: ClosedRange<Double> {
        switch self {
        case .C: return 62...84
        case .B: return 68...88
        case .A: return 74...92
        case .S: return 80...95
        case .SS: return 86...98
        }
    }

    /// 스카우트 뽑기 확률(%) — 화면에 그대로 공개한다.
    var drawRate: Double {
        switch self {
        case .C: return 50
        case .B: return 30
        case .A: return 14
        case .S: return 5
        case .SS: return 1
        }
    }
}

// MARK: - 기록

struct StatLine: Codable, Equatable {
    // 타격
    var g = 0, pa = 0, ab = 0, h = 0, d2 = 0, d3 = 0, hr = 0, bb = 0, so = 0, hbp = 0, sf = 0, sh = 0
    var rbi = 0, r = 0, sb = 0, cs = 0, gidp = 0
    // 투구
    var pg = 0, gs = 0, outs = 0, ha = 0, ra = 0, er = 0, bba = 0, soa = 0, hra = 0
    var w = 0, l = 0, sv = 0, hld = 0, pitches = 0, bf = 0

    mutating func add(_ o: StatLine) {
        g += o.g; pa += o.pa; ab += o.ab; h += o.h; d2 += o.d2; d3 += o.d3; hr += o.hr
        bb += o.bb; so += o.so; hbp += o.hbp; sf += o.sf; sh += o.sh
        rbi += o.rbi; r += o.r; sb += o.sb; cs += o.cs; gidp += o.gidp
        pg += o.pg; gs += o.gs; outs += o.outs; ha += o.ha; ra += o.ra; er += o.er
        bba += o.bba; soa += o.soa; hra += o.hra
        w += o.w; l += o.l; sv += o.sv; hld += o.hld; pitches += o.pitches; bf += o.bf
    }

    var tb: Int { h + d2 + 2 * d3 + 3 * hr }
    var avg: Double { ab == 0 ? 0 : Double(h) / Double(ab) }
    var obp: Double {
        let d = ab + bb + hbp + sf
        return d == 0 ? 0 : Double(h + bb + hbp) / Double(d)
    }
    var slg: Double { ab == 0 ? 0 : Double(tb) / Double(ab) }
    var ops: Double { obp + slg }
    var ip: Double { Double(outs) / 3.0 }
    var era: Double { outs == 0 ? 0 : Double(er) * 27.0 / Double(outs) }
    var whip: Double { outs == 0 ? 0 : Double(ha + bba) * 3.0 / Double(outs) }
    var ipText: String { "\(outs / 3).\(outs % 3)" }

    /// 간이 WAR (확장 지표 자리)
    func war(pitcher: Bool) -> Double {
        if pitcher {
            if outs == 0 { return 0 }
            return (5.3 - era) * ip / 81.0
        }
        if pa == 0 { return 0 }
        let runs = (obp - 0.325) * Double(pa) * 0.95 + (slg - 0.395) * Double(ab) * 0.36
        return runs / 9.5 + Double(pa) / 600.0 * 1.8
    }

    static func fmt3(_ v: Double) -> String {
        let s = String(format: "%.3f", v)
        return v < 1 ? String(s.dropFirst()) : s
    }
}

struct SeasonRecord: Codable, Identifiable {
    var id: String { "\(year)-\(level)" }
    var year: Int
    var age: Int
    var team: String
    var level: String
    var line: StatLine
    var ovr: Double
    var awards: [String] = []
}

struct Injury: Codable {
    var name: String
    var daysLeft: Int
    var severity: Int   // 1 가벼움, 2 중간, 3 큼
    var total: Int
}

struct Hidden: Codable {
    var potential: Double       // 성장 한계(종합)
    var pressure: Double        // 압박 대처
    var injuryProne: Double     // 부상 위험 성향
    var recovery: Double        // 회복
    var trainEff: Double        // 훈련 효율
    var bigGame: Double         // 큰 경기 집중력
}

// MARK: - 선수

struct Player: Codable, Identifiable {
    var id: Int
    var name: String
    var age: Int
    var pos: Position
    var bats: Hand
    var throwsHand: Hand
    var height: Int
    var weight: Int
    var origin: String
    var school: String
    var personality: Personality
    var talent: Talent
    var growth: GrowthType
    var traits: [String] = []
    var a: [Double]
    var hidden: Hidden

    var teamID: Int? = nil
    var salary: Int = 0            // 만원
    var contractYears: Int = 0
    var proYears: Int = 0
    var fatigue: Double = 0
    var confidence: Double = 50
    var injury: Injury? = nil
    var injuryLog: [String] = []

    var season = StatLine()
    var career = StatLine()
    var history: [SeasonRecord] = []
    var awards: [String] = []
    var ovrLog: [Double] = []      // 시즌마다 종합 능력치(성장 그래프)

    var isUser = false
    var retired = false
    var altPos: Position? = nil
    var altProf: Double = 0
    var foreign = false

    subscript(_ k: Attr) -> Double {
        get { a[k.rawValue] }
        set { a[k.rawValue] = clamp(newValue, 5, 99) }
    }

    var isPitcher: Bool { pos.isPitcher }

    var ovr: Double {
        if isPitcher {
            let st = pos == .sp ? 0.10 : 0.03
            let rest = pos == .sp ? 0.0 : 0.07
            return self[.velocity] * 0.19 + self[.control] * 0.23 + self[.stuff] * (0.23 + rest)
                + self[.breaking] * 0.15 + self[.stamina] * st + self[.composure] * 0.10
        }
        return self[.contact] * 0.25 + self[.power] * 0.21 + self[.eye] * 0.14 + self[.avoidK] * 0.08
            + self[.speed] * 0.08 + self[.fielding] * 0.13 + self[.arm] * 0.04 + self[.catching] * 0.04 + self[.clutch] * 0.03
    }

    var grade: Grade { Grade.of(ovr) }
    var available: Bool { injury == nil && !retired }
    var relevantAttrs: [Attr] { isPitcher ? Attr.pitching : Attr.batting }

    /// 시즌 한 줄 요약
    var seasonSummary: String { Player.summary(season, pitcher: isPitcher) }

    static func summary(_ s: StatLine, pitcher: Bool) -> String {
        if pitcher {
            return "\(s.pg)경기 \(s.w)승 \(s.l)패 \(s.sv)세 \(s.hld)홀 · ERA \(String(format: "%.2f", s.era)) · \(s.ipText)이닝 \(s.soa)K"
        }
        return "\(s.g)경기 타율 \(StatLine.fmt3(s.avg)) · \(s.hr)홈런 \(s.rbi)타점 \(s.sb)도루 · OPS \(StatLine.fmt3(s.ops))"
    }
}

// MARK: - 리그 규칙 (설정 데이터 — 엔진과 분리)

struct LeagueRules: Codable, Identifiable {
    var id: Int
    var name: String
    var short: String
    var country: String
    var level: Double            // 주전 평균 능력치
    var gamesPerOpponent: Int
    var maxInnings: Int          // 연장 한도
    var allowTies: Bool
    var playoffTeams: Int
    var semiWins: Int
    var finalWins: Int
    var minSalary: Int           // 만원
    var salaryScale: Double
    var faYears: Int             // FA 자격까지 필요한 프로 연차
    var parkHR: Double

    /// 한국 프로리그(가상). 실제 리그 라이선스를 얻으면 name·short와 구단 데이터만 교체한다.
    static let korea = LeagueRules(id: 0, name: "코리아 리그", short: "KL", country: "한국", level: 62,
                                   gamesPerOpponent: 10, maxInnings: 12, allowTies: true, playoffTeams: 4,
                                   semiWins: 3, finalWins: 4, minSalary: 3000, salaryScale: 1.0, faYears: 7, parkHR: 1.0)
    /// 미국 메이저 리그(가상)
    static let major = LeagueRules(id: 1, name: "메이저 리그", short: "ML", country: "미국", level: 74,
                                   gamesPerOpponent: 8, maxInnings: 15, allowTies: false, playoffTeams: 4,
                                   semiWins: 3, finalWins: 4, minSalary: 90000, salaryScale: 7.0, faYears: 6, parkHR: 1.06)
}

enum ManagerStyle: String, Codable, CaseIterable {
    case aggressive, pitching, data, trust, smallBall

    var label: String {
        switch self {
        case .aggressive: return "공격적인 감독"
        case .pitching: return "투수 중심 감독"
        case .data: return "데이터 분석형 감독"
        case .trust: return "선수 신뢰형 감독"
        case .smallBall: return "작전 중심 감독"
        }
    }

    var steal: Double { self == .aggressive ? 1.7 : (self == .smallBall ? 1.3 : (self == .data ? 0.8 : 1.0)) }
    var bunt: Double { self == .smallBall ? 2.2 : (self == .data ? 0.3 : (self == .aggressive ? 0.6 : 1.0)) }
    /// 선발 교체 시점 조정(투구 수)
    var hook: Double { self == .pitching ? -10 : (self == .trust ? 10 : 0) }
    var ibb: Double { self == .data ? 1.5 : (self == .trust ? 0.5 : 1.0) }
}

struct Team: Codable, Identifiable {
    var id: Int
    var league: Int
    var city: String
    var nick: String
    var short: String
    var hue: Double
    var style: ManagerStyle
    var managerName: String
    var coachRating: Double
    var facility: Double = 50
    var fanbase: Double = 50
    var budget: Int                // 연봉 상한(만원)
    var balance: Int               // 보유 자금(만원)
    var lastRevenue: Int = 0
    var lastExpense: Int = 0

    var roster: [Int] = []
    var lineup: [Int] = []
    var bench: [Int] = []
    var rotation: [Int] = []
    var bullpen: [Int] = []        // 0번이 마무리
    var rotIdx = 0
    var manualLineup = false       // 유저 감독이 직접 짠 타순

    var w = 0, l = 0, t = 0, rs = 0, ra = 0
    var titles = 0
    var seasons: [String] = []     // "2026 3위 48승 40패"

    var name: String { "\(city) \(nick)" }
    var games: Int { w + l + t }
    var pct: Double { w + l == 0 ? 0 : Double(w) / Double(w + l) }
}
