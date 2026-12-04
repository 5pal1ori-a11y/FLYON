import MapKit
import SwiftUI

@main
struct OneulMapApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var store = Store()
    @StateObject private var location = LocationManager()
    @StateObject private var calendar = CalendarService()

    var body: some Scene {
        WindowGroup {
            HomeMapView()
                .environmentObject(model)
                .environmentObject(store)
                .environmentObject(location)
                .environmentObject(calendar)
                .tint(Theme.brand)
        }
    }
}

enum MapDefaults {
    /// 위치 권한이 없을 때 보여 줄 중심(서울시청)
    static let center = CLLocationCoordinate2D(latitude: 37.5663, longitude: 126.9779)
}

/// 지도 화면의 상태: 고른 장소, 경로 후보, 지도 카메라
@MainActor
final class AppModel: ObservableObject {
    enum Panel: Equatable {
        case idle
        case place(Place)
        case routes(Place)
    }

    @Published var panel: Panel = .idle
    @Published var camera: MapCameraPosition = .userLocation(
        fallback: .region(MKCoordinateRegion(center: MapDefaults.center, latitudinalMeters: 6000, longitudinalMeters: 6000))
    )
    @Published var mode: TravelMode = .transit
    @Published var sort: RouteSort = .fastest
    @Published var options: [RouteOption] = []
    @Published var selectedRouteID: UUID?
    @Published var routeState: LoadState = .idle

    private let provider: RouteProvider
    private var loadToken = UUID()

    init(provider: RouteProvider = AppleRouteProvider()) {
        self.provider = provider
    }

    var focusedPlace: Place? {
        switch panel {
        case .idle: return nil
        case .place(let place), .routes(let place): return place
        }
    }

    var sortedOptions: [RouteOption] {
        switch sort {
        case .fastest:
            return options.sorted { $0.travelTime < $1.travelTime }
        case .shortest:
            return options.sorted { ($0.distance ?? .greatestFiniteMagnitude) < ($1.distance ?? .greatestFiniteMagnitude) }
        }
    }

    var selectedOption: RouteOption? {
        options.first { $0.id == selectedRouteID }
    }

    func select(_ place: Place) {
        resetRoutes()
        panel = .place(place)
        camera = .region(MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500))
    }

    func showRoutes(to place: Place, mode: TravelMode? = nil) {
        if let mode { self.mode = mode }
        panel = .routes(place)
        Task { await loadRoutes() }
    }

    func close() {
        resetRoutes()
        panel = .idle
    }

    func backToPlace() {
        guard case .routes(let place) = panel else { return }
        select(place)
    }

    func choose(_ option: RouteOption) {
        selectedRouteID = option.id
        focusCamera(on: option)
    }

    func loadRoutes() async {
        guard case .routes(let place) = panel else { return }
        let token = UUID()
        loadToken = token
        routeState = .loading
        options = []
        selectedRouteID = nil
        do {
            let result = try await provider.routes(from: nil, to: place, mode: mode)
            guard loadToken == token else { return }
            options = result
            if result.isEmpty {
                routeState = .failed("이 구간의 \(mode.label) 경로가 없어요.")
            } else {
                routeState = .loaded
                if let first = sortedOptions.first { choose(first) }
            }
        } catch {
            guard loadToken == token else { return }
            routeState = .failed(error.localizedDescription)
        }
    }

    /// 경로 상세 안내는 Apple 지도 앱에서 이어서 한다.
    func openInMaps(_ place: Place) {
        place.mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: mode.launchOption])
    }

    private func resetRoutes() {
        loadToken = UUID()
        options = []
        selectedRouteID = nil
        routeState = .idle
    }

    private func focusCamera(on option: RouteOption) {
        guard let polyline = option.polyline else { return }
        let rect = polyline.boundingMapRect
        // 아래 패널에 가리지 않도록 아래쪽 여백을 넉넉히 둔다.
        let padded = rect.insetBy(dx: -rect.size.width * 0.25, dy: -rect.size.height * 0.6)
        camera = .rect(padded)
    }
}
