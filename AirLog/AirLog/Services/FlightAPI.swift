import Foundation

/// 공공데이터포털 운항 정보 조회.
/// - 인천(ICN): 인천국제공항공사 "여객편 주간 운항 현황" (B551177, StatusOfPassengerFlightsDeOdp) — 날짜별 조회
/// - 그 밖의 국내 공항: 한국공항공사 "항공기 운항정보"(오늘 현황)와 "운항 스케줄"(다른 날)
enum FlightAPI {
    private static let incheon = "https://apis.data.go.kr/B551177/StatusOfPassengerFlightsDeOdp"
    /// 한국공항공사 API는 http만 제공한다.
    private static let kac = "http://openapi.airport.co.kr/service/rest"

    enum Failure: LocalizedError {
        case badKey
        case server(String)
        case network

        var errorDescription: String? {
            switch self {
            case .badKey: return "인증키가 등록되지 않았거나 이 API에 활용 신청이 되어 있지 않아요."
            case .server(let message): return message
            case .network: return "네트워크에 연결할 수 없어요."
            }
        }
    }

    /// `airport` 공항의 `day` 하루 운항편
    static func flights(airport: String, direction: Direction, day: Date, key: String) async throws -> [Flight] {
        let dayText = dayString(day)
        if airport == "ICN" {
            let operation = direction == .departure ? "getPassengerDeparturesDeOdp" : "getPassengerArrivalsDeOdp"
            let items = try await rows("\(incheon)/\(operation)", key: key, query: [
                "type": "json", "lang": "K", "numOfRows": "3000", "pageNo": "1",
                "searchday": dayText, "from_time": "0000", "to_time": "2400",
            ])
            return items.compactMap { incheonFlight($0, direction: direction, day: dayText) }
        }

        if calendar.isDateInToday(day) {
            // 오늘은 실시간 현황(국내선 + 국제선)
            async let domestic = rows("\(kac)/FlightStatusList/getFlightStatusList", key: key, query: statusQuery(airport, direction, line: "D"))
            async let international = rows("\(kac)/FlightStatusList/getFlightStatusList", key: key, query: statusQuery(airport, direction, line: "I"))
            let first = try await domestic
            let second = (try? await international) ?? []
            return first.compactMap { kacStatusFlight($0, airport: airport, direction: direction, day: dayText, line: "국내선") }
                + second.compactMap { kacStatusFlight($0, airport: airport, direction: direction, day: dayText, line: "국제선") }
        }

        // 다른 날은 운항 스케줄
        let cityKey = direction == .departure ? "schDeptCityCode" : "schArrvCityCode"
        let query = ["schDate": dayText, cityKey: airport, "numOfRows": "1000", "pageNo": "1", "_type": "json"]
        async let domestic = rows("\(kac)/FlightScheduleList/getDflightScheduleList", key: key, query: query)
        async let international = rows("\(kac)/FlightScheduleList/getIflightScheduleList", key: key, query: query)
        let first = try await domestic
        let second = (try? await international) ?? []
        return first.compactMap { kacScheduleFlight($0, airport: airport, direction: direction, day: day, international: false) }
            + second.compactMap { kacScheduleFlight($0, airport: airport, direction: direction, day: day, international: true) }
    }

    private static func statusQuery(_ airport: String, _ direction: Direction, line: String) -> [String: String] {
        [
            "schStTime": "0000", "schEdTime": "2400", "schLineType": line,
            "schIOType": direction == .departure ? "O" : "I", "schAirCode": airport,
            "numOfRows": "1000", "pageNo": "1", "_type": "json",
        ]
    }

    // MARK: 행 → Flight

