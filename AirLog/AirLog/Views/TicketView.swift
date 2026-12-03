import SwiftUI

/// 탑승권 종이 모양: 모서리가 둥글고 절취선 양쪽이 반원으로 파여 있다.
struct TicketShape: Shape {
    /// 위에서부터 절취선까지의 거리
    var notchY: CGFloat
    var notch: CGFloat = 10
    var corner: CGFloat = 20

    func path(in rect: CGRect) -> Path {
        let y = rect.minY + notchY
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + corner, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - corner, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.maxX - corner, y: rect.minY + corner), radius: corner,
                 startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: y - notch))
        p.addArc(center: CGPoint(x: rect.maxX, y: y), radius: notch,
                 startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - corner))
        p.addArc(center: CGPoint(x: rect.maxX - corner, y: rect.maxY - corner), radius: corner,
                 startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX + corner, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.minX + corner, y: rect.maxY - corner), radius: corner,
                 startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX, y: y + notch))
        p.addArc(center: CGPoint(x: rect.minX, y: y), radius: notch,
                 startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + corner))
        p.addArc(center: CGPoint(x: rect.minX + corner, y: rect.minY + corner), radius: corner,
                 startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// 장식용 막대무늬. 실제 탑승권 바코드가 아니며 스캔되지 않는다.
struct DecorativeBars: View {
    let seed: String

    private var bars: [(width: CGFloat, ink: Bool)] {
        var state: UInt64 = 1469598103934665603
        for byte in seed.utf8 { state = (state ^ UInt64(byte)) &* 1099511628211 }
        return (0..<72).map { index in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return (CGFloat((state >> 33) % 3) + 1, index.isMultiple(of: 2))
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let bars = self.bars
            let total = bars.reduce(0) { $0 + $1.width }
            let unit = proxy.size.width / total
            HStack(spacing: 0) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                    Rectangle()
                        .fill(bar.ink ? Palette.paperInk : Color.clear)
                        .frame(width: bar.width * unit)
                }
            }
        }
        .frame(height: 48)
        .accessibilityHidden(true)
    }
}

struct TicketView: View {
    let flight: Flight

    @State private var upperHeight: CGFloat = 300

    var body: some View {
        let status = flight.status
        VStack(spacing: 0) {
            upper
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { upperHeight = proxy.size.height }
                            .onChange(of: proxy.size.height) { _, height in upperHeight = height }
                    }
                )

