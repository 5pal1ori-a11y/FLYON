import SwiftUI

// MARK: - 면

/// 섹션 사이의 굵은 회색 띠. 화면 좌우 끝까지 닿는다. (부모의 좌우 여백만큼 바깥으로 늘린다)
struct SDBand: View {
    var horizontalInset: CGFloat = SDSpace.xl

    var body: some View {
        Color.sdBand
            .frame(height: 10)
            .padding(.horizontal, -horizontalInset)
            .accessibilityHidden(true)
    }
}

/// 카드 없이 배경 위에 바로 놓는 섹션 머리줄: 큰 제목 + 오른쪽 "전체 보기 ›"
struct SDFlatHeader: View {
    let title: String
    var detail: String? = nil
    var more: String? = nil
    var moreLabel: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SDSpace.s) {
            Text(title)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(Color.sdText)
            if let detail {
                Text(detail).font(.sdSub).foregroundStyle(Color.sdSubText).lineLimit(1)
            }
            Spacer(minLength: SDSpace.s)
            if let more, let action {
                Button(action: action) { SDMoreLabel(title: more) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(moreLabel ?? more)
            }
        }
    }
}

extension View {
    /// 카드 면: 흰 바탕 + 가는 테두리. 그림자는 쓰지 않는다.
    func sdCard(radius: CGFloat = SDRadius.card) -> some View {
        background(Color.sdSurface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.sdCardBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            )
    }
}

/// 흰 면. 그림자·테두리 없이 배경색 차이로만 구분한다.
struct SDCard<Content: View>: View {
    var padding: CGFloat = SDSpace.l
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sdCard()
    }
}

/// 섹션 제목. 카드 밖(배경 위)에 둔다.
struct SDSectionHeader<Trailing: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SDSpace.s) {
            Text(title).font(.sdSection).foregroundStyle(Color.sdText)
            if let detail {
                Text(detail).font(.sdCaption).foregroundStyle(Color.sdSubText).lineLimit(1)
            }
            Spacer(minLength: SDSpace.s)
            trailing
        }
        .padding(.horizontal, SDSpace.xs)
    }
}

extension SDSectionHeader where Trailing == EmptyView {
    init(title: String, detail: String? = nil) {
        self.init(title: title, detail: detail) { EmptyView() }
    }
}

/// 섹션 제목 오른쪽의 "전체 보기 ›"
struct SDMoreLabel: View {
    let title: String

    var body: some View {
        HStack(spacing: 2) {
            Text(title)
            Image(systemName: "chevron.right").imageScale(.small)
        }
        .font(.sdCaptionStrong)
        .foregroundStyle(Color.sdSubText)
        // 터치 영역은 44pt를 지키되, 섹션 제목 줄의 높이는 키우지 않는다.
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .padding(.vertical, -11)
    }
}

// MARK: - 바텀 시트

/// 입력용 바텀 시트의 공통 틀: 제목 + 닫기, 내용, 아래쪽 주요 버튼.
/// 배경을 불투명하게 깔아 뒤 화면이 비치지 않게 한다.
struct SDSheet<Content: View>: View {
    let title: String
    let primaryTitle: String
    var isPrimaryEnabled = true
    let onPrimary: () -> Void
    @ViewBuilder var content: Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.sdSection)
                    .foregroundStyle(Color.sdText)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Color.sdSecondaryText)
                        .frame(width: 32, height: 32)
                        .background(Color.sdFill, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("닫기")
            }
            .padding(.leading, SDSpace.xl)
            .padding(.trailing, SDSpace.m)
            .padding(.top, SDSpace.xl)
            .padding(.bottom, SDSpace.s)

            ScrollView {
                VStack(alignment: .leading, spacing: SDSpace.l) { content }
                    .padding(.horizontal, SDSpace.xl)
                    .padding(.top, SDSpace.s)
                    .padding(.bottom, SDSpace.l)
            }
            .scrollDismissesKeyboard(.interactively)

            Button(primaryTitle, action: onPrimary)
                .buttonStyle(SDPrimaryButtonStyle())
                .disabled(!isPrimaryEnabled)
                .padding(.horizontal, SDSpace.xl)
                .padding(.top, SDSpace.s)
                .padding(.bottom, SDSpace.m)
        }
        .background(Color.sdBackground)
        .presentationBackground(Color.sdBackground)
        .presentationDragIndicator(.visible)
    }
}

