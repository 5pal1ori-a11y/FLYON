import Foundation

/// 한국어 문장에서 날짜·시간 표현을 찾아낸다. ("내일 오후 3시", "다음 주 금요일", "12월 5일 10:30", "2시간 뒤")
struct ParsedWhen {
    /// 언급된 날 (그날 0시)
    var day: Date?
    var hour: Int?
    var minute: Int?
    /// "2시간 뒤" 처럼 지금부터 계산한 시각
    var offsetDate: Date?
    /// "이번 주", "다음 달" 같은 기간
    var rangeStart: Date?
    var rangeEnd: Date?
    var rangeLabel: String?
    /// 날짜·시간 표현이 있던 자리
    var consumed: [NSRange] = []

    var hasDay: Bool { day != nil || offsetDate != nil }
    var hasTime: Bool { hour != nil || offsetDate != nil }
    var isEmpty: Bool { day == nil && hour == nil && offsetDate == nil && rangeStart == nil }
}

enum KoreanDate {
    private static let weekdayIndex: [String: Int] = ["일": 1, "월": 2, "화": 3, "수": 4, "목": 5, "금": 6, "토": 7]

    static func parse(_ text: String, now: Date, calendar: Calendar) -> ParsedWhen {
        var result = ParsedWhen()
        let today = calendar.startOfDay(for: now)
        func add(days: Int, to date: Date) -> Date { calendar.date(byAdding: .day, value: days, to: date) ?? date }
        /// 그 주의 월요일
        func monday(of date: Date) -> Date {
            let weekday = calendar.component(.weekday, from: date)   // 1=일
            return add(days: -((weekday + 5) % 7), to: date)
        }
        func use(_ match: Rx.Match) { result.consumed.append(match.range) }

        // ── 지금부터 얼마 뒤
        if let m = Rx.first("(\\d+)\\s*시간\\s*(반\\s*)?(?:뒤|후|있다가|이따)", text), let hours = m.int(1) {
            let minutes = hours * 60 + (m.group(2) != nil ? 30 : 0)
            result.offsetDate = calendar.date(byAdding: .minute, value: minutes, to: now)
            use(m)
        } else if let m = Rx.first("(\\d+)\\s*분\\s*(?:뒤|후|있다가|이따)", text), let minutes = m.int(1) {
            result.offsetDate = calendar.date(byAdding: .minute, value: minutes, to: now)
            use(m)
        }

        // ── 날짜
        if let m = Rx.first("(\\d{4})\\s*[년.\\-/]\\s*(\\d{1,2})\\s*[월.\\-/]\\s*(\\d{1,2})\\s*일?", text),
           let y = m.int(1), let mo = m.int(2), let d = m.int(3), (1...12).contains(mo), (1...31).contains(d) {
            result.day = calendar.date(from: DateComponents(year: y, month: mo, day: d))
            use(m)
        } else if let m = Rx.first("(\\d{1,2})\\s*월\\s*(\\d{1,2})\\s*일", text) ?? Rx.first("(?<![\\d:])(\\d{1,2})/(\\d{1,2})(?![\\d/])", text),
                  let mo = m.int(1), let d = m.int(2), (1...12).contains(mo), (1...31).contains(d) {
            let year = calendar.component(.year, from: now)
            var date = calendar.date(from: DateComponents(year: year, month: mo, day: d))
            // 이미 두 달 넘게 지난 날짜면 내년으로 본다.
            if let found = date, found < add(days: -60, to: today) {
                date = calendar.date(from: DateComponents(year: year + 1, month: mo, day: d))
            }
            result.day = date
            use(m)
        } else if let m = Rx.first("내일\\s*모레|낼\\s*모레|모레", text) {
            result.day = add(days: 2, to: today); use(m)
        } else if let m = Rx.first("글피", text) {
            result.day = add(days: 3, to: today); use(m)
        } else if let m = Rx.first("내일|낼(?=\\s|$)|명일", text) {
            result.day = add(days: 1, to: today); use(m)
        } else if let m = Rx.first("오늘|금일", text) {
            result.day = today; use(m)
        } else if let m = Rx.first("그저께|그제", text) {
            result.day = add(days: -2, to: today); use(m)
        } else if let m = Rx.first("어제", text) {
            result.day = add(days: -1, to: today); use(m)
        } else if let m = Rx.first("(\\d+)\\s*일\\s*(?:뒤|후)", text), let n = m.int(1) {
            result.day = add(days: n, to: today); use(m)
        } else if let m = Rx.first("(\\d+)\\s*주\\s*(?:뒤|후)", text), let n = m.int(1) {
            result.day = add(days: n * 7, to: today); use(m)
        } else if let m = Rx.first("(이번\\s*주|금주|다음\\s*주|담주|다다음\\s*주|지난\\s*주|저번\\s*주)?\\s*(월|화|수|목|금|토|일)요일", text),
                  let name = m.group(2), let target = weekdayIndex[name] {
            let prefix = Rx.replace("\\s+", in: m.group(1) ?? "", with: "")
            let offset = (target + 5) % 7   // 월요일부터 며칠째
            switch prefix {
            case "이번주", "금주": result.day = add(days: offset, to: monday(of: today))
            case "다음주", "담주": result.day = add(days: offset + 7, to: monday(of: today))
            case "다다음주": result.day = add(days: offset + 14, to: monday(of: today))
            case "지난주", "저번주": result.day = add(days: offset - 7, to: monday(of: today))
            default:
                // 요일만 말하면 오늘 이후 가장 가까운 그 요일
                let current = calendar.component(.weekday, from: today)
                result.day = add(days: (target - current + 7) % 7, to: today)
            }
            use(m)
        } else if let m = Rx.first("(?<![\\d월])(\\d{1,2})\\s*일(?!\\s*(?:뒤|후|동안|간|마다|째|정|과|이|을|은|도))(?=\\s|에|날|까지|부터|$)", text),
                  let d = m.int(1), (1...31).contains(d) {
            var parts = calendar.dateComponents([.year, .month], from: today)
            parts.day = d
            var date = calendar.date(from: parts)
            if let found = date, found < today { date = calendar.date(byAdding: .month, value: 1, to: found) }
            result.day = date
            use(m)
        }

        // ── 기간
        func setRange(_ match: Rx.Match, _ start: Date, _ end: Date, _ label: String) {
            result.rangeStart = start
            result.rangeEnd = end
            result.rangeLabel = label
            use(match)
        }
        if result.day == nil {
            let thisMonday = monday(of: today)
            if let m = Rx.first("이번\\s*주말|주말", text) {
                var saturday = add(days: 5, to: thisMonday)
                if add(days: 2, to: saturday) <= today { saturday = add(days: 7, to: saturday) }
                setRange(m, saturday, add(days: 2, to: saturday), "이번 주말")
            } else if let m = Rx.first("다다음\\s*주", text) {
                setRange(m, add(days: 14, to: thisMonday), add(days: 21, to: thisMonday), "다다음 주")
            } else if let m = Rx.first("다음\\s*주|담주|내주", text) {
                setRange(m, add(days: 7, to: thisMonday), add(days: 14, to: thisMonday), "다음 주")
            } else if let m = Rx.first("이번\\s*주|금주", text) {
                setRange(m, thisMonday, add(days: 7, to: thisMonday), "이번 주")
            } else if let m = Rx.first("지난\\s*주|저번\\s*주", text) {
                setRange(m, add(days: -7, to: thisMonday), thisMonday, "지난주")
            } else if let m = Rx.first("다음\\s*달|내달", text) {
                let first = calendar.date(from: calendar.dateComponents([.year, .month], from: today)) ?? today
                let start = calendar.date(byAdding: .month, value: 1, to: first) ?? first
                setRange(m, start, calendar.date(byAdding: .month, value: 1, to: start) ?? start, "다음 달")
            } else if let m = Rx.first("이번\\s*달|이달|금월", text) {
                let start = calendar.date(from: calendar.dateComponents([.year, .month], from: today)) ?? today
                setRange(m, start, calendar.date(byAdding: .month, value: 1, to: start) ?? start, "이번 달")
            }
        }

        // ── 시각
        if result.offsetDate == nil {
            let meridiem = "(오전|오후|아침|저녁|밤|새벽|낮|점심)?\\s*"
            if let m = Rx.first(meridiem + "(\\d{1,2})\\s*:\\s*(\\d{2})", text), let h = m.int(2), let min = m.int(3), h < 24, min < 60 {
                result.hour = adjust(h, m.group(1), explicit24: true)
                result.minute = min
                use(m)
            } else if let m = Rx.first(meridiem + "(\\d{1,2})\\s*시(?!간)\\s*(?:(\\d{1,2})\\s*분|(반))?", text), let h = m.int(2), h <= 24 {
                result.hour = adjust(h, m.group(1), explicit24: false)
                result.minute = m.int(3) ?? (m.group(4) != nil ? 30 : 0)
                use(m)
            } else if let m = Rx.first("정오", text) {
                result.hour = 12; result.minute = 0; use(m)
            } else if let m = Rx.first("자정", text) {
                result.hour = 0; result.minute = 0; use(m)
                if result.day == nil { result.day = add(days: 1, to: today) }
            }
        }
        return result
    }

