import Foundation

enum AppConfig {
    /// 백엔드 주소. Info.plist(PickoAPIBaseURL) → 디버그 실행 인자(-apiBaseURL) → 디버그 기본값(localhost) 순.
    static var apiBaseURL: URL? {
        #if DEBUG
        if let override = UserDefaults.standard.string(forKey: "apiBaseURL"), let url = URL(string: override) {
            return url
        }
        #endif
        if let raw = Bundle.main.object(forInfoDictionaryKey: "PickoAPIBaseURL") as? String,
           !raw.isEmpty, let url = URL(string: raw) {
            return url
        }
        #if DEBUG
        return URL(string: "http://localhost:8000")
        #else
        return nil
        #endif
    }

    static var isDebug: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }
}

/// 시뮬레이터 스크린샷용 화면 지정. 실행 인자 `-screenshotScreen <이름>`. 릴리스 빌드에서는 항상 nil.
enum DebugShot {
    static var screen: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "screenshotScreen")
        #else
        return nil
        #endif
    }
}