            Line()
                .stroke(Palette.paperLine, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 7]))
                .frame(height: 1)
                .padding(.horizontal, 22)

            // 아랫부분: 현황과 막대무늬
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(alignment: .lastTextBaseline) {
                    label("현황")
                    Spacer()
                    if flight.isSample { PreviewBadge() }
                    Text(status.text)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Palette.paperInk)
                }
                DecorativeBars(seed: flight.id)
                Text("AIRLOG 기록용 · 실제 탑승권이 아닙니다")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.paperSub)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Space.l)
            .padding(.top, 20)
            .padding(.bottom, 20)
        }
        .background(Palette.paper)
        .clipShape(TicketShape(notchY: upperHeight))
        .accessibilityElement(children: .combine)
    }

    private var upper: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 머리: 로고와 편명
            HStack(alignment: .center) {
                Image("LogoFull")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 14)
                    .foregroundStyle(Palette.paperInk)
                Spacer()
                Text(flight.flightId)
                    .font(.code(15))
                    .foregroundStyle(Palette.paperInk)
            }
            .padding(.bottom, Space.l)

            // 구간
            HStack(alignment: .top, spacing: Space.s) {
                endpoint(code: flight.direction == .departure ? flight.airport : code,
                         name: flight.direction == .departure ? home : flight.airportName,
                         alignment: .leading)
                routeLine
                    .padding(.top, 26)
                endpoint(code: flight.direction == .departure ? code : flight.airport,
                         name: flight.direction == .departure ? flight.airportName : home,
                         alignment: .trailing)
            }
            .padding(.bottom, Space.l)

            Rectangle().fill(Palette.paperLine).frame(height: 1)
                .padding(.bottom, 20)

            // 정보
            Grid(alignment: .leading, horizontalSpacing: Space.m, verticalSpacing: 20) {
                GridRow {
                    field("날짜", flight.longDateText.isEmpty ? "–" : flight.longDateText)
                    field(flight.direction == .departure ? "출발" : "도착", flight.displayTime,
                          note: flight.isTimeChanged ? "예정 \(flight.scheduledText)" : nil, mono: true)
                    field("항공사", flight.airline.isEmpty ? "–" : flight.airline)
                }
                GridRow {
                    field("터미널", flight.terminal.isEmpty ? "–" : flight.terminal)
                    if flight.direction == .departure {
                        field("탑승구", flight.gate.isEmpty ? "–" : flight.gate, mono: true)
                        field("체크인", flight.checkin.isEmpty ? "–" : flight.checkin, mono: true)
                    } else {
                        field("수취대", flight.carousel.isEmpty ? "–" : flight.carousel, mono: true)
                        field("출구", flight.exitGate.isEmpty ? "–" : flight.exitGate, mono: true)
                    }
                }
                if !flight.masterFlightId.isEmpty {
                    GridRow {
                        field("실제 운항", flight.masterFlightId, mono: true)
                    }
                }
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.l)
        .padding(.bottom, Space.l)
    }

    private var code: String { flight.airportCode.isEmpty ? "–" : flight.airportCode }
    private var home: String { Airport.find(flight.airport).city }

    private var routeLine: some View {
        HStack(spacing: 6) {
            Line().stroke(Palette.paperLine, lineWidth: 1.5).frame(height: 1)
            Image(systemName: "airplane")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.paperInk)
            Line().stroke(Palette.paperLine, lineWidth: 1.5).frame(height: 1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func endpoint(code: String, name: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(code)
                .font(.system(size: 44, weight: .bold))
                .kerning(-0.5)
                .foregroundStyle(Palette.paperInk)
                .lineLimit(1)
                .fixedSize()
            Text(name.isEmpty ? " " : name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Palette.paperSub)
                .lineLimit(1)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.paperSub)
    }

    private func field(_ title: String, _ value: String, note: String? = nil, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(title)
            Text(value)
                .font(mono ? .code(18) : .system(size: 18, weight: .semibold))
                .foregroundStyle(Palette.paperInk)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if let note {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.paperSub)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

/// 항공편을 눌렀을 때 뜨는 화면: 탑승권 + 내 항공편 등록
struct TicketSheet: View {
    @Environment(FlightStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let flight: Flight

    var body: some View {
        let saved = store.isSaved(flight)
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(flight.direction == .departure ? "출발편" : "도착편")
                        .font(.note)
                        .foregroundStyle(Palette.sub)
                    Text(flight.flightId)
                        .font(.sectionTitle)
                        .foregroundStyle(Palette.ink)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.sub)
                        .frame(width: 36, height: 36)
                        .background(Palette.raised, in: Circle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("닫기")
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.l)
            .padding(.bottom, Space.m)

            ScrollView {
                VStack(spacing: Space.m) {
                    TicketView(flight: flight)
                    Text("운항 정보는 바뀔 수 있어요. 탑승 전에는 공항 전광판과 항공사 안내를 확인하세요.")
                        .font(.note)
                        .foregroundStyle(Palette.faint)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .padding(.horizontal, Space.m)
                }
                .padding(.horizontal, Space.screen)
                .padding(.bottom, Space.m)
            }

            Group {
                if saved {
                    Button { store.remove(flight) } label: {
                        Label("내 항공편에서 빼기", systemImage: "bookmark.slash")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                } else {
                    Button { store.save(flight) } label: {
                        Label("내 항공편으로 등록", systemImage: "bookmark.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.s)
            .padding(.bottom, Space.m)
            .sensoryFeedback(.success, trigger: saved)
        }
        .background(Palette.background)
        .preferredColorScheme(.dark)
    }
}
