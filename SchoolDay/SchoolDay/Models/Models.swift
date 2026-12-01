import Foundation

// MARK: - 학교

enum SchoolLevel: String, Codable, CaseIterable, Identifiable, Hashable {
    case elementary, middle, high

    var id: String { rawValue }

    /// NEIS `SCHUL_KND_SC_NM` 값
    var neisName: String {
        switch self {
        case .elementary: return "초등학교"
        case .middle: return "중학교"
        case .high: return "고등학교"
        }
    }

    init?(neisName: String) {
        guard let match = SchoolLevel.allCases.first(where: { $0.neisName == neisName }) else { return nil }
        self = match
    }

    /// 학교급별 NEIS 시간표 서비스 이름
    var timetableService: String {
        switch self {
        case .elementary: return "elsTimetable"
        case .middle: return "misTimetable"
        case .high: return "hisTimetable"
        }
    }

    var grades: [Int] {
        self == .elementary ? Array(1...6) : Array(1...3)
    }

    var defaultLessonMinutes: Int {
        switch self {
        case .elementary: return 40
        case .middle: return 45
        case .high: return 50
        }
    }
}

struct EducationOffice: Identifiable, Hashable {
    let code: String
    let name: String
    var id: String { code }

    /// NEIS 시도교육청 코드 (ATPT_OFCDC_SC_CODE)
    static let all: [EducationOffice] = [
        .init(code: "B10", name: "서울"), .init(code: "C10", name: "부산"),
        .init(code: "D10", name: "대구"), .init(code: "E10", name: "인천"),
        .init(code: "F10", name: "광주"), .init(code: "G10", name: "대전"),
        .init(code: "H10", name: "울산"), .init(code: "I10", name: "세종"),
        .init(code: "J10", name: "경기"), .init(code: "K10", name: "강원"),
        .init(code: "M10", name: "충북"), .init(code: "N10", name: "충남"),
        .init(code: "P10", name: "전북"), .init(code: "Q10", name: "전남"),
        .init(code: "R10", name: "경북"), .init(code: "S10", name: "경남"),
        .init(code: "T10", name: "제주"),
    ]
}

struct School: Codable, Hashable, Identifiable {
    let officeCode: String
    let officeName: String
    let code: String
    let name: String
    let kind: String
    let region: String
    let address: String
    let phone: String
    let homepage: String
    let coeducation: String
    let foundation: String

    var id: String { officeCode + "-" + code }
    var level: SchoolLevel? { SchoolLevel(neisName: kind) }
}

struct StudentProfile: Codable, Hashable {
    var school: School
    var grade: Int
    var classNumber: String
    var number: Int?

    var classLabel: String { "\(grade)학년 \(classNumber)반" }
    var cacheKey: String { "\(school.id)-\(grade)-\(classNumber)" }
}

// MARK: - 급식

struct Dish: Codable, Hashable, Identifiable {
    let name: String
    let allergens: [Int]
    var id: String { name }
}

struct Meal: Codable, Hashable, Identifiable {
    /// yyyyMMdd
    let date: String
    /// 1 조식, 2 중식, 3 석식
    let typeCode: Int
    let typeName: String
    let dishes: [Dish]
    let calories: String?
    let origins: [String]
    let nutrients: [String]

    var id: String { "\(date)-\(typeCode)" }

    var allergenCodes: [Int] {
        Array(Set(dishes.flatMap(\.allergens))).sorted()
    }

    /// 식사 종류 아이콘 (아침 해돋이 · 점심 해 · 저녁 달)
    var systemImage: String {
        switch typeCode {
        case 1: return "sunrise"
        case 3: return "moon.stars"
        default: return "sun.max"
        }
    }

    var displayTypeName: String {
        switch typeCode {
        case 1: return "아침"
        case 2: return "점심"
        case 3: return "저녁"
        default: return typeName
        }
    }
}

enum Allergen {
    /// 식품의약품안전처 고시 알레르기 유발 식품 번호 (NEIS 급식 메뉴 괄호 안 숫자)
    static let names: [Int: String] = [
        1: "난류", 2: "우유", 3: "메밀", 4: "땅콩", 5: "대두", 6: "밀", 7: "고등어",
        8: "게", 9: "새우", 10: "돼지고기", 11: "복숭아", 12: "토마토", 13: "아황산류",
        14: "호두", 15: "닭고기", 16: "쇠고기", 17: "오징어", 18: "조개류", 19: "잣",
    ]

    static func name(_ code: Int) -> String { names[code] ?? "\(code)번" }
}

// MARK: - 시간표

struct TimetableEntry: Codable, Hashable, Identifiable {
    /// yyyyMMdd
    let date: String
    let period: Int
    let subject: String
    var id: String { "\(date)-\(period)" }
}

/// NEIS는 교시별 시작·종료 시각을 제공하지 않는다.
/// 그래서 수업 시간은 사용자가 MY에서 설정하는 값으로 계산한다.
struct PeriodSettings: Codable, Hashable {
    var startHour: Int
    var startMinute: Int
    var lessonMinutes: Int
    var breakMinutes: Int
    var lunchAfterPeriod: Int
    var lunchMinutes: Int

    static func `default`(for level: SchoolLevel?) -> PeriodSettings {
        PeriodSettings(
            startHour: 9, startMinute: 0,
            lessonMinutes: level?.defaultLessonMinutes ?? 45,
            breakMinutes: 10, lunchAfterPeriod: 4, lunchMinutes: 60
        )
    }

