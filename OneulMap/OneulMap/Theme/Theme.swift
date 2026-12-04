import SwiftUI
import UIKit

/// 디자인 토큰. 색은 라이트/다크 쌍으로만 정의한다.
enum Theme {
    static let brand = dynamic(light: 0x1F4DFF, dark: 0x5C7CFF)
    static let textPrimary = dynamic(light: 0x0B0D12, dark: 0xF5F6F8)
    static let textSecondary = dynamic(light: 0x5B6270, dark: 0x9BA1AD)
    static let elevated = dynamic(light: 0xF5F6F8, dark: 0x1C1C1E)
    static let divider = dynamic(light: 0xE4E6EB, dark: 0x2C2C2E)
    static let onTime = dynamic(light: 0x1A8F4C, dark: 0x3DDC84)
    static let delay = dynamic(light: 0xC77700, dark: 0xFFB340)
    static let alert = dynamic(light: 0xD92D20, dark: 0xFF6B5E)

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }

    enum Radius {
        static let control: CGFloat = 12
        static let sheet: CGFloat = 20
        static let badge: CGFloat = 6
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

enum Format {
    /// 2100초 -> "35분", 3900초 -> "1시간 5분"
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes)분" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h)시간" : "\(h)시간 \(m)분"
    }

    static func distance(_ meters: Double) -> String {
        if meters < 1000 { return "\(Int(meters.rounded()))m" }
        return String(format: "%.1fkm", meters / 1000)
    }

    static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