    private static func incheonFlight(_ row: [String: String], direction: Direction, day: String) -> Flight? {
        let flightId = pick(row, "flightId")
        let scheduledRaw = digits(pick(row, "scheduleDateTime"))
        guard !flightId.isEmpty, scheduledRaw.count >= 4 else { return nil }
        let estimatedRaw = digits(pick(row, "estimatedDateTime"))
        let isSlave = pick(row, "codeshare").lowercased() == "slave"
        return Flight(
            airport: "ICN",
            direction: direction,
            flightId: flightId,
            airline: pick(row, "airline"),
            airportName: pick(row, "airport"),
            airportCode: pick(row, "airportCode"),
            date: scheduledRaw.count >= 12 ? String(scheduledRaw.prefix(8)) : day,
            scheduled: String(scheduledRaw.suffix(4)),
            estimated: estimatedRaw.count >= 4 ? String(estimatedRaw.suffix(4)) : "",
            gate: pick(row, "gatenumber"),
            terminal: terminalName(pick(row, "terminalid")),
            checkin: pick(row, "chkinrange"),
            remark: pick(row, "remark"),
            carousel: pick(row, "carousel"),
            exitGate: pick(row, "exitnumber"),
            masterFlightId: isSlave ? pick(row, "masterflightid") : ""
        )
    }

    private static func kacStatusFlight(_ row: [String: String], airport: String, direction: Direction, day: String, line: String) -> Flight? {
        let flightId = pick(row, "airFln", "flightId")
        let scheduled = digits(pick(row, "std", "scheduledatetime"))
        guard !flightId.isEmpty, scheduled.count >= 4 else { return nil }
        let estimated = digits(pick(row, "etd", "estimateddatetime"))
        return Flight(
            airport: airport,
            direction: direction,
            flightId: flightId,
            airline: pick(row, "airlineKorean", "airline"),
            airportName: direction == .departure ? pick(row, "arrivedKor", "arrived") : pick(row, "boardingKor", "boarding"),
            airportCode: pick(row, "city"),
            date: day,
            scheduled: String(scheduled.suffix(4)),
            estimated: estimated.count >= 4 ? String(estimated.suffix(4)) : "",
            gate: direction == .departure ? pick(row, "gate") : "",
            terminal: line,
            checkin: "",
            remark: pick(row, "rmkKor", "rmk"),
            carousel: "",
            exitGate: "",
            masterFlightId: ""
        )
    }

    private static func kacScheduleFlight(_ row: [String: String], airport: String, direction: Direction, day: Date, international: Bool) -> Flight? {
        let prefix = international ? "international" : "domestic"
        let flightId = pick(row, "\(prefix)Num")
        guard !flightId.isEmpty else { return nil }

        // 요일별 운항 여부 (Y/N). 값이 있으면 그 요일에 뜨는 편만 남긴다.
        let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let weekday = weekdays[calendar.component(.weekday, from: day) - 1]
        let flag = pick(row, "\(prefix)\(weekday)").uppercased()
        if flag == "N" { return nil }

        let time: String
        let name: String
        let code: String
        if international {
            let io = pick(row, "internationalIoType").uppercased()
            if io == "IN", direction == .departure { return nil }
            if io == "OUT", direction == .arrival { return nil }
            time = digits(pick(row, "internationalTime"))
            name = pick(row, "city")
            code = pick(row, "cityCode")
        } else if direction == .departure {
            time = digits(pick(row, "domesticStartTime"))
            name = pick(row, "arrivalcity")
            code = pick(row, "arrivalcityCode")
        } else {
            time = digits(pick(row, "domesticArrivalTime"))
            name = pick(row, "startcity")
            code = pick(row, "startcityCode")
        }
        guard time.count >= 4 else { return nil }
        return Flight(
            airport: airport,
            direction: direction,
            flightId: flightId,
            airline: pick(row, "airlineKorean", "airline"),
            airportName: name,
            airportCode: code,
            date: dayString(day),
            scheduled: String(time.suffix(4)),
            estimated: "",
            gate: "",
            terminal: international ? "국제선" : "국내선",
            checkin: "",
            remark: "",
            carousel: "",
            exitGate: "",
            masterFlightId: ""
        )
    }

    // MARK: 요청과 응답 해석

    private static func rows(_ address: String, key: String, query: [String: String]) async throws -> [[String: String]] {
        var parts = URLComponents()
        parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // 인증키는 이미 인코딩된 형태로 발급되는 경우가 있어 직접 붙인다.
        let encodedKey = key.contains("%")
            ? key
            : (key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key)
        guard let url = URL(string: "\(address)?serviceKey=\(encodedKey)&\(parts.percentEncodedQuery ?? "")") else {
            throw Failure.network
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(for: request)
        } catch {
            throw Failure.network
        }
        return try parse(data)
    }

