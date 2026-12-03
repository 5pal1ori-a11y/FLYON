import SwiftUI

/// 탑승권 종이 모양: 모서리가 둥글고 절취선 양쪽이 반원으로 파여 있다.
struct TicketShape: Shape {
    /// 위에서부터 절취선까지의 비율
    var notchAt: CGFloat = 0.7
    var notch: CGFloat = 11
    var corner: CGFloat = 22

    func path(in rect: CGRect) -> Path {
        let y = rect.minY + rect.height * notchAt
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

    private var widths: [CGFloat] {
        var state: UInt64 = 1469598103934665603
        for byte in seed.utf8 { state = (state ^ UInt64(byte)) &* 1099511628211 }
        return (0..<46).map { _ in
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((state >> 33) % 3) + 1
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(widths.enumerated()), id: \.offset) { index, width in
                Rectangle()
                    .fill(index.isMultiple(of: 7) ? Color.clear : Palette.paperInk)
                    .frame(width: width)
            }
        }
        .frame(height: 44)
        .accessibilityHidden(true)
    }
}

struct TicketView: View {
    let flight: Flight

    private let upperHeight: CGFloat = 330
    private let stubHeight: CGFloat = 132

    var body: some View {
        let status = flight.status
        VStack(spacing: 0) {
            // 윗부분
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Image("LogoFull")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 16)
                        .foregroundStyle(Palette.paperInk)
                    Spacer()
                    Text(flight.direction == .departure ? "BOARDING PASS" : "ARRIVAL PASS")
                        .font(.board(11))
                        .foregroundStyle(Palette.paperSub)
                }

                HStack(alignment: .center) {
                    endpoint(code: flight.direction == .departure ? "ICN" : code,
                             name: flight.direction == .departure ? "인천" : flight.airportName,
                             alignment: .leading)
                    Spacer(minLength: 8)
                    VStack(spacing: 4) {
                        Image(systemName: "airplane")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Palette.paperInk)
                        Text(flight.flightId)
                            .font(.board(13))
                            .foregroundStyle(Palette.paperInk)
                    }
                    Spacer(minLength: 8)
                    endpoint(code: flight.direction == .departure ? code : "ICN",
                             name: flight.direction == .departure ? flight.airportName : "인천",
                             alignment: .trailing)
                }

                Rectangle().fill(Palette.paperSub.opacity(0.25)).frame(height: 1)

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                    GridRow {
                        field("항공사", flight.airline.isEmpty ? "-" : flight.airline)
                        field("날짜", flight.dateText.isEmpty ? "-" : flight.dateText)
                        field(flight.direction == .departure ? "출발 시각" : "도착 시각", flight.displayTime,
                              note: flight.isTimeChanged ? "예정 \(flight.scheduledText)" : nil)
                    }
                    GridRow {
                        field("터미널", flight.terminal.isEmpty ? "-" : flight.terminal)
                        if flight.direction == .departure {
                            field("탑승구", flight.gate.isEmpty ? "-" : flight.gate, large: true)
                            field("체크인", flight.checkin.isEmpty ? "-" : flight.checkin)
                        } else {
                            field("수취대", flight.carousel.isEmpty ? "-" : flight.carousel, large: true)
                            field("출구", flight.exitGate.isEmpty ? "-" : flight.exitGate)
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(22)
            .frame(height: upperHeight)

            // 절취선
            Line()
                .stroke(Palette.paperSub.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [5, 5]))
                .frame(height: 1)
                .padding(.horizontal, 18)

            // 아랫부분
            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("현황")
                            .font(.app(11, weight: .medium))
                            .foregroundStyle(Palette.paperSub)
                        Text(status.text)
                            .font(.app(18, weight: .heavy))
                            .foregroundStyle(Palette.paperInk)
                    }
                    Spacer()
                    if !flight.masterFlightId.isEmpty {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("실제 운항")
                                .font(.app(11, weight: .medium))
                                .foregroundStyle(Palette.paperSub)
                            Text(flight.masterFlightId)
                                .font(.board(15))
                                .foregroundStyle(Palette.paperInk)
                        }
                    }
                    if flight.isSample { PreviewBadge() }
                }
                DecorativeBars(seed: flight.id)
                Text("AIRLOG 기록용 · 실제 탑승권이 아닙니다")
                    .font(.app(10, weight: .medium))
                    .foregroundStyle(Palette.paperSub)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .frame(height: stubHeight)
        }
        .background(Palette.paper)
        .clipShape(TicketShape(notchAt: upperHeight / (upperHeight + stubHeight + 1)))
        .shadow(color: .black.opacity(0.5), radius: 18, y: 10)
        .accessibilityElement(children: .combine)
    }

    private var code: String { flight.airportCode.isEmpty ? "---" : flight.airportCode }

    private func endpoint(code: String, name: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(code)
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .foregroundStyle(Palette.paperInk)
            Text(name.isEmpty ? " " : name)
                .font(.app(13, weight: .medium))
                .foregroundStyle(Palette.paperSub)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: 120, alignment: alignment == .leading ? .leading : .trailing)
    }

    private func field(_ title: String, _ value: String, note: String? = nil, large: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.app(11, weight: .medium))
                .foregroundStyle(Palette.paperSub)
            Text(value)
                .font(.app(large ? 24 : 17, weight: .bold))
                .foregroundStyle(Palette.paperInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let note {
                Text(note)
                    .font(.app(10))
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
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    TicketView(flight: flight)
                        .padding(.top, 8)

                    let saved = store.isSaved(flight)
                    Button {
                        if saved { store.remove(flight) } else { store.save(flight) }
                    } label: {
                        Label(saved ? "내 항공편에서 빼기" : "내 항공편으로 등록",
                              systemImage: saved ? "bookmark.slash" : "bookmark.fill")
                            .font(.app(16, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .foregroundStyle(saved ? Palette.ink : Palette.board)
                            .background(saved ? Palette.raised : Palette.amber,
                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.success, trigger: saved)

                    Text("운항 정보는 바뀔 수 있어요. 탑승 전에는 공항 전광판과 항공사 안내를 꼭 확인하세요.")
                        .font(.app(12))
                        .foregroundStyle(Palette.faint)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
            }
            .background(Palette.background)
            .navigationTitle(flight.flightId)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
