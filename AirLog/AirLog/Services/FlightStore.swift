import Foundation
import Observation

/// 화면이 함께 쓰는 상태: 전광판, 검색용 하루치 운항편, 내 항공편, 내 정보.
@MainActor
@Observable
final class FlightStore {
    // 전광판
    var direction: Direction = .departure
    private(set) var board: [Flight] = []
    private(set) var isLoading = false
    private(set) var isPreview = false
    private(set) var notice: String?
    private(set) var updatedAt: Date?

    // 내 항공편 · 내 정보 (기기에만 저장)
    private(set) var saved: [Flight] = []
    var nickname: String {
        didSet { UserDefaults.standard.set(nickname, forKey: Keys.nickname) }
    }
    var userKey: String {
        didSet {
            UserDefaults.standard.set(userKey, forKey: Keys.userKey)
            dayCache.removeAll()
        }
    }

    private var dayCache: [Direction: (at: Date, flights: [Flight])] = [:]

    private enum Keys {
        static let saved = "airlog.saved"
        static let nickname = "airlog.nickname"
        static let userKey = "airlog.userKey"
    }

    init() {
        nickname = UserDefaults.standard.string(forKey: Keys.nickname) ?? ""
        userKey = UserDefaults.standard.string(forKey: Keys.userKey) ?? ""
        if let data = UserDefaults.standard.data(forKey: Keys.saved),
           let list = try? JSONDecoder().decode([Flight].self, from: data) {
            saved = list
        }
        if DebugShot.screen == "my" {
            // 스크린샷용 예시. 저장하지 않는다.
            nickname = "에어로거"
            saved = Array(SampleData.flights(.departure).prefix(4))
        }
    }

    /// 설정에서 넣은 키가 먼저, 없으면 빌드에 포함된 키
    var apiKey: String {
        let typed = userKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return typed }
        let built = Bundle.main.object(forInfoDictionaryKey: "DataGoKrKey") as? String ?? ""
        return built.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasKey: Bool { !apiKey.isEmpty }

    // MARK: 전광판

    /// 지금 시각 이후의 운항편 10편
    func refreshBoard() async {
        isLoading = true
        defer { isLoading = false }
        let now = Date()
        let direction = direction
        let all = await day(direction)
        guard direction == self.direction else { return }

        let clock = FlightAPI.clockString(now.addingTimeInterval(-10 * 60))
        let upcoming = all
            .filter { $0.masterFlightId.isEmpty }   // 공동운항편은 실제 운항편만
            .filter { max($0.scheduled, $0.estimated) >= clock }
            .sorted { ($0.scheduled, $0.flightId) < ($1.scheduled, $1.flightId) }
        board = Array(upcoming.prefix(10))
        updatedAt = now
    }

    /// 오늘 하루치 운항편. 1분 동안은 받아 둔 것을 다시 쓴다.
    private func day(_ direction: Direction) async -> [Flight] {
        if let cached = dayCache[direction], Date().timeIntervalSince(cached.at) < 60 {
            return cached.flights
        }
        guard hasKey else {
            isPreview = true
            notice = "인증키가 없어 미리보기 자료를 보여 드려요. 마이 › 인증키에서 넣을 수 있어요."
            return cacheSample(direction)
        }
        do {
            let flights = try await FlightAPI.flights(direction, key: apiKey, from: "0000", to: "2400")
            dayCache[direction] = (Date(), flights)
            isPreview = false
            notice = nil
            return flights
        } catch {
            isPreview = true
            notice = "\(error.localizedDescription) 미리보기 자료를 보여 드려요."
            return cacheSample(direction)
        }
    }

    private func cacheSample(_ direction: Direction) -> [Flight] {
        let flights = SampleData.flights(direction)
        dayCache[direction] = (Date(), flights)
        return flights
    }

    // MARK: 검색

    func search(_ query: String, direction: Direction) async -> [Flight] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        return await day(direction)
            .filter { $0.matches(trimmed) }
            .sorted { ($0.scheduled, $0.flightId) < ($1.scheduled, $1.flightId) }
    }

    /// 편명으로 오늘 운항편 찾기 (출발편 먼저)
    func lookup(flightId: String) async -> Flight? {
        let target = flightId.uppercased().replacingOccurrences(of: " ", with: "")
        for direction in [Direction.departure, .arrival] {
            let list = await day(direction)
            if let hit = list.first(where: { $0.flightId.uppercased() == target }) { return hit }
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
