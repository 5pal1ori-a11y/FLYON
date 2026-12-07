import Foundation

// 금액 단위는 모두 "만 원"이다. (6 = 6만 원, 10000 = 1억 원)

func won(_ v: Double) -> String {
    let a = abs(v)
    let sign = v < 0 ? "-" : ""
    if a >= 10000 {
        let eok = a / 10000
        return sign + (eok >= 10 ? String(format: "%.0f억", eok) : String(format: "%.1f억", eok))
    }
    let f = NumberFormatter()
    f.numberStyle = .decimal
    return sign + (f.string(from: NSNumber(value: Int(a.rounded()))) ?? "\(Int(a))") + "만"
}

// MARK: - 코스 난이도

enum Difficulty: Int, Codable, CaseIterable, Comparable {
    case green, blue, red, black

    static func < (a: Difficulty, b: Difficulty) -> Bool { a.rawValue < b.rawValue }

    var name: String {
        switch self {
        case .green: return "초급"
        case .blue: return "중급"
        case .red: return "상급"
        case .black: return "최상급"
        }
    }

    var skierName: String {
        switch self {
        case .green: return "초보"
        case .blue: return "중급자"
        case .red: return "상급자"
        case .black: return "전문가"
        }
    }

    var symbol: String {
        switch self {
        case .green: return "●"
        case .blue: return "■"
        case .red: return "◆"
        case .black: return "◆◆"
        }
    }

    /// 코스의 경사(칸당 낙차) → 난이도
    static func from(steepness s: Double) -> Difficulty {
        if s < 2.3 { return .green }
        if s < 3.3 { return .blue }
        if s < 4.4 { return .red }
        return .black
    }
}

// MARK: - 리프트

enum LiftKind: String, Codable, CaseIterable, Identifiable {
    case carpet, chair2, chair4, gondola

    var id: String { rawValue }

    var name: String {
        switch self {
        case .carpet: return "무빙워크"
        case .chair2: return "2인 리프트"
        case .chair4: return "4인 고속 리프트"
        case .gondola: return "곤돌라"
        }
    }

    var emoji: String {
        switch self {
        case .carpet: return "🟰"
        case .chair2: return "🪑"
        case .chair4: return "🚡"
        case .gondola: return "🚠"
        }
    }

    var baseCost: Double {
        switch self {
        case .carpet: return 200
        case .chair2: return 900
        case .chair4: return 2500
        case .gondola: return 5000
        }
    }

    var perTile: Double {
        switch self {
        case .carpet: return 25
        case .chair2: return 50
        case .chair4: return 90
        case .gondola: return 150
        }
    }

    var minLength: Double { 2 }

    var maxLength: Double {
        switch self {
        case .carpet: return 6
        case .chair2: return 16
        case .chair4: return 22
        case .gondola: return 34
        }
    }

    /// 초당 몇 칸을 올라가는지
    var speed: Double {
        switch self {
        case .carpet: return 0.8
        case .chair2: return 1.0
        case .chair4: return 1.8
        case .gondola: return 2.6
        }
    }

    var seats: Int {
        switch self {
        case .carpet: return 1
        case .chair2: return 2
        case .chair4: return 4
        case .gondola: return 8
        }
    }

    /// 의자(캐빈) 사이 간격(초)
    var interval: Double {
        switch self {
        case .carpet: return 1.0
        case .chair2: return 2.0
        case .chair4: return 2.2
        case .gondola: return 3.0
        }
    }

    var upkeep: Double {
        switch self {
        case .carpet: return 8
        case .chair2: return 30
        case .chair4: return 70
        case .gondola: return 140
        }
    }

    func cost(length: Double) -> Double { (baseCost + perTile * length).rounded() }

    var blurb: String {
        switch self {
        case .carpet: return "짧은 초보 구역용. 최대 6칸"
        case .chair2: return "기본 리프트. 최대 16칸"
        case .chair4: return "빠르고 많이 태움. 최대 22칸"
        case .gondola: return "정상까지 한 번에. 최대 34칸, 눈보라에도 운행"
        }
    }
}