    /// 오전·오후 말을 반영해 24시간제로 바꾼다. 아무 말이 없고 1~7시면 오후로 본다. ("3시에 회의" → 15시)
    private static func adjust(_ hour: Int, _ meridiem: String?, explicit24: Bool) -> Int {
        switch meridiem {
        case "오후", "저녁", "낮":
            return hour < 12 ? hour + 12 : hour
        case "밤":
            if hour == 12 { return 0 }
            return hour >= 6 && hour < 12 ? hour + 12 : hour
        case "오전", "아침", "새벽":
            return hour == 12 ? 0 : hour
        case "점심":
            return hour < 6 ? hour + 12 : hour
        default:
            if explicit24 { return hour == 24 ? 0 : hour }
            if hour == 24 { return 0 }
            return (1...7).contains(hour) ? hour + 12 : hour
        }
    }

    /// 날짜와 시각을 합쳐 하나의 시점으로 만든다. 날짜가 없고 시각이 이미 지났으면 내일로 본다.
    static func moment(_ when: ParsedWhen, now: Date, calendar: Calendar, fallbackDay: Date? = nil) -> Date? {
        if let offset = when.offsetDate { return offset }
        guard let hour = when.hour else { return nil }
        let base = when.day ?? fallbackDay ?? when.rangeStart
        let day = base ?? calendar.startOfDay(for: now)
        guard var date = calendar.date(bySettingHour: hour, minute: when.minute ?? 0, second: 0, of: day) else { return nil }
        if base == nil, date <= now {
            date = calendar.date(byAdding: .day, value: 1, to: date) ?? date
        }
        return date
    }

