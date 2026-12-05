import CoreLocation
import MapKit

/// 위치 권한과 현재 위치. 위치는 메모리에만 두고 저장하지 않는다.
/// 기기 밖으로 나가는 경우는 Apple 지도 요청과 주변 버스 정류장 조회(TransitService)뿐이다.
final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var status: CLAuthorizationStatus = .notDetermined
    @Published var location: CLLocation?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        status = manager.authorizationStatus
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 50
    }

    var isAuthorized: Bool {
        status == .authorizedWhenInUse || status == .authorizedAlways
    }

    var isDenied: Bool {
        status == .denied || status == .restricted
    }

    /// 검색 결과를 현재 위치 주변으로 모으는 데 쓴다.
    var searchRegion: MKCoordinateRegion {
        MKCoordinateRegion(
            center: location?.coordinate ?? MapDefaults.center,
            latitudinalMeters: 30_000,
            longitudinalMeters: 30_000
        )
    }

    func start() {
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if isAuthorized {
            manager.startUpdatingLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        status = manager.authorizationStatus
        if isAuthorized { manager.startUpdatingLocation() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        location = locations.last
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 일시적인 실패는 다음 갱신에서 회복된다. 마지막 위치를 유지한다.
    }
}