    /// 자정 기준 분 단위 (시작, 종료)
    func range(for period: Int) -> (start: Int, end: Int) {
        var cursor = startHour * 60 + startMinute
        var index = 1
        while index < period {
            cursor += lessonMinutes + (index == lunchAfterPeriod ? lunchMinutes : breakMinutes)
            index += 1
        }
        return (cursor, cursor + lessonMinutes)
    }

    /// 직접 정한 시간이 있으면 그 시간, 없으면 설정에서 계산한 시간
    func range(for item: DisplayPeriod) -> (start: Int, end: Int) {
        if let start = item.customStart, let end = item.customEnd, end > start { return (start, end) }
        return range(for: item.period)
    }

    func label(for item: DisplayPeriod) -> String {
        let r = range(for: item)
        return "\(Self.clock(r.start)) – \(Self.clock(r.end))"
    }

    func label(for period: Int) -> String {
        let r = range(for: period)
        return "\(Self.clock(r.start)) – \(Self.clock(r.end))"
    }

    static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", (minutes / 60) % 24, minutes % 60)
    }
}

// MARK: - 학사일정

enum EventKind: String, Codable, Hashable {
    case holiday, dayOff, vacation, exam, event, personal, assessment, other

    /// 직접 등록할 때 고를 수 있는 유형
    static let userSelectable: [EventKind] = [.personal, .exam, .assessment, .event, .other]

    var title: String {
        switch self {
        case .personal: return "개인 일정"
        case .assessment: return "수행평가"
        case .other: return "기타"
        case .holiday: return "공휴일"
        case .dayOff: return "휴업일"
        case .vacation: return "방학·개학"
        case .exam: return "시험"
        case .event: return "행사"
        }
    }
}

struct SchoolEvent: Codable, Hashable, Identifiable {
    /// yyyyMMdd
    let date: String
    let name: String
    let detail: String
    /// NEIS `SBTR_DD_SC_NM` (공휴일 / 휴업일 / 해당없음)
    let dayType: String
    /// 해당 행사가 적용되지 않는 학년 (NEIS 학년별 YN이 "N"인 학년)
    let excludedGrades: [Int]
    /// 사용자가 직접 등록한 일정이면 값이 있다. (NEIS 일정은 nil)
    var customID: UUID? = nil
    /// 직접 등록한 일정의 유형 (EventKind.rawValue). 예전에 저장한 일정은 nil → 개인 일정
    var customKind: String? = nil

    var id: String { customID?.uuidString ?? "\(date)-\(name)" }
    var isCustom: Bool { customID != nil }

    /// 색상 구분용 분류. dayType은 NEIS 값 그대로, 나머지는 행사명 키워드로 판단한다.
    var kind: EventKind {
        if isCustom { return customKind.flatMap(EventKind.init(rawValue:)) ?? .personal }
        if dayType == "공휴일" { return .holiday }
        if name.contains("방학") || name.contains("개학") { return .vacation }
        if name.contains("수행") { return .assessment }
        if name.contains("고사") || name.contains("시험") || name.contains("평가") { return .exam }
        if dayType == "휴업일" { return .dayOff }
        return .event
    }

    func applies(toGrade grade: Int) -> Bool { !excludedGrades.contains(grade) }
}

// MARK: - 설정

enum Appearance: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "시스템 설정"
        case .light: return "라이트"
        case .dark: return "다크"
        }
    }
}

enum AppTab: Hashable {
    case home, timetable, meal, community, my
}

enum MealMode: String, CaseIterable, Identifiable {
    case daily, weekly, monthly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .daily: return "일간"
        case .weekly: return "주간"
        case .monthly: return "월간"
        }
    }
}

/// 화면 공통 로딩 상태
enum LoadState<Value> {
    case loading
    case loaded(Value)
    case failed(String)

    var value: Value? {
        if case .loaded(let value) = self { return value }
        return nil
    }
}

// MARK: - 사용자가 직접 입력한 데이터 (기기에만 저장)

/// 요일·교시별 시간표 수정. 학교(NEIS) 정보 위에 덮어쓴다.
struct TimetableEdit: Codable, Hashable {
    var subject: String
    var memo: String
    var colorIndex: Int?
    /// 교실 (예전에 저장한 값에는 없으므로 선택 값)
    var room: String?
    /// 이 교시만 수업 시간을 따로 정한 경우 (자정부터 분). 둘 다 있어야 쓴다.
    var startMinutes: Int?
    var endMinutes: Int?
}

/// 화면에 그리는 한 교시. 학교 정보와 직접 수정한 내용을 합친 결과.
struct DisplayPeriod: Identifiable, Hashable {
    let period: Int
    let subject: String
    let memo: String
    /// 사용자가 직접 수정했는지 (false면 학교가 나이스에 등록한 정보)
    let isEdited: Bool
    let colorIndex: Int?
    var room: String = ""
    var customStart: Int? = nil
    var customEnd: Int? = nil
    var id: Int { period }
}

enum DishMark {
    case none, favorite, disliked
}

struct NotificationSettings: Codable, Hashable {
    var morningTimetable = false
    var meal = false
    var eveningTimetable = false
    var exam = false
    var schoolEvent = false
    var customEvent = false
    /// 아침 알림 시각 (자정부터 분)
    var morningMinutes = 7 * 60 + 30
    /// 저녁 알림 시각 (자정부터 분)
    var eveningMinutes = 20 * 60

    var isAnyEnabled: Bool {
        morningTimetable || meal || eveningTimetable || exam || schoolEvent || customEvent
    }
}