    /// JSON이든 XML이든 item 들을 글자 사전으로 돌려준다.
    static func parse(_ data: Data) throws -> [[String: String]] {
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let fault = root["OpenAPI_ServiceResponse"] as? [String: Any],
               let header = fault["cmmMsgHeader"] as? [String: Any] {
                try check(code: string(header["returnReasonCode"]), message: string(header["returnAuthMsg"]))
                throw Failure.server("운항 정보를 받지 못했어요.")
            }
            guard let response = root["response"] as? [String: Any] else {
                throw Failure.server("운항 정보를 읽지 못했어요.")
            }
            if let header = response["header"] as? [String: Any] {
                try check(code: string(header["resultCode"]), message: string(header["resultMsg"]))
            }
            guard let body = response["body"] as? [String: Any] else { return [] }
            // items 는 배열, {item: ...}, 빈 문자열 세 가지 모양으로 올 수 있다.
            var list: [[String: Any]] = []
            if let direct = body["items"] as? [[String: Any]] {
                list = direct
            } else if let wrap = body["items"] as? [String: Any] {
                if let many = wrap["item"] as? [[String: Any]] { list = many }
                else if let one = wrap["item"] as? [String: Any] { list = [one] }
            }
            return list.map { $0.mapValues { string($0) } }
        }

        let reader = ItemReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { throw Failure.server("운항 정보를 읽지 못했어요.") }
        try check(code: reader.code, message: reader.message)
        return reader.items
    }

    private static func check(code: String, message: String) throws {
        let code = code.trimmingCharacters(in: .whitespaces)
        guard !code.isEmpty, code != "00", code != "0" else { return }
        if ["20", "30", "31", "32"].contains(code) { throw Failure.badKey }
        // 03: 자료 없음
        if code == "03" { return }
        throw Failure.server(message.isEmpty ? "운항 정보를 받지 못했어요. (\(code))" : message)
    }

    /// XML 응답에서 <item> 들과 결과 코드를 모은다.
    private final class ItemReader: NSObject, XMLParserDelegate {
        var items: [[String: String]] = []
        var code = ""
        var message = ""
        private var current: [String: String]?
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            text = ""
            if name == "item" { current = [:] }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if name == "item" {
                if let current { items.append(current) }
                current = nil
            } else if current != nil {
                current?[name] = value
            } else if name == "resultCode" || name == "returnReasonCode" {
                code = value
            } else if name == "resultMsg" || name == "returnAuthMsg" {
                message = value
            }
            text = ""
        }
    }

    // MARK: 도우미

    static func terminalName(_ id: String) -> String {
        switch id.uppercased() {
        case "P01": return "T1"
        case "P02": return "탑승동"
        case "P03": return "T2"
        case "C01", "C02", "C03": return "화물"
        default: return id
        }
    }

    /// 한국 시각 기준 달력
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul") ?? .current
        calendar.locale = Locale(identifier: "ko_KR")
        return calendar
    }()

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = format
        return f
    }

    static func dayString(_ date: Date) -> String { formatter("yyyyMMdd").string(from: date) }
    static func clockString(_ date: Date) -> String { formatter("HHmm").string(from: date) }
    static func date(fromDay day: String) -> Date? { formatter("yyyyMMdd").date(from: day) }
    /// 12월 5일 (금)
    static func label(_ date: Date) -> String { formatter("M월 d일 (E)").string(from: date) }
    static func weekdayLabel(_ date: Date) -> String { formatter("E").string(from: date) }
    static func dayNumber(_ date: Date) -> String { formatter("d").string(from: date) }

    /// 오늘부터 7일
    static func week(from now: Date = Date()) -> [Date] {
        let start = calendar.startOfDay(for: now)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private static func pick(_ row: [String: String], _ keys: String...) -> String {
        for key in keys {
            if let value = row[key], !value.isEmpty { return value }
        }
        return ""
    }

    private static func string(_ value: Any?) -> String {
        switch value {
        case let s as String: return s.trimmingCharacters(in: .whitespacesAndNewlines)
        case let n as NSNumber: return n.stringValue
        default: return ""
        }
    }

    private static func digits(_ text: String) -> String {
        text.filter(\.isNumber)
    }
}
