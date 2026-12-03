import SwiftUI

enum Direction: String, Codable, CaseIterable, Identifiable {
    case departure, arrival
    var id: String { rawValue }
    var title: String { self == .departure ? "출발" : "도착" }
    var english: String { self == .departure ? "DEPARTURES" : "ARRIVALS" }
    var icon: String { self == .departure ? "airplane.departure" : "airplane.arrival" }
}

/// 조회할 수 있는 국내 공항
struct Airport: Identifiable, Hashable {
    let code: String
    /// 짧은 이름 (예: 김포)
    let city: String
    let name: String
    var id: String { code }

    static let all: [Airport] = [
        Airport(code: "ICN", city: "인천", name: "인천국제공항"),
        Airport(code: "GMP", city: "김포", name: "김포국제공항"),
        Airport(code: "CJU", city: "제주", name: "제주국제공항"),
        Airport(code: "PUS", city: "김해", name: "김해국제공항"),
        Airport(code: "TAE", city: "대구", name: "대구국제공항"),
        Airport(code: "CJJ", city: "청주", name: "청주국제공항"),
        Airport(code: "KWJ", city: "광주", name: "광주공항"),
        Airport(code: "MWX", city: "무안", name: "무안국제공항"),
        Airport(code: "USN", city: "울산", name: "울산공항"),
        Airport(code: "RSU", city: "여수", name: "여수공항"),
        Airport(code: "YNY", city: "양양", name: "양양국제공항"),
        Airport(code: "KPO", city: "포항경주", name: "포항경주공항"),
        Airport(code: "HIN", city: "사천", name: "사천공항"),
        Airport(code: "KUV", city: "군산", name: "군산공항"),
        Airport(code: "WJU", city: "원주", name: "원주공항"),
    ]

    static func find(_ code: String) -> Airport {
        all.first { $0.code == code } ?? all[0]
    }
}

/// 여객편 한 편. 화면에 필요한 값만 담는다.
struct Flight: Identifiable, Codable, Hashable {
    /// 기준 공항 IATA 코드 (이 공항에서 출발하거나 이 공항에 도착)
    var airport: String = "ICN"
    var direction: Direction
    /// 편명 (예: KE017)
    var flightId: String
    var airline: String
    /// 상대 공항 이름 (출발편이면 도착지, 도착편이면 출발지)
    var airportName: String
    /// 상대 공항 IATA 코드
    var airportCode: String
    /// yyyyMMdd
    var date: String
    /// HHmm 예정 시각
    var scheduled: String
    /// HHmm 변경 시각. 없으면 빈 문자열
    var estimated: String
    var gate: String
    /// T1 · 탑승동 · T2
    var terminal: String
    var checkin: String
    /// 출발 · 탑승중 · 지연 · 결항 같은 현황
    var remark: String
    /// 도착편의 수하물 수취대
    var carousel: String
    /// 도착편의 출구
    var exitGate: String
    /// 공동운항편이면 실제 운항편명
    var masterFlightId: String
    /// 미리보기(가짜) 자료 여부
    var isSample: Bool = false

    var id: String { "\(airport)-\(direction.rawValue)-\(date)-\(flightId)-\(scheduled)" }

    var scheduledText: String { Self.clock(scheduled) }
    var estimatedText: String { Self.clock(estimated) }
    var isTimeChanged: Bool { !estimated.isEmpty && estimated != scheduled }
    /// 화면에 보여 줄 시각. 변경 시각이 있으면 그것을 쓴다.
    var displayTime: String { isTimeChanged ? estimatedText : scheduledText }

    var dateText: String {
        guard date.count == 8 else { return "" }
        let m = date.dropFirst(4).prefix(2), d = date.suffix(2)
        return "\(Int(m) ?? 0)월 \(Int(d) ?? 0)일"
    }

    /// 요일까지 붙인 날짜 (예: 12월 5일 (금))
    var longDateText: String {
        guard let day = FlightAPI.date(fromDay: date) else { return dateText }
        return FlightAPI.label(day)
    }

    var status: FlightStatus { FlightStatus(remark: remark, changed: isTimeChanged) }

    static func clock(_ hhmm: String) -> String {
        guard hhmm.count == 4 else { return "--:--" }
        return "\(hhmm.prefix(2)):\(hhmm.suffix(2))"
    }

    /// 검색어가 편명·공항·항공사 중 하나에 들어 있는지
    func matches(_ query: String) -> Bool {
        let q = query.uppercased().replacingOccurrences(of: " ", with: "")
        guard !q.isEmpty else { return true }
        return flightId.uppercased().contains(q)
            || masterFlightId.uppercased().contains(q)
            || airportCode.uppercased().contains(q)
            || airportName.uppercased().replacingOccurrences(of: " ", with: "").contains(q)
            || airline.uppercased().replacingOccurrences(of: " ", with: "").contains(q)
    }
}

struct FlightStatus {
    let text: String
    let color: Color

    init(remark: String, changed: Bool) {
        let r = remark.trimmingCharacters(in: .whitespaces)
        if r.isEmpty {
            text = changed ? "시간변경" : "예정"
            color = changed ? Palette.warn : Palette.sub
        } else {
            text = r
            if r.contains("결항") || r.contains("회항") {
                color = Palette.bad
            } else if r.contains("지연") {
                color = Palette.warn
            } else if r.contains("탑승") || r.contains("마감") || r.contains("출발") || r.contains("도착") || r.contains("착륙") {
                color = Palette.good
            } else {
                color = Palette.ink
            }
        }
    }
}