    /// 조회할 기간과 그 이름. 날짜가 없으면 nil.
    static func range(_ when: ParsedWhen, calendar: Calendar) -> (start: Date, end: Date, label: String)? {
        if let day = when.day {
            let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            return (day, end, dayLabel(day, calendar: calendar))
        }
        if let start = when.rangeStart, let end = when.rangeEnd {
            return (start, end, when.rangeLabel ?? "")
        }
        return nil
    }

    static func dayLabel(_ day: Date, calendar: Calendar, now: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "M월 d일 (E)"
        return formatter.string(from: day)
    }

    static func timeLabel(_ date: Date, calendar: Calendar) -> String {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let half = hour < 12 ? "오전" : "오후"
        let display = hour % 12 == 0 ? 12 : hour % 12
        return minute == 0 ? "\(half) \(display)시" : "\(half) \(display):" + (minute < 10 ? "0\(minute)" : "\(minute)")
    }

    /// 도구에 넘기는 형식 (기기 시간대 기준)
    static func wire(_ date: Date, calendar: Calendar) -> String {
        let p = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func two(_ value: Int?) -> String { let v = value ?? 0; return v < 10 ? "0\(v)" : "\(v)" }
        return "\(p.year ?? 2000)-\(two(p.month))-\(two(p.day))T\(two(p.hour)):\(two(p.minute)):00"
    }

    static func fromWire(_ text: String, calendar: Calendar) -> Date? {
        guard let m = Rx.first("(\\d{4})-(\\d{2})-(\\d{2})(?:[T ](\\d{2}):(\\d{2}))?", text),
              let y = m.int(1), let mo = m.int(2), let d = m.int(3) else { return nil }
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: m.int(4) ?? 0, minute: m.int(5) ?? 0))
    }
}
