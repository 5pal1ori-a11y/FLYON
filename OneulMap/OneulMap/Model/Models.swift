import Foundation
import MapKit

/// 지도에서 고른 장소. 즐겨찾기와 최근 검색에 그대로 저장한다.
struct Place: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double

    init(name: String, address: String, coordinate: CLLocationCoordinate2D) {
        self.name = name
        self.address = address
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.id = String(format: "%.5f,%.5f,%@", coordinate.latitude, coordinate.longitude, name)
    }

    init(mapItem: MKMapItem) {
        let placemark = mapItem.placemark
        let name = mapItem.name ?? placemark.name ?? "선택한 위치"
        let address = placemark.title ?? ""
        self.init(name: name, address: address == name ? "" : address, coordinate: placemark.coordinate)
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var mapItem: MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        return item
    }
}

enum TravelMode: String, CaseIterable, Identifiable {
    case transit, driving, walking

    var id: String { rawValue }

    var label: String {
        switch self {
        case .transit: return "대중교통"
        case .driving: return "자동차"
        case .walking: return "도보"
        }
    }

    var systemImage: String {
        switch self {
        case .transit: return "tram.fill"
        case .driving: return "car.fill"
        case .walking: return "figure.walk"
        }
    }

    var transportType: MKDirectionsTransportType {
        switch self {
        case .transit: return .transit
        case .driving: return .automobile
        case .walking: return .walking
        }
    }

    /// Apple 지도 앱으로 넘길 때 쓰는 값
    var launchOption: String {
        switch self {
        case .transit: return MKLaunchOptionsDirectionsModeTransit
        case .driving: return MKLaunchOptionsDirectionsModeDriving
        case .walking: return MKLaunchOptionsDirectionsModeWalking
        }
    }
}

/// 경로 후보 하나. 어디서 언제 받은 값인지 항상 함께 들고 다닌다.
struct RouteOption: Identifiable {
    let id = UUID()
    let mode: TravelMode
    let travelTime: TimeInterval
    let distance: Double?
    let arrival: Date
    /// 지도에 그릴 선. 예상 시간만 받은 경우에는 없다.
    let polyline: MKPolyline?
    let steps: [String]
    let name: String
    let notices: [String]
    /// true면 상세 경로 없이 소요 시간 추정만 있는 결과
    let estimateOnly: Bool
    let source: String
    let fetchedAt: Date
}

enum LoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}

enum RouteSort: String, CaseIterable, Identifiable {
    case fastest, shortest

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fastest: return "빠른 순"
        case .shortest: return "거리 짧은 순"
        }
    }
}
