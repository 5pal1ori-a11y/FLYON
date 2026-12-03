import SwiftUI

/// 브랜드 정의. 서비스 이름·로고·포인트 색을 바꿀 때는 이 파일과 Assets(LogoMark, LogoWordmark, AppIcon)만 고친다.
/// 홈 화면에 보이는 앱 이름은 project.yml 의 CFBundleDisplayName.
enum Brand {
    static let name = "Picko"
    static let tagline = "사고 싶은 걸 말하면, 찾아서 비교해 드려요"
    static let logoMark = "LogoMark"
    static let logoWordmark = "LogoWordmark"

    /// 포인트 색(가격 하락·강조에만 제한적으로 사용)
    static let accentLight = UIColor(red: 1.00, green: 0.33, blue: 0.18, alpha: 1)   // #FF5430
    static let accentDark = UIColor(red: 1.00, green: 0.45, blue: 0.32, alpha: 1)

    static let supportEmailFallback = ""   // 서버 설정(legal.support_email)이 비어 있을 때 표시할 주소
}
