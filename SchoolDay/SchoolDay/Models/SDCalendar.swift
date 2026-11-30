import Foundation

/// 날짜 계산은 모두 한국 표준시 기준으로 한다. (NEIS 날짜가 KST 기준 yyyyMMdd)
enum SDCalendar {
    static let timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
    static let locale = Locale(identifier: "ko_KR")

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        calendar.firstWeekday = 2
        return calendar
    }()

    private static let lock = NSLock()
    private static var formatters: [String: DateFormatter] = [:]

    private static func formatter(_ format: String) -> DateFormatter {
        lock.lock()
        defer { lock.unlock() }
        if let cached = formatters[format] { return cached }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.locale = locale
        formatter.dateFormat = format
        formatters[format] = formatter
        return formatter
    }

    static func string(_ date: Date, _ format: String) -> String {
        formatter(format).string(from: date)
    }

    static func ymd(_ date: Date) -> String { string(date, "yyyyMMdd") }

    static func date(fromYMD ymd: String) -> Date? { formatter("yyyyMMdd").date(from: ymd) }

    static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    static func addDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func addMonths(_ months: Int, to date: Date) -> Date {
        calendar.date(byAdding: .month, value: months, to: date) ?? date
    }

    static func isSameDay(_ a: Date, _ b: Date) -> Bool { calendar.isDate(a, inSameDayAs: b) }

    /// 1 = 월요일 … 7 = 일요일
    static func weekdayIndex(_ date: Date) -> Int {
        let weekday = calendar.component(.weekday, from: date) // 1 = 일요일
        return (weekday + 5) % 7 + 1
    }

    static func isWeekend(_ date: Date) -> Bool { weekdayIndex(date) >= 6 }

    /// 해당 주의 월요일 00:00
    static func startOfWeek(_ date: Date) -> Date {
        addDays(-(weekdayIndex(date) - 1), to: startOfDay(date))
    }

    /// 월~금 5일
    static func schoolWeek(startingAt monday: Date) -> [Date] {
        (0..<5).map { addDays($0, to: monday) }
    }

    static func startOfMonth(_ date: Date) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? startOfDay(date)
    }

    static func endOfMonth(_ date: Date) -> Date {
        addDays(-1, to: addMonths(1, to: startOfMonth(date)))
    }

    static func daysInMonth(_ date: Date) -> Int {
        calendar.range(of: .day, in: .month, for: date)?.count ?? 30
    }

    static func monthKey(_ date: Date) -> String { string(date, "yyyyMM") }

    /// 자정부터 지난 분
    static func minutesOfDay(_ date: Date) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    /// 학년도: 3월에 시작한다.
    static func academicYear(_ date: Date) -> Int {
        let components = calendar.dateComponents([.year, .month], from: date)
        let year = components.year ?? 2000
        return (components.month ?? 3) >= 3 ? year : year - 1
    }

    /// "11월 5주차" 형태의 주 제목
    static func weekTitle(startingAt monday: Date) -> String {
        let friday = addDays(4, to: monday)
        if calendar.component(.month, from: monday) == calendar.component(.month, from: friday) {
            return "\(string(monday, "M월 d일")) – \(string(friday, "d일"))"
        }
        return "\(string(monday, "M월 d일")) – \(string(friday, "M월 d일"))"
    }
}
