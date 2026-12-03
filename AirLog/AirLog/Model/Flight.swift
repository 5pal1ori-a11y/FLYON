import SwiftUI

enum Direction: String, Codable, CaseIterable, Identifiable {
    case departure, arrival
    var id: String { rawValue }
    var title: String { self == .departure ? "출발" : "도착" }
    var english: String { self == .departure ? "DEPARTURES" : "ARRIVALS" }
    var icon: String { self == .departure ? "airplane.departure" : "airplane.arrival" }
}

/// 인천국제공항 여객편 한 편. 화면에 필요한 값만 담는다.
struct Flight: Identifiable, Codable, Hashable {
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

    var id: String { "\(direction.rawValue)-\(date)-\(flightId)-\(scheduled)" }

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
            } else if r.contains("탑승") || r.contains("마감") {
                color = Palette.good
            } else if r.contains("출발") || r.contains("도착") || r.contains("착륙") {
                color = Palette.info
            } else {
                color = Palette.amber
            }
        }
    }
}
