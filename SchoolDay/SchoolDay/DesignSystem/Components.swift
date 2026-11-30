import SwiftUI

/// 흰 배경 카드. 그림자·테두리 없이 배경색 차이로만 구분한다.
struct SDCard<Content: View>: View {
    var padding: CGFloat = SDSpace.xl
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.sdSurface, in: RoundedRectangle(cornerRadius: SDRadius.card, style: .continuous))
    }
}

/// 카드 제목 줄. 오른쪽에 "전체 보기" 같은 이동 버튼을 둘 수 있다.
struct SDCardHeader: View {
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SDSpace.s) {
            Text(title).font(.sdCardTitle).foregroundStyle(Color.sdText)
            if let subtitle {
                Text(subtitle).font(.sdCaption).foregroundStyle(Color.sdSubText)
            }
            Spacer(minLength: SDSpace.s)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text(actionTitle)
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                    .font(.sdCaptionStrong)
                    .foregroundStyle(Color.sdSubText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 빈 데이터 · 오류 상태
struct SDStateMessage: View {
    let systemImage: String
    let title: String
    var message: String? = nil
    var retryTitle: String = "다시 시도"
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: SDSpace.s) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(Color.sdSubText)
                .padding(.bottom, SDSpace.xs)
            Text(title).font(.sdBodyStrong).foregroundStyle(Color.sdText)
            if let message {
                Text(message).font(.sdCaption).foregroundStyle(Color.sdSubText)
                    .multilineTextAlignment(.center)
            }
            if let retry {
                Button(retryTitle, action: retry)
                    .font(.sdCaptionStrong)
                    .foregroundStyle(Color.sdPrimary)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, SDSpace.l)
    }
}

struct SDLoading: View {
    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.vertical, SDSpace.xxl)
    }
}

/// 데이터 상태 안내 (오프라인 캐시 / 샘플 모드)
struct SDNotice: View {
    enum Kind {
        case stale, truncated

        var text: String {
            switch self {
            case .stale: return "인터넷에 연결되지 않아 마지막으로 저장된 정보를 보여드려요."
            case .truncated: return "지금은 일부 정보만 불러올 수 있어요."
            }
        }

        var systemImage: String {
            self == .stale ? "wifi.slash" : "info.circle"
        }
    }

    let kind: Kind

