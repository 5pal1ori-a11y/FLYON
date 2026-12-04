import SwiftUI

/// 이동 비서. 지금은 기기 안의 규칙으로 요청을 해석하고 Apple 지도 결과만 답한다.
/// AI 모델과 실시간 교통 데이터는 서버 연결 뒤에 붙는다(설정 > 지원 현황).
struct AssistantView: View {
    struct Message: Identifiable {
        let id = UUID()
        let fromUser: Bool
        let text: String
        var place: Place?
        var mode: TravelMode?
        var source: String?
        var date: Date?
    }

    @EnvironmentObject private var location: LocationManager
    @EnvironmentObject private var calendar: CalendarService
    @Environment(\.dismiss) private var dismiss

    let onShowRoute: (Place, TravelMode) -> Void

    @State private var messages: [Message] = []
    @State private var input = ""
    @State private var working = false

    private let provider: RouteProvider = AppleRouteProvider()
    private let examples = ["강남역까지 가는 법", "서울역으로 걸어서 가려면", "오늘 일정 알려줘"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Space.m) {
                            notice
                            if messages.isEmpty { exampleList }
                            ForEach(messages) { message in
                                bubble(message).id(message.id)
                            }
                            if working {
                                ProgressView().padding(.vertical, Theme.Space.s)
                            }
                        }
                        .padding(Theme.Space.l)
                    }
                    .onChange(of: messages.count) { _, _ in
                        if let last = messages.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }
                Divider().overlay(Theme.divider)
                inputBar
            }
            .navigationTitle("이동 비서")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
    }

    private var notice: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            StatusBadge(text: "규칙 기반 미리보기", kind: .neutral)
            Text("목적지까지 가는 방법과 오늘 일정을 물어볼 수 있어요. AI 모델과 버스·지하철 실시간 정보는 아직 연결되어 있지 않아, 확인할 수 없는 내용은 답하지 않아요.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var exampleList: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(examples, id: \.self) { example in
                Button {
                    send(example)
                } label: {
                    Text(example)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, Theme.Space.m)
                        .frame(minHeight: 44)
                        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                }
            }
        }
    }

    private func bubble(_ message: Message) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(message.text)
                .font(.body)
                .foregroundStyle(message.fromUser ? Color.white : Theme.textPrimary)
            if let source = message.source, let date = message.date {
                SourceStamp(source: source, date: date)
            }
            if let place = message.place, let mode = message.mode {
                Button("지도에서 경로 보기") {
                    onShowRoute(place, mode)
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
            }
        }
        .padding(Theme.Space.m)
        .background(
            message.fromUser ? Theme.brand : Theme.elevated,
            in: RoundedRectangle(cornerRadius: Theme.Radius.control)
        )
        .frame(maxWidth: .infinity, alignment: message.fromUser ? .trailing : .leading)
        .accessibilityElement(children: .combine)
    }

    private var inputBar: some View {
        HStack(spacing: Theme.Space.s) {
            TextField("예: 강남역까지 가는 법", text: $input)
                .textFieldStyle(.plain)
                .submitLabel(.send)
                .onSubmit { send(input) }
                .padding(.horizontal, Theme.Space.m)
                .frame(minHeight: 44)
                .background(Theme.elevated, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            Button {
                send(input)
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("보내기")
            .disabled(working || input.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.s)
    }

    private func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !working else { return }
        input = ""
        messages.append(Message(fromUser: true, text: text))
        working = true
        Task {
            let reply = await answer(text)
            messages.append(reply)
            working = false
        }
    }

    private func answer(_ text: String) async -> Message {
        switch CommandParser.parse(text) {
        case .today:
            return todayAnswer()
        case .route(let destination, let mode):
            return await routeAnswer(destination: destination, mode: mode)
        case .unsupported:
            return Message(
                fromUser: false,
                text: "이 요청은 아직 처리할 수 없어요. 지금은 \"○○까지 가는 법\"과 \"오늘 일정\"만 알아들어요. 실시간 도착 정보, 지연 안내, 일정 자동 계획은 서버 연결 뒤에 제공돼요."
            )
        }
    }

    private func todayAnswer() -> Message {
        guard calendar.hasAccess else {
            return Message(fromUser: false, text: "캘린더가 연결되어 있지 않아요. 홈의 '오늘 일정'에서 캘린더 접근을 허용해 주세요.")
        }
        guard !calendar.events.isEmpty else {
            return Message(fromUser: false, text: "오늘 남은 일정이 없어요.")
        }
        let lines = calendar.events.prefix(5).map { event -> String in
            if let leaveAt = event.leaveAt, let travelTime = event.travelTime {
                return "· \(Format.clock(event.start)) \(event.title): \(Format.clock(leaveAt)) 출발, 이동 약 \(Format.duration(travelTime))"
            }
            return "· \(Format.clock(event.start)) \(event.title): 이동 시간 계산 안 됨"
        }
        return Message(
            fromUser: false,
            text: "오늘 남은 일정이에요.\n" + lines.joined(separator: "\n"),
            source: AppleRouteProvider.sourceName,
            date: calendar.events.first?.computedAt
        )
    }

    private func routeAnswer(destination: String, mode: TravelMode) async -> Message {
        guard location.isAuthorized else {
            return Message(fromUser: false, text: "위치 권한이 없어 현재 위치에서 가는 경로를 계산할 수 없어요.")
        }
        guard let place = await PlaceSearch.first(query: destination, near: location.searchRegion) else {
            return Message(fromUser: false, text: "'\(destination)'을(를) 지도에서 찾지 못했어요. 장소 이름을 조금 더 정확히 알려 주세요.")
        }
        do {
            let options = try await provider.routes(from: nil, to: place, mode: mode)
            guard let best = options.min(by: { $0.travelTime < $1.travelTime }) else {
                return Message(fromUser: false, text: "\(place.name)까지 \(mode.label) 경로가 없어요.", place: place, mode: mode)
            }
            var text = "\(place.name)까지 \(mode.label)으로 약 \(Format.duration(best.travelTime)), \(Format.clock(best.arrival)) 도착 예상이에요."
            if best.estimateOnly {
                text += " 예상 시간만 받은 값이라 노선과 환승은 Apple 지도에서 확인해 주세요."
            }
            return Message(fromUser: false, text: text, place: place, mode: mode, source: best.source, date: best.fetchedAt)
        } catch {
            return Message(fromUser: false, text: error.localizedDescription, place: place, mode: mode)
        }
    }
}