/// 시트 안의 입력 칸 묶음 (흰 면 + 줄 사이 구분선은 SDMenuDivider(inset: 0))
struct SDFieldGroup<Content: View>: View {
    var label: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            if let label {
                Text(label)
                    .font(.sdCaptionStrong)
                    .foregroundStyle(Color.sdSubText)
                    .padding(.horizontal, SDSpace.xs)
            }
            VStack(spacing: 0) { content }
                .padding(.horizontal, SDSpace.l)
                .sdCard()
        }
    }
}

// MARK: - 상태

/// 빈 데이터 · 오류 상태
struct SDStateMessage: View {
    let systemImage: String
    let title: String
    var message: String? = nil
    var retryTitle: String = "다시 시도"
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: SDSpace.s) {
            SDIconTile(systemImage: systemImage, size: 52, shape: .circle)
                .padding(.bottom, SDSpace.xs)
            Text(title).font(.sdSubStrong).foregroundStyle(Color.sdText)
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

/// 데이터 상태 안내 (오프라인 캐시 / 일부만 수신)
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
        .foregroundStyle(Color.sdSecondaryText)
        .padding(.horizontal, SDSpace.l)
        .padding(.vertical, SDSpace.m)
        .background(Color.sdFill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
    }
}

// MARK: - 버튼 · 칩

