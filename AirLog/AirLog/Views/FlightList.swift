import SwiftUI

/// 항공편 한 줄. 홈 전광판, 검색 결과, 등록 확인에서 똑같이 쓴다.
/// 왼쪽부터 시각 → 목적지·편명 → 탑승구·현황 순으로 읽힌다.
struct FlightRow: View {
    let flight: Flight

    var body: some View {
        let status = flight.status
        HStack(alignment: .center, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(flight.displayTime)
                    .font(.code(22))
                    .foregroundStyle(flight.isTimeChanged ? Palette.warn : Palette.brand)
                if flight.isTimeChanged {
                    Text(flight.scheduledText)
                        .font(.code(13, weight: .regular))
                        .strikethrough()
                        .foregroundStyle(Palette.faint)
                }
            }
            .frame(width: 76, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                Text(flight.airportName.isEmpty ? flight.airportCode : flight.airportName)
                    .font(.rowTitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 6) {
                    Text(flight.flightId)
                        .font(.code(13, weight: .medium))
                        .foregroundStyle(Palette.ink.opacity(0.8))
                    Text(flight.airline)
                        .font(.note)
                        .foregroundStyle(Palette.sub)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(placeLabel)
                        .font(.note)
                        .foregroundStyle(Palette.sub)
                    Text(placeValue)
                        .font(.code(17))
                        .foregroundStyle(Palette.ink)
                }
                HStack(spacing: 5) {
                    Circle().fill(status.color).frame(width: 6, height: 6)
                    Text(status.text)
                        .font(.noteStrong)
                        .foregroundStyle(status.color)
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, Space.m)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(flight.displayTime), \(flight.airportName), \(flight.flightId) \(flight.airline), \(placeLabel) \(placeValue), \(status.text)")
        .accessibilityAddTraits(.isButton)
    }

    /// 출발편은 탑승구, 도착편은 수하물 수취대
    private var placeLabel: String { flight.direction == .departure ? "탑승구" : "수취대" }
    private var placeValue: String {
        let value = flight.direction == .departure ? flight.gate : flight.carousel
        return value.isEmpty ? "–" : value
    }
}

/// 항공편 목록 한 덩어리. 줄마다 테두리를 두지 않고 얇은 선 하나로만 나눈다.
struct FlightList: View {
    let flights: [Flight]
    let onSelect: (Flight) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(flights.enumerated()), id: \.element.id) { index, flight in
                Button { onSelect(flight) } label: {
                    FlightRow(flight: flight)
                }
                .buttonStyle(PressStyle())
                if index < flights.count - 1 {
                    Rectangle()
                        .fill(Palette.hairline)
                        .frame(height: 1)
                        .padding(.leading, Space.m + 76 + Space.m)
                }
            }
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// 전광판 머리글: 공항과 현지 시각
struct BoardHeader: View {
    let direction: Direction
    var isPreview = false

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(direction.english)
                    .font(.code(13, weight: .medium))
                    .kerning(1.5)
                    .foregroundStyle(Palette.sub)
                HStack(spacing: Space.s) {
                    Text("인천국제공항")
                        .font(.sectionTitle)
                        .foregroundStyle(Palette.ink)
                    if isPreview { PreviewBadge() }
                }
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let clock = Flight.clock(FlightAPI.clockString(context.date))
                Text(clock)
                    .font(.code(20))
                    .foregroundStyle(Palette.ink)
                    .accessibilityLabel("한국 시각 \(clock)")
            }
        }
    }
}

/// 불러오는 동안 자리를 잡아 두는 줄
struct FlightListPlaceholder: View {
    var rows = 6
    @State private var dim = false

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: Space.m) {
                    bar(width: 60, height: 22)
                        .frame(width: 76, alignment: .leading)
                    VStack(alignment: .leading, spacing: 8) {
                        bar(width: 120, height: 15)
                        bar(width: 84, height: 11)
                    }
                    Spacer()
                    bar(width: 52, height: 15)
                }
                .padding(.vertical, 16)
                .padding(.horizontal, Space.m)
            }
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .opacity(dim ? 0.5 : 1)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { dim = true }
        }
        .accessibilityLabel("불러오는 중")
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Palette.raised)
            .frame(width: width, height: height)
    }
}
