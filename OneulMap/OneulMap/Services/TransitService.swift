import CoreLocation
import Foundation
import MapKit

/// 서버(Supabase Edge Function `oneulmap-transit`)가 중계하는 실시간 도착 정보.
/// 공공 API 인증키는 서버에만 있고, 앱에는 공개용 anon 키만 들어간다.
struct SubwayArrival: Decodable, Identifiable {
    let id = UUID()
    let line: String
    let direction: String
    let heading: String
    let destination: String
    let message: String
    let position: String
    let seconds: Int?
    let express: Bool
    let lastTrain: Bool

    enum CodingKeys: String, CodingKey {
        case line, direction, heading, destination, message, position, seconds, express
        case lastTrain = "last_train"
    }
}

struct BusStop: Decodable, Identifiable, Hashable {
    let city: String
    let id: String
    let name: String
    let number: String
    let latitude: Double
    let longitude: Double
}

struct BusArrival: Decodable, Identifiable {
    let id = UUID()
    let route: String
    let routeType: String
    let seconds: Int?
    let stopsAway: Int?
    let lowFloor: Bool

    enum CodingKeys: String, CodingKey {
        case route, seconds
        case routeType = "route_type"
        case stopsAway = "stops_away"
        case lowFloor = "low_floor"
    }
}

/// 서버 응답 공통 틀. 출처와 받아 온 시각이 항상 따라온다.
struct TransitFeed<Item: Decodable>: Decodable {
    let source: String
    let realtime: Bool
    let fetchedAt: Date
    let items: [Item]

    enum CodingKeys: String, CodingKey {
        case source, realtime, items
        case fetchedAt = "fetched_at"
    }

    /// 받아 온 지 90초가 넘으면 지연된 정보로 표시한다.
    var isStale: Bool { Date().timeIntervalSince(fetchedAt) > 90 }
}

struct TransitFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum TransitService {
    private static let ref = (Bundle.main.object(forInfoDictionaryKey: "SupabaseProjectRef") as? String) ?? ""
    private static let anon = (Bundle.main.object(forInfoDictionaryKey: "SupabaseAnonKey") as? String) ?? ""

    /// 빌드에 서버 주소가 들어 있는지. 없으면 실시간 화면 대신 안내를 보여 준다.
    static var isConfigured: Bool { !ref.isEmpty && !anon.isEmpty }

    static func subwayArrivals(station: String) async throws -> TransitFeed<SubwayArrival> {
        try await get("subway", query: [URLQueryItem(name: "station", value: station)], unavailable: "지하철 실시간 정보가 서버에 아직 연결되지 않았어요.")
    }

    static func busStops(near coordinate: CLLocationCoordinate2D) async throws -> TransitFeed<BusStop> {
        try await get("bus/stops", query: [
            URLQueryItem(name: "lat", value: String(format: "%.5f", coordinate.latitude)),
            URLQueryItem(name: "lon", value: String(format: "%.5f", coordinate.longitude))
        ], unavailable: "버스 정보가 서버에 아직 연결되지 않았어요.")
    }

    static func busArrivals(stop: BusStop) async throws -> TransitFeed<BusArrival> {
        try await get("bus/arrivals", query: [
            URLQueryItem(name: "city", value: stop.city),
            URLQueryItem(name: "stop", value: stop.id)
        ], unavailable: "버스 정보가 서버에 아직 연결되지 않았어요.")
    }

    private static func get<T: Decodable>(_ path: String, query: [URLQueryItem], unavailable: String) async throws -> T {
        guard isConfigured,
              var components = URLComponents(string: "https://\(ref).supabase.co/functions/v1/oneulmap-transit/\(path)") else {
            throw TransitFailure(message: "이 빌드에는 서버 주소가 들어 있지 않아요.")
        }
        components.queryItems = query
        guard let url = components.url else { throw TransitFailure(message: "요청 주소를 만들지 못했어요.") }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue(anon, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(anon)", forHTTPHeaderField: "Authorization")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw TransitFailure(message: "서버에 연결하지 못했어요. 네트워크 연결을 확인해 주세요.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200:
            break
        case 503:
            throw TransitFailure(message: unavailable)
        case 429:
            throw TransitFailure(message: "오늘 공공 API 호출 한도를 넘었어요. 내일 다시 제공돼요.")
        case 404:
            throw TransitFailure(message: "서버에 실시간 도착 기능이 아직 배포되지 않았어요.")
        default:
            throw TransitFailure(message: "실시간 정보를 받지 못했어요. (\(status))")
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "날짜 형식 오류"))
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw TransitFailure(message: "서버 응답을 읽지 못했어요.")
        }
    }
}

/// 주변 지하철역. Apple 지도의 대중교통 장소에서 역만 골라낸다.
struct NearbyStation: Identifiable, Hashable {
    let id: String
    /// 지도에 표시된 이름 (예: "강남역")
    let displayName: String
    /// 실시간 API에 넘길 이름 (예: "강남")
    let queryName: String
    let distance: Double

    static func find(near location: CLLocation) async -> [NearbyStation] {
        let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: 1200)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.publicTransport])
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }

        var seen = Set<String>()
        var result: [NearbyStation] = []
        for item in response.mapItems {
            guard let name = item.name, let query = queryName(from: name), !seen.contains(query) else { continue }
            seen.insert(query)
            let point = CLLocation(latitude: item.placemark.coordinate.latitude, longitude: item.placemark.coordinate.longitude)
            result.append(NearbyStation(id: query, displayName: query + "역", queryName: query, distance: location.distance(from: point)))
        }
        return result.sorted { $0.distance < $1.distance }
    }

    /// "강남역 2호선", "강남역(2호선)" -> "강남". 역이 아닌 이름(버스 정류장 등)은 nil.
    static func queryName(from raw: String) -> String? {
        var name = raw
        if let paren = name.firstIndex(of: "(") { name = String(name[..<paren]) }
        let first = name.split(separator: " ").first.map(String.init) ?? name
        guard first.hasSuffix("역"), first.count >= 2 else { return nil }
        let trimmed = String(first.dropLast())
        // "서울역"은 실시간 API에서도 "서울"로 조회한다.
        return trimmed.isEmpty ? nil : trimmed
    }
}
