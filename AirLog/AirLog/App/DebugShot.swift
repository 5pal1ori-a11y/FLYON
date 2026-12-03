import Foundation

/// 시뮬레이터 스크린샷용 화면 지정. (.github/workflows/airlog-screenshots.yml)
/// 실행 인자 `-screenshotScreen <이름>` 으로 원하는 화면을 바로 띄운다.
/// 릴리스 빌드에서는 항상 nil 이라 아무 동작도 하지 않는다.
enum DebugShot {
    static var screen: String? {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "screenshotScreen")
        #else
        return nil
        #endif
    }
}
