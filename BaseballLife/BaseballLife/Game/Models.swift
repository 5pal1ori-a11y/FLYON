import SwiftUI

// MARK: - 등급

enum Grade: Int, Codable, CaseIterable, Comparable {
    case e = 0, d, c, b, a, s

    static func < (l: Grade, r: Grade) -> Bool { l.rawValue < r.rawValue }

    var label: String {
        switch self {
        case .s: return "S"
        case .a: return "A"
        case .b: return "B"
        case .c: return "C"
        case .d: return "D"
        case .e: return "E"
        }
    }

    var color: Color {
        switch self {
        case .s: return Color(red: 0.93, green: 0.78, blue: 0.42)
        case .a: return Color(red: 0.94, green: 0.47, blue: 0.47)
        case .b: return Color(red: 0.66, green: 0.57, blue: 0.95)
        case .c: return Color(red: 0.44, green: 0.67, blue: 0.95)
        case .d: return Color(red: 0.40, green: 0.78, blue: 0.67)
        case .e: return Color(red: 0.60, green: 0.64, blue: 0.70)
        }
    }

    /// 시즌 성적·커리어 점수 계산용
    var points: Int {
        switch self {
        case .s: return 10
        case .a: return 7
        case .b: return 5
        case .c: return 3
        case .d: return 2
        case .e: return 1
        }
    }
}

// MARK: - 리그

enum League: Int, Codable, CaseIterable {
    case highSchool = 0, futures, kbo, singleA, doubleA, tripleA, major

    var name: String {
        switch self {
        case .highSchool: return "고교야구"
        case .futures: return "퓨처스리그"
        case .kbo: return "KBO리그"
        case .singleA: return "싱글A"
        case .doubleA: return "더블A"
        case .tripleA: return "트리플A"
        case .major: return "메이저리그"
        }
    }

    var short: String {
        switch self {
        case .highSchool: return "고교"
        case .futures: return "퓨처스"
        case .kbo: return "KBO"
        case .singleA: return "A"
        case .doubleA: return "AA"
        case .tripleA: return "AAA"
        case .major: return "MLB"
        }
    }

    /// 이 리그에서 평균(C~B) 성적을 내는 데 필요한 종합 능력치
    var requirement: Int {
        switch self {
        case .highSchool: return 30
        case .futures: return 45
        case .kbo: return 60
        case .singleA: return 56
        case .doubleA: return 64
        case .tripleA: return 72
        case .major: return 81
        }
    }

    var weight: Int {
        switch self {
        case .highSchool: return 1
        case .futures: return 2
        case .singleA: return 2
        case .doubleA: return 3
        case .tripleA: return 4
        case .kbo: return 6
        case .major: return 12
        }
    }

    var color: Color {
        switch self {
        case .highSchool: return Color(red: 0.47, green: 0.74, blue: 0.60)
        case .futures: return Color(red: 0.47, green: 0.68, blue: 0.90)
        case .kbo: return Color(red: 0.92, green: 0.52, blue: 0.44)
        case .singleA: return Color(red: 0.62, green: 0.66, blue: 0.80)
        case .doubleA: return Color(red: 0.70, green: 0.56, blue: 0.95)
        case .tripleA: return Color(red: 0.86, green: 0.58, blue: 0.78)
        case .major: return Color(red: 0.91, green: 0.77, blue: 0.45)
        }
    }

    var isUS: Bool { self == .singleA || self == .doubleA || self == .tripleA || self == .major }
    var isTop: Bool { self == .kbo || self == .major }
}

// MARK: - 포지션과 능력치

enum Role: String, Codable {
    case pitcher, hitter
    var label: String { self == .pitcher ? "투수" : "타자" }
}

enum Position: String, Codable, CaseIterable {
    case starter, reliever, closer
    case catcher, infielder, outfielder

    var role: Role {
        switch self {
        case .starter, .reliever, .closer: return .pitcher
        default: return .hitter
        }
    }

    var label: String {
        switch self {
        case .starter: return "선발투수"
        case .reliever: return "중간계투"
        case .closer: return "마무리"
        case .catcher: return "포수"
        case .infielder: return "내야수"
        case .outfielder: return "외야수"
        }
    }

    var icon: String { role == .pitcher ? "figure.baseball" : "baseball.diamond.bases" }
}

/// 6개 능력치 칸. 투수/타자가 같은 칸을 쓰고 이름만 다르다.
enum Skill: Int, Codable, CaseIterable, Identifiable {
    case accuracy = 0, power, technique, physical, defense, mental
    var id: Int { rawValue }

    func name(for role: Role) -> String {
        switch (self, role) {
        case (.accuracy, .hitter): return "컨택"
        case (.accuracy, .pitcher): return "제구"
        case (.power, .hitter): return "파워"
        case (.power, .pitcher): return "구속"
        case (.technique, .hitter): return "선구안"
        case (.technique, .pitcher): return "변화구"
        case (.physical, .hitter): return "주루"
        case (.physical, .pitcher): return "체력"
        case (.defense, _): return "수비"
        case (.mental, _): return "멘탈"
        }
    }

