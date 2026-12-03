import SwiftUI

/// 플랩 한 칸. 가운데에 접히는 선이 있고, 나타날 때 한 번 넘어간다.
struct FlapTile: View {
    let character: Character
    var size: CGFloat = 15
    var color: Color = Palette.amber
    var delay: Double = 0

    @State private var flipped = false

    var body: some View {
        Text(String(character))
            .font(.board(size))
            .foregroundStyle(color)
            .frame(width: size * 0.86, height: size * 1.55)
            .background(
                LinearGradient(colors: [Palette.tile, Palette.tile.opacity(0.75)], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 3, style: .continuous)
            )
            .overlay(Rectangle().fill(Palette.board.opacity(0.9)).frame(height: 1))
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(Palette.tileEdge, lineWidth: 0.5)
            )
            .rotation3DEffect(.degrees(flipped ? 0 : -88), axis: (x: 1, y: 0, z: 0), anchor: .center, perspective: 0.4)
            .opacity(flipped ? 1 : 0.2)
            .onAppear {
                withAnimation(.easeOut(duration: 0.32).delay(delay)) { flipped = true }
            }
    }
}

/// 글자를 플랩 칸으로 늘어놓는다. `width` 칸에 못 미치면 빈 칸으로 채운다.
struct FlapText: View {
    let text: String
    var width: Int = 0
    var size: CGFloat = 15
    var color: Color = Palette.amber
    var baseDelay: Double = 0

    private var cells: [Character] {
        var chars = Array(text.uppercased())
        if width > 0 {
            if chars.count > width { chars = Array(chars.prefix(width)) }
            while chars.count < width { chars.append(" ") }
        }
        return chars
    }

    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, character in
                FlapTile(character: character, size: size, color: color, delay: baseDelay + Double(index) * 0.025)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}

/// 전광판 한 줄
struct BoardRow: View {
    let flight: Flight
    var index: Int = 0

    var body: some View {
        let status = flight.status
        let delay = Double(index) * 0.05
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                FlapText(text: flight.displayTime, width: 5, size: 14,
                         color: flight.isTimeChanged ? Palette.warn : Palette.amber, baseDelay: delay)
                if flight.isTimeChanged {
                    Text(flight.scheduledText)
                        .font(.board(10, weight: .medium))
                        .strikethrough()
                        .foregroundStyle(Palette.faint)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(flight.airportName.isEmpty ? flight.airportCode : flight.airportName)
                    .font(.app(16, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 5) {
                    Circle().fill(status.color).frame(width: 6, height: 6)
                    Text(status.text)
                        .font(.app(11, weight: .bold))
                        .foregroundStyle(status.color)
                    Text(flight.airline)
                        .font(.app(11))
                        .foregroundStyle(Palette.faint)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            FlapText(text: flight.flightId, width: 6, size: 13, color: Palette.ink, baseDelay: delay + 0.1)
            FlapText(text: gateText, width: 3, size: 13, baseDelay: delay + 0.2)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(flight.displayTime) \(flight.airportName) \(flight.flightId) \(flight.direction == .departure ? "탑승구" : "수취대") \(gateText) \(status.text)")
    }

    /// 출발편은 탑승구, 도착편은 수하물 수취대
    private var gateText: String {
        let value = flight.direction == .departure ? flight.gate : flight.carousel
        return value.isEmpty ? "-" : value
    }
}

/// 전광판 틀: 머리글 + 열 이름 + 줄들
struct BoardPanel<Footer: View>: View {
    let title: String
    let subtitle: String
    let direction: Direction
    let flights: [Flight]
    var isPreview = false
    var emptyText = "표시할 항공편이 없어요"
    let onSelect: (Flight) -> Void
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: direction.icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Palette.board)
                    .frame(width: 36, height: 36)
                    .background(Palette.amber, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.board(17))
                        .foregroundStyle(Palette.amber)
                    Text(subtitle)
                        .font(.app(11, weight: .medium))
                        .foregroundStyle(Palette.sub)
                }
                Spacer()
                if isPreview { PreviewBadge() }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(Flight.clock(FlightAPI.clockString(context.date)))
                        .font(.board(17))
                        .foregroundStyle(Palette.ink)
                        .accessibilityLabel("한국 시각 \(Flight.clock(FlightAPI.clockString(context.date)))")
                }
            }
            .padding(12)

            HStack(spacing: 8) {
                Text("시각").frame(width: 68, alignment: .leading)
                Text(direction == .departure ? "목적지" : "출발지").frame(maxWidth: .infinity, alignment: .leading)
                Text("편명").frame(width: 76, alignment: .leading)
                Text(direction == .departure ? "탑승구" : "수취대").frame(width: 38, alignment: .leading)
            }
            .font(.app(11, weight: .semibold))
            .foregroundStyle(Palette.faint)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Palette.tile.opacity(0.6))

            if flights.isEmpty {
                Text(emptyText)
                    .font(.app(14, weight: .medium))
                    .foregroundStyle(Palette.sub)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
            } else {
                ForEach(Array(flights.enumerated()), id: \.element.id) { index, flight in
                    Button { onSelect(flight) } label: {
                        BoardRow(flight: flight, index: index)
                    }
                    .buttonStyle(.plain)
                    if index < flights.count - 1 {
                        Rectangle().fill(Palette.tileEdge.opacity(0.6)).frame(height: 0.5)
                    }
                }
            }

            footer()
        }
        .background(Palette.board, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.tileEdge, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
