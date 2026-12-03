import SwiftUI

// AIRLOG 디자인 시스템.
// 어두운 화면 하나로 고정. 노랑은 시각·주요 버튼·선택 상태처럼 꼭 필요한 곳에만 쓴다.

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(
            .sRGB,
            red: Double((v >> 16) & 0xFF) / 255,
            green: Double((v >> 8) & 0xFF) / 255,
            blue: Double(v & 0xFF) / 255,
            opacity: 1
        )
    }
}

enum Palette {
    static let background = Color(hex: "#090A0D")
    static let surface = Color(hex: "#151820")
    static let raised = Color(hex: "#1C2029")
    static let hairline = Color(hex: "#232732")
    static let ink = Color(hex: "#F5F6F8")
    static let sub = Color(hex: "#858B99")
    static let faint = Color(hex: "#5A606D")

    static let brand = Color(hex: "#FFC629")
    static let onBrand = Color(hex: "#14120A")

    static let good = Color(hex: "#4FBF8B")
    static let warn = Color(hex: "#F2994A")
    static let bad = Color(hex: "#EB5757")

    /// 탑승권 종이색
    static let paper = Color(hex: "#F4F2EC")
    static let paperInk = Color(hex: "#15161A")
    static let paperSub = Color(hex: "#7C786C")
    static let paperLine = Color(hex: "#D9D5C9")
}

/// 8pt 기반 간격
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let xl: CGFloat = 32
    /// 화면 좌우 여백
    static let screen: CGFloat = 20
}

enum Radius {
    static let control: CGFloat = 12
    static let card: CGFloat = 16
}

/// 글자 크기 체계. 본문보다 작은 글씨는 caption(13) 하나만 쓴다.
extension Font {
    static let screenTitle = Font.system(size: 30, weight: .bold)
    static let sectionTitle = Font.system(size: 20, weight: .semibold)
    static let rowTitle = Font.system(size: 17, weight: .semibold)
    static let text = Font.system(size: 16, weight: .regular)
    static let textStrong = Font.system(size: 16, weight: .semibold)
    static let note = Font.system(size: 13, weight: .regular)
    static let noteStrong = Font.system(size: 13, weight: .semibold)

    /// 시각·편명·탑승구처럼 자리가 맞아야 하는 값
    static func code(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: 버튼

/// 누르면 살짝 어두워지는 공통 터치 반응
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// 화면에서 가장 중요한 동작 하나에만 쓰는 버튼
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.textStrong)
            .foregroundStyle(Palette.onBrand)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(Palette.brand, in: RoundedRectangle(cornerRadius: Radius.control + 2, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.textStrong)
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(Palette.raised, in: RoundedRectangle(cornerRadius: Radius.control + 2, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.35)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: 공통 조각

extension View {
    /// 내용을 묶는 면. 테두리 없이 배경색 차이로만 구분한다.
    func surface(padding: CGFloat = Space.m) -> some View {
        self
            .padding(padding)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// 탭 화면 맨 위 제목
struct ScreenTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.screenTitle)
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Space.s)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.sectionTitle)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title: title) { EmptyView() }
    }
}

/// 미리보기(가짜) 자료임을 알리는 표시
struct PreviewBadge: View {
    var body: some View {
        Text("미리보기")
            .font(.noteStrong)
            .foregroundStyle(Palette.warn)
            .padding(.horizontal, Space.s)
            .padding(.vertical, 3)
            .background(Palette.warn.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityLabel("실제 운항 정보가 아닌 미리보기 자료")
    }
}

/// 출발/도착 전환
struct DirectionSwitch: View {
    @Binding var selection: Direction
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Direction.allCases) { direction in
                let selected = direction == selection
                Button {
                    withAnimation(.snappy(duration: 0.22)) { selection = direction }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: direction.icon)
                            .font(.system(size: 14, weight: .semibold))
                        Text(direction.title)
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(selected ? Palette.ink : Palette.sub)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Palette.raised)
                                .matchedGeometryEffect(id: "selection", in: namespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// 내용이 없을 때의 안내
struct EmptyState: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: Space.s) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(Palette.faint)
                .padding(.bottom, Space.xs)
            Text(title)
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)
            Text(message)
                .font(.note)
                .foregroundStyle(Palette.sub)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xl)
        .padding(.horizontal, Space.m)
        .accessibilityElement(children: .combine)
    }
}
