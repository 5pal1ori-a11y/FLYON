import Foundation
import Observation

/// 화면이 함께 쓰는 상태: 전광판, 1주일치 운항편, 내 항공편, 내 정보.
@MainActor
@Observable
final class FlightStore {
    // 전광판
    var direction: Direction = .departure
    /// 기준 공항 IATA 코드
    var airportCode: String {
        didSet { UserDefaults.standard.set(airportCode, forKey: Keys.airport) }
    }
    /// 보고 있는 날 (오늘부터 7일 중 하나)
    var day: Date = FlightAPI.calendar.startOfDay(for: Date())

    private(set) var board: [Flight] = []
    private(set) var isLoading = false
    private(set) var isPreview = false
    private(set) var notice: String?
    private(set) var updatedAt: Date?
    /// 1주일치를 미리 받아 둔 날 수 (0~7)
    private(set) var weekLoaded = 0

    // 내 항공편 · 내 정보 (기기에만 저장)
    private(set) var saved: [Flight] = []
    var nickname: String {
        didSet { UserDefaults.standard.set(nickname, forKey: Keys.nickname) }
    }
    var userKey: String {
        didSet {
            UserDefaults.standard.set(userKey, forKey: Keys.userKey)
            cache.removeAll()
        }
    }

    private var cache: [String: (at: Date, flights: [Flight])] = [:]
    private var weekTask: Task<Void, Never>?

    private enum Keys {
        static let saved = "airlog.saved.v2"
        static let nickname = "airlog.nickname"
        static let userKey = "airlog.userKey"
        static let airport = "airlog.airport"
    }

    init() {
        nickname = UserDefaults.standard.string(forKey: Keys.nickname) ?? ""
        userKey = UserDefaults.standard.string(forKey: Keys.userKey) ?? ""
        airportCode = UserDefaults.standard.string(forKey: Keys.airport) ?? "ICN"
        if let data = UserDefaults.standard.data(forKey: Keys.saved),
           let list = try? JSONDecoder().decode([Flight].self, from: data) {
            saved = list
        }
        if DebugShot.screen == "my" {
            // 스크린샷용 예시. 저장하지 않는다.
            nickname = "에어로거"
            saved = Array(SampleData.flights(airport: "ICN", .departure, day: Date()).prefix(3))
                + Array(SampleData.flights(airport: "GMP", .departure, day: Date()).prefix(1))
        }
        if DebugShot.screen == "home-gmp" {
            airportCode = "GMP"
            day = FlightAPI.week()[2]
        }
    }

    var airport: Airport { Airport.find(airportCode) }
    var week: [Date] { FlightAPI.week() }
    var isToday: Bool { FlightAPI.calendar.isDateInToday(day) }

    /// 설정에서 넣은 키가 먼저, 없으면 빌드에 포함된 키
    var apiKey: String {
        let typed = userKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return typed }
        let built = Bundle.main.object(forInfoDictionaryKey: "DataGoKrKey") as? String ?? ""
        return built.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasKey: Bool { !apiKey.isEmpty }

    /// 전광판을 다시 그려야 하는 조건이 바뀌었는지 알아보는 값
    var boardKey: String { "\(airportCode)|\(direction.rawValue)|\(FlightAPI.dayString(day))" }

    // MARK: 전광판

    /// 오늘이면 지금 이후의 10편, 다른 날이면 그날 운항편
    func refreshBoard() async {
        let key = boardKey
        isLoading = true
        defer { if key == boardKey { isLoading = false } }
        let now = Date()
        // 날짜가 바뀌었으면 오늘로 되돌린다.
        if !week.contains(where: { FlightAPI.calendar.isDate($0, inSameDayAs: day) }) {
            day = FlightAPI.calendar.startOfDay(for: now)
        }
        let all = await flights(airportCode, direction, day)
            .filter { $0.masterFlightId.isEmpty }   // 공동운항편은 실제 운항편만
            .sorted { ($0.scheduled, $0.flightId) < ($1.scheduled, $1.flightId) }
        guard key == boardKey else { return }

        if isToday {
            let clock = FlightAPI.clockString(now.addingTimeInterval(-10 * 60))
            board = Array(all.filter { max($0.scheduled, $0.estimated) >= clock }.prefix(10))
        } else {
            board = Array(all.prefix(60))
        }
        updatedAt = now
        preloadWeek()
    }

