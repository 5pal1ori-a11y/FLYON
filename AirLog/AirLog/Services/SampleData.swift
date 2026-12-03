import Foundation

/// 인증키가 없거나 연결에 실패했을 때 화면을 채우는 미리보기 자료.
/// 실제 운항 정보가 아니며, 화면에는 항상 "미리보기"로 표시한다.
enum SampleData {
    private static let departures: [(String, String, String, String, String, String)] = [
        // 편명, 항공사, 공항, 코드, 터미널, 탑승구
        ("KE017", "대한항공", "로스앤젤레스", "LAX", "T2", "251"),
        ("OZ102", "아시아나항공", "도쿄/나리타", "NRT", "T1", "32"),
        ("7C1102", "제주항공", "오사카/간사이", "KIX", "T1", "112"),
        ("KE081", "대한항공", "뉴욕", "JFK", "T2", "248"),
        ("SQ607", "싱가포르항공", "싱가포르", "SIN", "T1", "41"),
        ("LJ201", "진에어", "후쿠오카", "FUK", "T2", "233"),
        ("TW251", "티웨이항공", "방콕", "BKK", "T1", "125"),
        ("OZ541", "아시아나항공", "프랑크푸르트", "FRA", "T1", "17"),
        ("KE901", "대한항공", "파리", "CDG", "T2", "254"),
        ("VN417", "베트남항공", "하노이", "HAN", "T1", "104"),
        ("CX417", "캐세이퍼시픽항공", "홍콩", "HKG", "T1", "36"),
        ("BX164", "에어부산", "타이베이", "TPE", "T1", "119"),
        ("KE623", "대한항공", "마닐라", "MNL", "T2", "262"),
        ("EK323", "에미레이트항공", "두바이", "DXB", "T1", "24"),
    ]

    static func flights(_ direction: Direction, now: Date = Date()) -> [Flight] {
        let calendar = Calendar(identifier: .gregorian)
        let remarksOut = ["탑승중", "탑승마감", "", "", "지연", "", "", "", "결항", "", "", "", "", ""]
        let remarksIn = ["도착", "착륙", "", "", "지연", "", "", "", "", "", "", "", "", ""]
        return departures.enumerated().map { index, row in
            let time = calendar.date(byAdding: .minute, value: 12 + index * 17, to: now) ?? now
            let scheduled = FlightAPI.clockString(time)
            let remark = (direction == .departure ? remarksOut : remarksIn)[index]
            let delayed = remark == "지연"
            let late = calendar.date(byAdding: .minute, value: 45, to: time) ?? time
            return Flight(
                direction: direction,
                flightId: row.0,
                airline: row.1,
                airportName: row.2,
                airportCode: row.3,
                date: FlightAPI.dayString(time),
                scheduled: scheduled,
                estimated: delayed ? FlightAPI.clockString(late) : scheduled,
                gate: row.5,
                terminal: row.4,
                checkin: direction == .departure ? ["A", "C", "F", "H", "K", "M"][index % 6] : "",
                remark: remark,
                carousel: direction == .arrival ? "\(index % 12 + 3)" : "",
                exitGate: direction == .arrival ? ["A", "B", "C", "D", "E", "F"][index % 6] : "",
                masterFlightId: "",
                isSample: true
            )
        }
    }
}