    var body: some View {
        HStack(alignment: .top, spacing: SDSpace.s) {
            Image(systemName: kind.systemImage)
            Text(kind.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.sdCaption)
        .foregroundStyle(Color.sdSubText)
        .padding(.horizontal, SDSpace.l)
        .padding(.vertical, SDSpace.m)
        .background(Color.sdFill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
    }
}

/// 화면 하단의 주요 버튼
struct SDPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.sdBodyStrong)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(
                isEnabled ? Color.sdPrimary : Color.sdSubText.opacity(0.4),
                in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous)
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// 선택형 칩 (학교급, 식사 종류 등)
struct SDChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.sdCaptionStrong)
                .foregroundStyle(isSelected ? Color.white : Color.sdText)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(isSelected ? Color.sdPrimary : Color.sdFill, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// ‹ 제목 › 형태의 기간 이동 바 (주·일·월 공통)
struct SDPeriodBar: View {
    let title: String
    var resetTitle: String? = nil
    let onPrevious: () -> Void
    let onNext: () -> Void
    var onReset: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: SDSpace.xs) {
            arrow("chevron.left", label: "이전", action: onPrevious)
            Text(title)
                .font(.sdBodyStrong)
                .foregroundStyle(Color.sdText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
            if let resetTitle, let onReset {
                Button(resetTitle, action: onReset)
                    .font(.sdCaptionStrong)
                    .foregroundStyle(Color.sdPrimary)
                    .padding(.horizontal, SDSpace.m)
                    .frame(minHeight: 32)
                    .background(Color.sdPrimarySoft, in: Capsule())
                    .frame(minHeight: 44)
            }
            arrow("chevron.right", label: "다음", action: onNext)
        }
    }

    private func arrow(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.sdText)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// 시간표 한 교시 줄 (홈 · 시간표 공용)
struct PeriodRow: View {
    enum Status { case normal, current, next, done }

    let item: DisplayPeriod
    let timeLabel: String
    let status: Status

    var body: some View {
        HStack(spacing: SDSpace.m) {
            Text("\(item.period)")
                .font(.sdCaptionStrong)
                .monospacedDigit()
                .foregroundStyle(status == .current ? Color.white : Color.sdSubText)
                .frame(width: 28, height: 28)
                .background(status == .current ? Color.sdPrimary : Color.sdFill, in: Circle())

            RoundedRectangle(cornerRadius: 2)
                .fill(SubjectColor.color(index: item.colorIndex, subject: item.subject).opacity(status == .done ? 0.35 : 0.9))
                .frame(width: 4, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: SDSpace.xs) {
                    Text(item.subject)
                        .font(.sdBodyStrong)
                        .foregroundStyle(status == .done ? Color.sdSubText : Color.sdText)
                        .lineLimit(2)
                    if item.isEdited {
                        Image(systemName: "pencil")
                            .font(.caption2)
                            .foregroundStyle(Color.sdSubText)
                            .accessibilityLabel("직접 수정함")
                    }
                }
                Text(timeLabel)
                    .font(.sdCaption)
                    .monospacedDigit()
                    .foregroundStyle(Color.sdSubText)
                if !item.memo.isEmpty {
                    Text(item.memo)
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: SDSpace.s)

            if status == .current {
                tag("수업 중", foreground: .white, background: .sdPrimary)
            } else if status == .next {
                tag("다음", foreground: .sdPrimary, background: .sdPrimarySoft)
            }
        }
        .padding(.vertical, SDSpace.s)
        .padding(.horizontal, SDSpace.m)
        .background(
            status == .current ? Color.sdPrimarySoft : Color.clear,
            in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous)
        )
        .accessibilityElement(children: .combine)
    }

    private func tag(_ text: String, foreground: Color, background: Color) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, SDSpace.s)
            .padding(.vertical, SDSpace.xs)
            .background(background, in: Capsule())
    }

    /// 지금 시각 기준으로 각 교시의 상태를 계산한다.
    static func statuses(
        for entries: [DisplayPeriod], settings: PeriodSettings, isToday: Bool, nowMinutes: Int
    ) -> [Int: Status] {
        guard isToday else { return [:] }
        var result: [Int: Status] = [:]
        var foundNext = false
        for entry in entries.sorted(by: { $0.period < $1.period }) {
            let range = settings.range(for: entry.period)
            if nowMinutes >= range.end {
                result[entry.period] = .done
            } else if nowMinutes >= range.start {
                result[entry.period] = .current
            } else if !foundNext {
                result[entry.period] = .next
                foundNext = true
            }
        }
        return result
    }
}

/// 급식 메뉴 한 줄
struct DishRow: View {
    let dish: Dish
    var mark: DishMark = .none

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SDSpace.s) {
            Text(dish.name)
                .font(mark == .favorite ? .sdBodyStrong : .sdBody)
                .foregroundStyle(mark == .disliked ? Color.sdSubText : Color.sdText)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if mark == .favorite {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(Color.sdPrimary)
                    .accessibilityLabel("좋아하는 메뉴")
            } else if mark == .disliked {
                Image(systemName: "hand.thumbsdown")
                    .font(.caption)
                    .foregroundStyle(Color.sdSubText)
                    .accessibilityLabel("싫어하는 메뉴")
            }
            Spacer(minLength: SDSpace.s)
            if !dish.allergens.isEmpty {
                Text(dish.allergens.map(String.init).joined(separator: "·"))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Color.sdSubText)
                    .accessibilityLabel("알레르기 " + dish.allergens.map(Allergen.name).joined(separator: ", "))
            }
        }
    }
}