    /// 검색과 등록이 바로 되도록 1주일치를 뒤에서 미리 받아 둔다.
    private func preloadWeek() {
        let airport = airportCode
        weekTask?.cancel()
        weekTask = Task { [weak self] in
            guard let self else { return }
            var count = 0
            for date in self.week {
                for direction in Direction.allCases {
                    if Task.isCancelled { return }
                    _ = await self.flights(airport, direction, date)
                }
                count += 1
                if airport == self.airportCode { self.weekLoaded = count }
            }
        }
    }

    /// 한 공항·방향·날짜의 운항편. 오늘은 1분, 다른 날은 30분 동안 받아 둔 것을 다시 쓴다.
    private func flights(_ airport: String, _ direction: Direction, _ date: Date) async -> [Flight] {
        let cacheKey = "\(airport)|\(direction.rawValue)|\(FlightAPI.dayString(date))"
        let life: TimeInterval = FlightAPI.calendar.isDateInToday(date) ? 60 : 30 * 60
        if let cached = cache[cacheKey], Date().timeIntervalSince(cached.at) < life {
            return cached.flights
        }
        func preview(_ message: String) -> [Flight] {
            isPreview = true
            notice = message
            let flights = SampleData.flights(airport: airport, direction, day: date)
            cache[cacheKey] = (Date(), flights)
            return flights
        }
        guard hasKey else {
            return preview("인증키가 없어 미리보기 자료를 보여 드려요. 마이 › 인증키에서 넣을 수 있어요.")
        }
        do {
            let flights = try await FlightAPI.flights(airport: airport, direction: direction, day: date, key: apiKey)
            cache[cacheKey] = (Date(), flights)
            isPreview = false
            notice = nil
            return flights
        } catch {
            return preview("\(error.localizedDescription) 미리보기 자료를 보여 드려요.")
        }
    }

    // MARK: 검색

    /// 지금 공항의 1주일치에서 찾는다. 날짜·시각 순.
    func search(_ query: String, direction: Direction) async -> [Flight] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        var hits: [Flight] = []
        for date in week {
            hits += await flights(airportCode, direction, date).filter { $0.matches(trimmed) }
        }
        return hits.sorted { ($0.date, $0.scheduled, $0.flightId) < ($1.date, $1.scheduled, $1.flightId) }
    }

    /// 편명으로 1주일 안의 가장 가까운 운항편 찾기 (지금 공항, 출발편 먼저)
    func lookup(flightId: String) async -> Flight? {
        let target = flightId.uppercased().replacingOccurrences(of: " ", with: "")
        let clock = FlightAPI.clockString(Date().addingTimeInterval(-30 * 60))
        for date in week {
            let today = FlightAPI.calendar.isDateInToday(date)
            for direction in Direction.allCases {
                let list = await flights(airportCode, direction, date)
                    .filter { $0.flightId.uppercased() == target }
                    .sorted { $0.scheduled < $1.scheduled }
                if let hit = list.first(where: { !today || max($0.scheduled, $0.estimated) >= clock }) {
                    return hit
                }
            }
        }
        // 오늘 이미 떠난 편이라도 있으면 그것을 보여 준다.
        for direction in Direction.allCases {
            if let hit = await flights(airportCode, direction, week[0]).first(where: { $0.flightId.uppercased() == target }) {
                return hit
            }
        }
        return nil
    }

    // MARK: 내 항공편

    func isSaved(_ flight: Flight) -> Bool {
        saved.contains { $0.id == flight.id }
    }

    func save(_ flight: Flight) {
        guard !isSaved(flight) else { return }
        saved.insert(flight, at: 0)
        persist()
    }

    func remove(_ flight: Flight) {
        saved.removeAll { $0.id == flight.id }
        persist()
    }

    func removeAll() {
        saved.removeAll()
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: Keys.saved)
        }
    }
}