    /// 코치 설명용(투수/타자 공통 이름)
    var category: String {
        switch self {
        case .accuracy: return "정확(컨택·제구)"
        case .power: return "힘(파워·구속)"
        case .technique: return "기술(선구안·변화구)"
        case .physical: return "피지컬(주루·체력)"
        case .defense: return "수비"
        case .mental: return "멘탈"
        }
    }

    var icon: String {
        switch self {
        case .accuracy: return "scope"
        case .power: return "bolt.fill"
        case .technique: return "wand.and.stars"
        case .physical: return "figure.run"
        case .defense: return "shield.lefthalf.filled"
        case .mental: return "brain.head.profile"
        }
    }

    var color: Color {
        switch self {
        case .accuracy: return Color(red: 0.45, green: 0.70, blue: 0.95)
        case .power: return Color(red: 0.93, green: 0.53, blue: 0.46)
        case .technique: return Color(red: 0.68, green: 0.58, blue: 0.94)
        case .physical: return Color(red: 0.45, green: 0.80, blue: 0.63)
        case .defense: return Color(red: 0.91, green: 0.74, blue: 0.45)
        case .mental: return Color(red: 0.88, green: 0.60, blue: 0.78)
        }
    }
}

// MARK: - 선수

struct SeasonRecord: Codable, Identifiable {
    var id = UUID()
    var age: Int
    var league: League
    var club: String
    var grade: Grade
    var statLine: String
    var salary: Int          // 만원
    var note: String
}

struct Player: Codable, Identifiable {
    var id = UUID()
    var name: String
    var position: Position
    var potential: Grade
    var age: Int = 17
    var league: League = .highSchool
    var club: String
    var skills: [Int]                // Skill.rawValue 순서, 0...99
    var trainingLeft: Int
    var salary: Int = 0              // 만원 (올해 연봉)
    var careerEarnings: Int = 0      // 만원
    var history: [SeasonRecord] = []
    var strikes: Int = 0             // 방출 경고
    var mvp: Int = 0
    var allStar: Int = 0
    var backNumber: Int
    // 계약 (예전 저장 데이터에는 없으므로 옵셔널)
    var contractYears: Int? = nil        // 남은 계약 기간(년)
    var guaranteed: Int? = nil           // 보장 연봉(만원). nil이면 매년 재협상
    var pendingOffers: [ContractOffer]? = nil
    var mustSign: Bool? = nil            // true면 FA·방출 상태라 계약해야 다음 시즌을 뛸 수 있다

    var role: Role { position.role }
    var isFreeAgent: Bool { mustSign == true }

    var overall: Int {
        // 포지션마다 조금씩 다른 가중치
        let w: [Double]
        switch position {
        case .starter: w = [1.2, 1.1, 1.1, 1.2, 0.5, 0.9]
        case .reliever: w = [1.2, 1.2, 1.2, 0.7, 0.6, 1.1]
        case .closer: w = [1.1, 1.4, 1.1, 0.6, 0.5, 1.3]
        case .catcher: w = [1.0, 0.9, 1.0, 0.5, 1.5, 1.1]
        case .infielder: w = [1.2, 1.0, 1.0, 0.9, 1.1, 0.8]
        case .outfielder: w = [1.1, 1.2, 1.0, 1.1, 0.8, 0.8]
        }
        var sum = 0.0
        var total = 0.0
        for i in 0..<min(skills.count, w.count) {
            sum += Double(skills[i]) * w[i]
            total += w[i]
        }
        return total > 0 ? Int((sum / total).rounded()) : 0
    }

    var overallGrade: Grade { Grade.fromOverall(overall) }

    var stageLabel: String {
        if league == .highSchool { return "고\(max(1, min(3, age - 16)))" }
        return "\(age)세"
    }

    func skill(_ s: Skill) -> Int { skills[s.rawValue] }
}

extension Grade {
    static func fromOverall(_ v: Int) -> Grade {
        switch v {
        case 85...: return .s
        case 72..<85: return .a
        case 60..<72: return .b
        case 48..<60: return .c
        case 36..<48: return .d
        default: return .e
        }
    }
}

/// 구단이 내민 계약 제안
struct ContractOffer: Codable, Identifiable, Hashable {
    var id = UUID()
    var club: String
    var league: League
    var years: Int
    var salary: Int      // 연봉(만원)
    var bonus: Int       // 계약금(만원)
    var note: String

    var total: Int { salary * years + bonus }
}

