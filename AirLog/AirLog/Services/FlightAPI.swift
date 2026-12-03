import Foundation

/// 공공데이터포털 · 인천국제공항공사 "여객편 운항현황(다국어)" 조회.
/// 명세: https://www.data.go.kr (기관코드 B551177, StatusOfPassengerFlightsOdp)
enum FlightAPI {
    private static let base = "https://apis.data.go.kr/B551177/StatusOfPassengerFlightsOdp"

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

    /// 오늘 하루 중 `from`~`to`(HHmm) 사이의 운항편
    static func flights(_ direction: Direction, key: String, from: String, to: String) async throws -> [Flight] {
        let operation = direction == .departure ? "getPassengerDeparturesOdp" : "getPassengerArrivalsOdp"
        var parts = URLComponents(string: "\(base)/\(operation)")
        parts?.queryItems = [
            URLQueryItem(name: "type", value: "json"),
            URLQueryItem(name: "lang", value: "K"),
            URLQueryItem(name: "numOfRows", value: "2000"),
            URLQueryItem(name: "pageNo", value: "1"),
            URLQueryItem(name: "from_time", value: from),
            URLQueryItem(name: "to_time", value: to),
        ]
        // 인증키는 이미 인코딩된 형태로 발급되는 경우가 있어 직접 붙인다.
        let encodedKey = key.contains("%")
            ? key
            : (key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key)
        guard let query = parts?.percentEncodedQuery,
              let url = URL(string: "\(base)/\(operation)?serviceKey=\(encodedKey)&\(query)") else {
            throw Failure.network
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(for: request)
        } catch {
            throw Failure.network
        }
        return try parse(data, direction: direction)
    }

    static func parse(_ data: Data, direction: Direction) throws -> [Flight] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            // 인증 오류는 XML로 내려오는 경우가 있다.
            let text = String(data: data, encoding: .utf8) ?? ""
            if text.contains("SERVICE_KEY") || text.contains("SERVICE KEY") { throw Failure.badKey }
            throw Failure.server("운항 정보를 읽지 못했어요.")
        }
        if let fault = root["OpenAPI_ServiceResponse"] as? [String: Any],
           let header = fault["cmmMsgHeader"] as? [String: Any] {
            let code = string(header["returnReasonCode"])
            if ["20", "30", "31", "32"].contains(code) { throw Failure.badKey }
            throw Failure.server(string(header["returnAuthMsg"]).isEmpty ? "운항 정보를 받지 못했어요." : string(header["returnAuthMsg"]))
        }
        guard let response = root["response"] as? [String: Any] else {
            throw Failure.server("운항 정보를 읽지 못했어요.")
        }
        if let header = response["header"] as? [String: Any] {
            let code = string(header["resultCode"])
            if !code.isEmpty, code != "00" {
                if ["20", "30", "31", "32"].contains(code) { throw Failure.badKey }
                throw Failure.server(string(header["resultMsg"]))
            }
        }
        guard let body = response["body"] as? [String: Any] else { return [] }

        // items 는 배열, {item: ...}, 빈 문자열 세 가지 모양으로 올 수 있다.
        var rows: [[String: Any]] = []
        if let list = body["items"] as? [[String: Any]] {
            rows = list
        } else if let wrap = body["items"] as? [String: Any] {
            if let list = wrap["item"] as? [[String: Any]] { rows = list }
            else if let one = wrap["item"] as? [String: Any] { rows = [one] }
        }

        let today = dayString(Date())
        return rows.compactMap { row in
            let flightId = string(row["flightId"])
            let scheduledRaw = digits(string(row["scheduleDateTime"]))
            guard !flightId.isEmpty, scheduledRaw.count >= 4 else { return nil }
            let estimatedRaw = digits(string(row["estimatedDateTime"]))
            let isSlave = string(row["codeshare"]).lowercased() == "slave"
            return Flight(
                direction: direction,
                flightId: flightId,
                airline: string(row["airline"]),
                airportName: string(row["airport"]),
                airportCode: string(row["airportCode"]),
                date: scheduledRaw.count >= 12 ? String(scheduledRaw.prefix(8)) : today,
                scheduled: String(scheduledRaw.suffix(4)),
                estimated: estimatedRaw.count >= 4 ? String(estimatedRaw.suffix(4)) : "",
                gate: string(row["gatenumber"]),
                terminal: terminalName(string(row["terminalid"])),
                checkin: string(row["chkinrange"]),
                remark: string(row["remark"]),
                carousel: string(row["carousel"]),
                exitGate: string(row["exitnumber"]),
                masterFlightId: isSlave ? string(row["masterflightid"]) : ""
            )
        }
    }

    static func terminalName(_ id: String) -> String {
        switch id.uppercased() {
        case "P01": return "T1"
        case "P02": return "탑승동"
        case "P03": return "T2"
        case "C01", "C02", "C03": return "화물"
        default: return id
        }
    }

    static func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Seoul")
        f.dateFormat = "yyyyMMdd"
        return f.string(from: date)
    }

    static func clockString(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Seoul")
        f.dateFormat = "HHmm"
        return f.string(from: date)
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