struct Lift: Codable, Identifiable {
    var id: Int
    var kind: LiftKind
    var bottom: GridPos
    var top: GridPos
    var old: Bool = false
    var name: String

    var length: Double { bottom.dist(top) }
    var effectiveSpeed: Double { kind.speed * (old ? 0.55 : 1) }
    var upkeep: Double { kind.upkeep + (old ? 40 : 0) }
}

// MARK: - 코스

struct Slope: Codable, Identifiable {
    var id: Int
    var path: [GridPos]
    var difficulty: Difficulty
    var name: String
    var cost: Double

    var start: GridPos { path[0] }
    var end: GridPos { path[path.count - 1] }
}

// MARK: - 건물

enum BuildingKind: String, Codable, CaseIterable, Identifiable {
    case lodge, rental, cafe, restaurant, snowmaker, patrol, snowpark, lights

    var id: String { rawValue }

    var name: String {
        switch self {
        case .lodge: return "스키하우스"
        case .rental: return "렌탈샵"
        case .cafe: return "핫초코 카페"
        case .restaurant: return "전망 레스토랑"
        case .snowmaker: return "제설기"
        case .patrol: return "패트롤 초소"
        case .snowpark: return "점프대"
        case .lights: return "야간 조명"
        }
    }

    var emoji: String {
        switch self {
        case .lodge: return "🏠"
        case .rental: return "🎿"
        case .cafe: return "☕️"
        case .restaurant: return "🍲"
        case .snowmaker: return "❄️"
        case .patrol: return "⛑️"
        case .snowpark: return "🏂"
        case .lights: return "💡"
        }
    }

    var cost: Double {
        switch self {
        case .lodge: return 2500
        case .rental: return 1200
        case .cafe: return 600
        case .restaurant: return 3000
        case .snowmaker: return 500
        case .patrol: return 700
        case .snowpark: return 900
        case .lights: return 800
        }
    }

    var upkeep: Double {
        switch self {
        case .lodge: return 25
        case .rental: return 15
        case .cafe: return 8
        case .restaurant: return 30
        case .snowmaker: return 15
        case .patrol: return 15
        case .snowpark: return 8
        case .lights: return 12
        }
    }

    var rule: String {
        switch self {
        case .lodge: return "베이스에 짓기 · 쉴 곳이 생겨 만족도 상승"
        case .rental: return "베이스에 짓기 · 손님 35%가 장비 대여(2만)"
        case .cafe: return "베이스에 짓기 · 핫초코 판매, 만족도 상승"
        case .restaurant: return "산 위쪽(정상 12줄)에 짓기 · 리프트 정상 근처면 손님이 들름"
        case .snowmaker: return "코스 옆에 짓기 · 반경 4칸 코스 얼음판 방지"
        case .patrol: return "아무 곳 · 넘어진 손님을 도와 불만 감소"
        case .snowpark: return "중급 이상 코스 위에 짓기 · 지나가는 손님이 점프!"
        case .lights: return "아무 곳 · 1개 이상이면 21시까지 야간 개장"
        }
    }
}

struct Building: Codable, Identifiable {
    var id: Int
    var kind: BuildingKind
    var pos: GridPos
}

// MARK: - 날씨

enum Weather: String, Codable, CaseIterable {
    case sunny, cloudy, snowy, powder, blizzard, warm, cold

    var name: String {
        switch self {
        case .sunny: return "맑음"
        case .cloudy: return "흐림"
        case .snowy: return "눈"
        case .powder: return "파우더 데이"
        case .blizzard: return "눈보라"
        case .warm: return "포근함"
        case .cold: return "한파"
        }
    }

    var emoji: String {
        switch self {
        case .sunny: return "☀️"
        case .cloudy: return "☁️"
        case .snowy: return "🌨️"
        case .powder: return "❄️"
        case .blizzard: return "🌪️"
        case .warm: return "🌡️"
        case .cold: return "🥶"
        }
    }

    var demand: Double {
        switch self {
        case .sunny: return 1.1
        case .cloudy: return 1.0
        case .snowy: return 0.9
        case .powder: return 1.6
        case .blizzard: return 0.5
        case .warm: return 0.85
        case .cold: return 0.8
        }
    }