/// 은퇴한 선수 기록(명예의 전당)
struct Legend: Codable, Identifiable {
    var id = UUID()
    var name: String
    var position: Position
    var careerGrade: Grade
    var peakOverall: Int
    var bestLeague: League
    var seasons: Int
    var earnings: Int
    var mvp: Int
    var allStar: Int
    var retiredAge: Int
    var summary: String
}

// MARK: - 코치

enum CoachEffect {
    case successAll(Int)             // 모든 훈련 성공률 +%
    case successSkill(Skill, Int)    // 특정 능력치 훈련 성공률 +%
    case gainSkill(Skill, Int)       // 특정 능력치 성공 시 추가 상승
    case gainAll(Int)                // 모든 훈련 성공 시 추가 상승
    case failGuard(Int)              // 실패해도 능력치가 떨어지지 않을 확률 %
    case greatChance(Int)            // 대성공 확률 +%
    case extraTraining(Int)          // 연간 훈련 횟수 +
    case salaryBonus(Int)            // 연봉 +%
    case starBonus(Int)              // 시즌 스타 보상 +%
    case agingSlow(Int)              // 노쇠화 감소 %
    case seasonBoost(Int)            // 시즌 성적 보정 +
}

struct Coach: Identifiable {
    let id: String
    let name: String
    let title: String
    let grade: Grade
    let emoji: String
    let skillName: String
    let effect: CoachEffect

    /// 카드에 그리는 아이콘
    var symbol: String {
        switch effect {
        case .successAll: return "eye.fill"
        case .successSkill(let s, _), .gainSkill(let s, _): return s.icon
        case .gainAll: return "graduationcap.fill"
        case .failGuard: return "cross.case.fill"
        case .greatChance: return "flame.fill"
        case .extraTraining: return "dumbbell.fill"
        case .salaryBonus: return "briefcase.fill"
        case .starBonus: return "star.fill"
        case .agingSlow: return "leaf.fill"
        case .seasonBoost: return "sportscourt.fill"
        }
    }

    /// 레벨(중복 획득)에 따라 효과가 커진다
    func value(level: Int) -> Int {
        let base: Int
        switch effect {
        case .successAll(let v), .successSkill(_, let v), .gainSkill(_, let v), .gainAll(let v),
             .failGuard(let v), .greatChance(let v), .extraTraining(let v), .salaryBonus(let v),
             .starBonus(let v), .agingSlow(let v), .seasonBoost(let v):
            base = v
        }
        switch effect {
        case .gainSkill, .gainAll, .extraTraining:
            // 작은 정수 효과: 레벨 3, 5에서 +1
            return base + (level >= 5 ? 2 : (level >= 3 ? 1 : 0))
        default:
            return base + base * (level - 1) / 4
        }
    }

    func describe(level: Int) -> String {
        let v = value(level: level)
        switch effect {
        case .successAll: return "모든 훈련 성공률 +\(v)%"
        case .successSkill(let s, _): return "\(s.category) 훈련 성공률 +\(v)%"
        case .gainSkill(let s, _): return "\(s.category) 훈련 성공 시 +\(v) 추가 상승"
        case .gainAll: return "모든 훈련 성공 시 +\(v) 추가 상승"
        case .failGuard: return "훈련 실패 시 \(v)% 확률로 능력치 하락 방지"
        case .greatChance: return "대성공 확률 +\(v)%"
        case .extraTraining: return "매년 훈련 횟수 +\(v)회"
        case .salaryBonus: return "연봉 협상 +\(v)%"
        case .starBonus: return "시즌 스타 보상 +\(v)%"
        case .agingSlow: return "노쇠화로 인한 능력치 감소 -\(v)%"
        case .seasonBoost: return "시즌 성적 보정 +\(v)"
        }
    }
}

struct OwnedCoach: Codable, Identifiable {
    var id: String        // Coach.id
    var level: Int = 1
    var copies: Int = 1
}

// MARK: - 저장되는 전체 상태

struct GameState: Codable {
    var teamName: String = "드림 아카데미"
    var logoSymbol: Int = 0
    var logoColor: Int = 0
    var stars: Int = 500
    var players: [Player] = []
    var legends: [Legend] = []
    var coaches: [OwnedCoach] = []
    var equipped: [String] = []
    var prospects: [Player] = []
    var lastDaily: String = ""
    var totalPulls: Int = 0
}

// MARK: - 표시용 도우미

enum Money {
    /// 만원 단위 금액을 읽기 좋게
    static func text(_ man: Int) -> String {
        if man <= 0 { return "없음" }
        if man >= 10000 {
            let eok = Double(man) / 10000.0
            if eok >= 100 { return "\(Int(eok.rounded()))억원" }
            let s = String(format: "%.1f", eok)
            return (s.hasSuffix(".0") ? String(s.dropLast(2)) : s) + "억원"
        }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return (f.string(from: NSNumber(value: man)) ?? "\(man)") + "만원"
    }
}
