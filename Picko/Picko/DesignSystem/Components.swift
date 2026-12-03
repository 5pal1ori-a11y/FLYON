import SwiftUI

// MARK: 버튼
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TextStyle.bodyStrong.font)
            .foregroundStyle(Theme.Palette.onInk)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Theme.Palette.ink.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.25),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TextStyle.bodyStrong.font)
            .foregroundStyle(Theme.Palette.ink.opacity(isEnabled ? 1 : 0.35))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(configuration.isPressed ? Theme.Palette.surfaceStrong : Theme.Palette.surface,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
    }
}

/// 원형 아이콘 버튼(터치 영역 44pt 이상)
struct IconButton: View {
    let systemName: String
    let label: String
    var filled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(filled ? Theme.Palette.onInk : Theme.Palette.ink)
                .frame(width: Theme.minTouch, height: Theme.minTouch)
                .background(filled ? Theme.Palette.ink : Theme.Palette.surface, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: 칩
struct Chip: View {
    let text: String
    var systemImage: String?
    var selected = false

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 12, weight: .semibold))
            }
            Text(text).font(TextStyle.callout.font).lineLimit(1)
        }
        .foregroundStyle(selected ? Theme.Palette.onInk : Theme.Palette.ink)
        .padding(.horizontal, 14)
        .frame(minHeight: 36)
        .background(selected ? Theme.Palette.ink : Theme.Palette.surface, in: Capsule())
    }
}

struct Tag: View {
    let text: String
    var color: Color = Theme.Palette.inkSecondary
    var background: Color = Theme.Palette.surfaceStrong

    var body: some View {
        Text(text)
            .font(.custom("Pretendard-SemiBold", size: 11, relativeTo: .caption2))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(background, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

// MARK: 섹션 제목
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).textStyle(.headline)
            Spacer()
            trailing()
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title: title, trailing: { EmptyView() })
    }
}

// MARK: 상태 화면(로딩·오류·빈 상태)
struct StateView: View {
    let systemImage: String
    let title: String
    var message: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Space.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(Theme.Palette.inkTertiary)
                .padding(.bottom, Theme.Space.xxs)
            Text(title).textStyle(.headline).multilineTextAlignment(.center)
            if let message {
                Text(message).textStyle(.callout, color: Theme.Palette.inkSecondary).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(SecondaryButtonStyle())
                    .frame(maxWidth: 200)
                    .padding(.top, Theme.Space.xs)
            }
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: .infinity)
    }
}

struct LoadingView: View {
    var text: String = "불러오는 중이에요"

    var body: some View {
        VStack(spacing: Theme.Space.sm) {
            ProgressView().controlSize(.regular)
            Text(text).textStyle(.callout, color: Theme.Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Space.xl)
    }
}

/// 안내·주의 문구(샘플 데이터, 공급처 장애 등)
struct NoticeBanner: View {
    enum Kind { case info, warning }
    let text: String
    var kind: Kind = .info

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.xs) {
            Image(systemName: kind == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(kind == .warning ? Theme.Palette.warning : Theme.Palette.inkTertiary)
                .padding(.top, 2)
            Text(text)
                .textStyle(.caption, color: kind == .warning ? Theme.Palette.warning : Theme.Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.sm)
        .background(kind == .warning ? Theme.Palette.warningSurface : Theme.Palette.surface,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
    }
}

// MARK: 상품 이미지
struct ProductImage: View {
    let url: URL?
    var size: CGFloat?
    var cornerRadius: CGFloat = Theme.Radius.md

    var body: some View {
        ZStack {
            Theme.Palette.surface
            if let url {
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        placeholder
                    default:
                        Color.clear
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    private var placeholder: some View {
        Image(systemName: "shippingbox")
            .font(.system(size: 22, weight: .light))
            .foregroundStyle(Theme.Palette.inkTertiary)
    }
}

// MARK: 가격
enum Format {
    private static let number: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        f.locale = Locale(identifier: "ko_KR")
        return f
    }()

    static func won(_ value: Decimal?) -> String {
        guard let value else { return "가격 확인 불가" }
        return (number.string(from: value as NSDecimalNumber) ?? "\(value)") + "원"
    }

    static func shipping(_ value: Decimal?) -> String {
        guard let value else { return "배송비 판매처 확인" }
        return value == 0 ? "무료배송" : "배송비 " + won(value)
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func dateTime(_ date: Date?) -> String {
        guard let date else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "M월 d일 a h:mm"
        return formatter.string(from: date)
    }
}

/// 가로로 흐르다 줄바꿈되는 칩 배치
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