/// 화면의 주요 버튼 (화면당 하나)
struct SDPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.sdBodyStrong)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(
                isEnabled ? Color.sdHero : Color.sdSubText.opacity(0.4),
                in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous)
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// 보조 버튼 (회색 면)
struct SDSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.sdSubStrong)
            .foregroundStyle(Color.sdText)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Color.sdFill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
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
                .foregroundStyle(isSelected ? Color.white : Color.sdSecondaryText)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(isSelected ? Color.sdHero : Color.sdFill, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 작은 정보 꼬리표 (칼로리, 상태 등)
struct SDTag: View {
    let text: String
    var foreground: Color = .sdSecondaryText
    var background: Color = .sdFill

    var body: some View {
        Text(text)
            .font(.sdMicro)
            .monospacedDigit()
            .foregroundStyle(foreground)
            .padding(.horizontal, SDSpace.s)
            .padding(.vertical, SDSpace.xs)
            .background(background, in: Capsule())
    }
}

// MARK: - 기간 이동 · 요일 선택

/// ‹ 제목 › 형태의 기간 이동 바 (주·월 공통)
struct SDPeriodBar: View {
    let title: String
    var resetTitle: String? = nil
    let onPrevious: () -> Void
    let onNext: () -> Void
    var onReset: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 0) {
            Text(title)
                .font(.sdCardTitle)
                .foregroundStyle(Color.sdText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier("periodTitle")
            if let resetTitle, let onReset {
                Button(resetTitle, action: onReset)
                    .font(.sdCaptionStrong)
                    .foregroundStyle(Color.sdPrimary)
                    .padding(.horizontal, SDSpace.m)
                    .frame(minHeight: 28)
                    .background(Color.sdPrimarySoft, in: Capsule())
                    .frame(minHeight: 44)
                    .padding(.leading, SDSpace.s)
            }
            Spacer(minLength: SDSpace.s)
            arrow("chevron.left", label: "이전", action: onPrevious)
            arrow("chevron.right", label: "다음", action: onNext)
        }
        .padding(.leading, SDSpace.xs)
    }

    private func arrow(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.sdSecondaryText)
                .frame(width: 36, height: 36)
                .background(Color.sdFill, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// 한 주의 날짜를 한 줄로 고르는 띠 (시간표 5일, 급식 7일). 선택한 날은 요일과 날짜를 함께 감싼 블루 블록.
struct SDWeekStrip: View {
    let days: [Date]
    let selected: Date
    /// 점으로 표시할 날짜(yyyyMMdd). 예) 급식이 등록된 날
    var marked: Set<String> = []
    let onSelect: (Date) -> Void

    var body: some View {
        HStack(spacing: SDSpace.xs) {
            ForEach(days, id: \.self) { day in
                let isSelected = SDCalendar.isSameDay(day, selected)
                let isToday = SDCalendar.isSameDay(day, Date())
                let isMarked = marked.contains(SDCalendar.ymd(day))
                let isSunday = SDCalendar.weekdayIndex(day) == 7
                Button {
                    onSelect(day)
                } label: {
                    VStack(spacing: 4) {
                        Text(SDCalendar.string(day, "E"))
                            .font(.sdMicro)
                            .foregroundStyle(isSelected ? Color.white.opacity(0.9) : (isSunday ? Color.sdDanger.opacity(0.85) : Color.sdSubText))
                        Text(SDCalendar.string(day, "d"))
                            .font(.system(.body, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? Color.white : (isToday ? Color.sdPrimary : Color.sdText))
                        Circle()
                            .fill(isMarked ? (isSelected ? Color.white.opacity(0.9) : Color.sdSubText.opacity(0.6)) : Color.clear)
                            .frame(width: 4, height: 4)
                    }
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(
                        isSelected ? Color.sdHero : (isToday ? Color.sdPrimarySoft : Color.clear),
                        in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(SDCalendar.string(day, "M월 d일 EEEE") + (isToday ? ", 오늘" : ""))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

// MARK: - 시간표

enum PeriodStatus {
    case normal, current, next, done

    /// 지금 시각 기준으로 각 교시의 상태를 계산한다.
    static func map(
        for periods: [DisplayPeriod], settings: PeriodSettings, isToday: Bool, nowMinutes: Int
    ) -> [Int: PeriodStatus] {
        guard isToday else { return [:] }
        var result: [Int: PeriodStatus] = [:]
        var foundNext = false
        for item in periods.sorted(by: { $0.period < $1.period }) {
            let range = settings.range(for: item)
            if nowMinutes >= range.end {
                result[item.period] = .done
            } else if nowMinutes >= range.start {
                result[item.period] = .current
            } else if !foundNext {
                result[item.period] = .next
                foundNext = true
            }
        }
        return result
    }
}

/// 오늘 수업이 지금 어느 시점인지 (홈 상단 강조 블록용)
enum ClassMoment {
    case noClass
    case upcoming(next: DisplayPeriod, minutesUntil: Int, isFirst: Bool)
    case inClass(current: DisplayPeriod, minutesLeft: Int, progress: Double, next: DisplayPeriod?)
    case finished(lastPeriod: Int)

    static func resolve(periods: [DisplayPeriod], settings: PeriodSettings, nowMinutes: Int) -> ClassMoment {
        let sorted = periods.sorted { $0.period < $1.period }
        guard let last = sorted.last else { return .noClass }
        for (index, item) in sorted.enumerated() {
            let range = settings.range(for: item)
            if nowMinutes < range.start {
                return .upcoming(next: item, minutesUntil: range.start - nowMinutes, isFirst: index == 0)
            }
            if nowMinutes < range.end {
                let length = max(range.end - range.start, 1)
                return .inClass(
                    current: item, minutesLeft: range.end - nowMinutes,
                    progress: Double(nowMinutes - range.start) / Double(length),
                    next: index + 1 < sorted.count ? sorted[index + 1] : nil
                )
            }
        }
        return .finished(lastPeriod: last.period)
    }

    /// 95 → "1시간 35분"
    static func durationText(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)분" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60)시간" : "\(minutes / 60)시간 \(rest)분"
    }
}

// MARK: - 급식

/// 급식 메뉴 한 줄. 음식 이름이 주인공이고, 알레르기 정보는 아래에 작은 글씨로 따로 둔다.
struct DishRow: View {
    /// hidden: 표시 안 함, numbers: 오른쪽에 번호만, names: 번호 + 아래에 이름
    enum AllergenStyle { case hidden, numbers, names }

    let dish: Dish
    var mark: DishMark = .none
    var allergens: AllergenStyle = .names

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(dish.name)
                    .font(mark == .favorite ? .body.weight(.bold) : .body.weight(.medium))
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
                if allergens != .hidden, !dish.allergens.isEmpty {
                    Text(dish.allergens.map(String.init).joined(separator: "."))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color.sdSubText)
                        .accessibilityHidden(true)
                }
            }
            if allergens == .names, !dish.allergens.isEmpty {
                Text(dish.allergens.map(Allergen.name).joined(separator: " · "))
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("알레르기 " + dish.allergens.map(Allergen.name).joined(separator: ", "))
            }
        }
    }
}

/// 내용 길이에 맞춰 줄바꿈되는 배치 (알레르기 칩 등)
struct SDFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - 일정

/// 같은 이름으로 이어지는 일정을 하나로 묶은 것. 예) 기말고사 12.9 – 12.14
struct EventGroup: Identifiable, Hashable {
    let first: SchoolEvent
    let endDate: String

    var id: String { first.id }
    var isRange: Bool { endDate != first.date }

    /// 주말만 사이에 낀 경우(금 → 월)도 이어진 일정으로 본다.
    static func make(from events: [SchoolEvent]) -> [EventGroup] {
        var groups: [EventGroup] = []
        let sorted = events.sorted { ($0.name, $0.date) < ($1.name, $1.date) }
        for event in sorted {
            if let last = groups.last, last.first.name == event.name, last.first.kind == event.kind,
               !last.first.isCustom, !event.isCustom, isContinuous(from: last.endDate, to: event.date) {
                groups[groups.count - 1] = EventGroup(first: last.first, endDate: event.date)
            } else {
                groups.append(EventGroup(first: event, endDate: event.date))
            }
        }
        return groups.sorted { ($0.first.date, $0.first.name) < ($1.first.date, $1.first.name) }
    }

    private static func isContinuous(from startYMD: String, to endYMD: String) -> Bool {
        guard let start = SDCalendar.date(fromYMD: startYMD), let end = SDCalendar.date(fromYMD: endYMD),
              end > start else { return false }
        var cursor = SDCalendar.addDays(1, to: start)
        while cursor < end {
            if !SDCalendar.isWeekend(cursor) { return false }
            cursor = SDCalendar.addDays(1, to: cursor)
        }
        return true
    }
}

/// 일정 한 줄: 날짜 블록 + 이름 + D-day
struct EventGroupRow: View {
    let group: EventGroup
    var today: Date = Date()

    private var start: Date? { SDCalendar.date(fromYMD: group.first.date) }
    private var end: Date? { SDCalendar.date(fromYMD: group.endDate) }

    private var subtitle: String {
        var parts = [group.first.kind.title]
        if group.isRange, let start, let end {
            parts.append("\(SDCalendar.string(start, "M.d")) – \(SDCalendar.string(end, "M.d"))")
        } else if let start {
            parts.append(SDCalendar.string(start, "EEEE"))
        }
        return parts.joined(separator: " · ")
    }

    private var dday: String? {
        guard let start, let end else { return nil }
        let base = SDCalendar.startOfDay(today)
        if base >= start && base <= end { return "오늘" }
        let days = SDCalendar.calendar.dateComponents([.day], from: base, to: start).day ?? 0
        return days > 0 ? "D-\(days)" : nil
    }

    var body: some View {
        HStack(spacing: SDSpace.m) {
            VStack(spacing: 0) {
                Text(start.map { SDCalendar.string($0, "M월") } ?? "")
                    .font(.sdMicro)
                Text(start.map { SDCalendar.string($0, "d") } ?? "")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit()
            }
            .foregroundStyle(group.first.kind.tone.ink)
            .frame(width: 48, height: 48)
            .background(group.first.kind.tone.fill, in: RoundedRectangle(cornerRadius: SDRadius.control, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(group.first.name)
                    .font(.sdBodyStrong)
                    .foregroundStyle(Color.sdText)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
            }
            Spacer(minLength: SDSpace.s)
            if let dday {
                SDTag(
                    text: dday,
                    foreground: dday == "오늘" ? Color.white : Color.sdSecondaryText,
                    background: dday == "오늘" ? Color.sdHero : Color.sdFill
                )
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 일정 묶음을 흰 면 안에 구분선과 함께 나열한다. (홈 · 학사 일정 공용)
struct EventGroupList: View {
    let groups: [EventGroup]
    var today: Date = Date()
    /// true면 카드 없이 배경 위에 바로 나열한다.
    var flat = false

    var body: some View {
        let list = VStack(spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                EventGroupRow(group: group, today: today)
                    .padding(.vertical, SDSpace.m)
                if index < groups.count - 1 {
                    SDMenuDivider(inset: 60)
                }
            }
        }
        if flat {
            list
        } else {
            list
                .padding(.horizontal, SDSpace.l)
                .padding(.vertical, SDSpace.xs)
                .sdCard()
        }
    }
}

// MARK: - 설정 목록

/// 설정 메뉴 한 줄: 아이콘 + 제목 + 값 + ›
struct SDMenuRow: View {
    let systemImage: String
    let title: String
    var value: String? = nil
    var showsChevron = true

    var body: some View {
        HStack(spacing: SDSpace.m) {
            SDIconTile(systemImage: systemImage, size: 32)
            Text(title)
                .font(.sdBody)
                .foregroundStyle(Color.sdText)
            Spacer(minLength: SDSpace.s)
            if let value {
                Text(value).font(.sdSub).foregroundStyle(Color.sdSubText)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.sdSubText.opacity(0.6))
            }
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

/// 설정 메뉴 묶음. 줄 사이에는 SDMenuDivider를 넣는다.
struct SDMenuGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, SDSpace.l)
            .padding(.vertical, SDSpace.xs)
            .sdCard()
    }
}

struct SDMenuDivider: View {
    var inset: CGFloat = 44

    var body: some View {
        Rectangle().fill(Color.sdSeparator).frame(height: 1).padding(.leading, inset)
    }
}