    /// 하루 동안 쌓이거나 녹는 눈(cm)
    var snowDelta: Double {
        switch self {
        case .sunny: return -2
        case .cloudy: return 0
        case .snowy: return 12
        case .powder: return 4
        case .blizzard: return 18
        case .warm: return -9
        case .cold: return 0
        }
    }

    var isSnowing: Bool { self == .snowy || self == .blizzard || self == .powder }

    var tip: String {
        switch self {
        case .sunny: return "손님이 조금 더 와요"
        case .cloudy: return "평범한 하루"
        case .snowy: return "눈이 쌓여요. 내일은 파우더일지도?"
        case .powder: return "손님 1.6배! 코스 만족도 보너스"
        case .blizzard: return "11~13시 강풍으로 리프트 정지(곤돌라·무빙워크 제외)"
        case .warm: return "눈이 녹아요. 제설기가 없는 코스는 얼음판"
        case .cold: return "손님이 줄어요. 카페가 효자"
        }
    }
}

// MARK: - 하루 결산

struct DayReport: Codable, Identifiable {
    var id: Int { day }
    var day: Int
    var weather: Weather
    var guests: Int
    var tickets: Double
    var shops: Double
    var bonus: Double
    var upkeep: Double
    var avgSatisfaction: Double
    var ratingBefore: Double
    var ratingAfter: Double
    var voices: [String]
    var tomorrow: Weather
    var snowDepth: Double

    var revenue: Double { tickets + shops }
    var profit: Double { tickets + shops + bonus - upkeep }
}

// MARK: - 미션

struct Mission {
    let title: String
    let detail: String
    let reward: Double
}

let missions: [Mission] = [
    Mission(title: "낡은 리프트 손보기", detail: "낡은 리프트를 눌러 리모델링하거나 철거하세요", reward: 800),
    Mission(title: "초보를 위한 코스", detail: "베이스까지 내려오는 초급(●) 코스를 만드세요", reward: 1000),
    Mission(title: "몸 녹일 곳", detail: "베이스에 스키하우스를 지으세요", reward: 1200),
    Mission(title: "북적이는 하루", detail: "하루 손님 60명 달성", reward: 1500),
    Mission(title: "빠른 리프트", detail: "4인 고속 리프트나 곤돌라를 놓으세요", reward: 2000),
    Mission(title: "모든 난이도", detail: "●초급 ■중급 ◆상급 ◆◆최상급 코스를 모두 갖추세요", reward: 2500),
    Mission(title: "날아올라!", detail: "중급 이상 코스 위에 점프대를 지으세요", reward: 1500),
    Mission(title: "예티를 찾아라", detail: "가끔 숲에 나타나는 예티를 눌러 사진을 찍으세요", reward: 2000),
    Mission(title: "밤에도 스키", detail: "야간 조명을 설치해 야간 개장하세요", reward: 2000),
    Mission(title: "인기 스키장", detail: "평점 ★4.0 달성", reward: 5000),
    Mission(title: "초대형 리조트", detail: "하루 손님 200명 달성", reward: 6000),
    Mission(title: "전설의 설산", detail: "평점 ★4.6 달성", reward: 10000),
]

// MARK: - 저장 상태

struct ResortSave: Codable {
    var seed: UInt64
    var terrain: Terrain
    var money: Double
    var day: Int
    var rating: Double
    var hype: Double
    var ticketPrice: Double
    var lifts: [Lift]
    var slopes: [Slope]
    var buildings: [Building]
    var nextId: Int
    var snowDepth: Double
    var weather: Weather
    var forecast: Weather
    var missionIndex: Int
    var yetiPhotos: Int
    var bestDayGuests: Int
    var lastDayGuests: Int
    var totalGuests: Int
    var totalProfit: Double
    var seasonOver: Bool
    var history: [DayReport]
    /// 직접 타기 코스별 최고 기록(초). 예전 저장 파일에는 없을 수 있다
    var bestRuns: [String: Double]?
}

let seasonDays = 40
