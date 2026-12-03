import SwiftUI

struct HomeView: View {
    @Environment(FlightStore.self) private var store
    @State private var showSearch = DebugShot.screen?.hasPrefix("search") == true
    @State private var selected: Flight?

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    header

                    VStack(spacing: Space.m) {
                        searchButton
                        DirectionSwitch(selection: $store.direction)
                        DayStrip(days: store.week, selection: $store.day)
                    }

                    VStack(alignment: .leading, spacing: Space.m) {
                        BoardHeader(direction: store.direction, airportCode: $store.airportCode, isPreview: store.isPreview)
                        board
                        footer
                    }
                }
                .padding(.horizontal, Space.screen)
                .padding(.top, Space.s)
                .padding(.bottom, Space.l)
            }
            .background(Palette.background)
            .refreshable { await store.refreshBoard() }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: store.boardKey) {
            // 화면이 떠 있는 동안 1분마다 새로 받는다.
            while !Task.isCancelled {
                await store.refreshBoard()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .sheet(isPresented: $showSearch) {
            SearchView()
        }
        .sheet(item: $selected) { flight in
            TicketSheet(flight: flight)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Image("LogoFull")
                .resizable()
                .scaledToFit()
                .frame(height: 22)
                .foregroundStyle(Palette.ink)
                .accessibilityLabel("AIRLOG")
            Spacer()
            Text(Date(), format: .dateTime.month().day().weekday(.abbreviated))
                .font(.note)
                .foregroundStyle(Palette.sub)
        }
        .frame(height: 44)
    }

    private var searchButton: some View {
        Button { showSearch = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Palette.sub)
                Text("내 항공편 검색하기")
                    .font(.text)
                    .foregroundStyle(Palette.sub)
                Spacer()
            }
            .padding(.horizontal, Space.m)
            .frame(height: 56)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityHint("편명이나 목적지로 찾아요")
    }

    @ViewBuilder
    private var board: some View {
        if store.board.isEmpty {
            if store.isLoading || store.updatedAt == nil {
                FlightListPlaceholder()
            } else {
                EmptyState(
                    icon: store.direction.icon,
                    title: store.isToday ? "곧 \(store.direction.title)하는 항공편이 없어요" : "이날 \(store.direction.title)편이 없어요",
                    message: "아래로 당기면 새로 불러와요."
                )
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            }
        } else {
            FlightList(flights: store.board) { selected = $0 }
                .id(store.boardKey)
                .transition(.opacity)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let updated = store.updatedAt {
                Text(store.isToday
                     ? "\(updated, format: .dateTime.hour().minute()) 기준 · 곧 \(store.direction.title)하는 10편 · 1분마다 갱신"
                     : "\(FlightAPI.label(store.day)) \(store.direction.title) 예정 \(store.board.count)편")
                    .font(.note)
                    .foregroundStyle(Palette.faint)
            }
            if store.weekLoaded < 7 {
                Text("1주일치 운항편을 불러오는 중 (\(store.weekLoaded)/7)")
                    .font(.note)
                    .foregroundStyle(Palette.faint)
            }
            if let notice = store.notice {
                Text(notice)
                    .font(.note)
                    .foregroundStyle(Palette.sub)
                    .lineSpacing(2)
            }
        }
    }
}

/// 내 항공편 검색: 편명·목적지·항공사로 오늘 운항편을 찾는다. 입력하는 대로 결과가 바뀐다.
struct SearchView: View {
    @Environment(FlightStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query: String = {
        switch DebugShot.screen {
        case "search": return "KE"
        case "search-empty": return "ZZ999"
        default: return ""
        }
    }()
    @State private var direction: Direction = .departure
    @State private var results: [Flight] = []
    @State private var phase: Phase = .idle
    @State private var selected: Flight?
    @FocusState private var focused: Bool

    private enum Phase { case idle, searching, done }

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: Space.m) {
                HStack(spacing: 12) {
                    field
                    Button("닫기") { dismiss() }
                        .font(.text)
                        .foregroundStyle(Palette.ink)
                        .buttonStyle(PressStyle())
                }
                DirectionSwitch(selection: $direction)
            }
            .padding(.horizontal, Space.screen)
            .padding(.top, Space.l)
            .padding(.bottom, Space.m)

            ScrollView {
                content
                    .padding(.horizontal, Space.screen)
                    .padding(.bottom, Space.l)
                    .animation(.easeOut(duration: 0.18), value: results)
                    .animation(.easeOut(duration: 0.18), value: phase)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(Palette.background)
        .preferredColorScheme(.dark)
        .onAppear { if query.isEmpty { focused = true } }
        .task(id: "\(trimmed)|\(direction.rawValue)") {
            // 입력이 잠깐 멈추면 찾는다.
            guard !trimmed.isEmpty else {
                results = []
                phase = .idle
                return
            }
            phase = .searching
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let found = Array(await store.search(trimmed, direction: direction).prefix(80))
            guard !Task.isCancelled else { return }
            results = found
            phase = .done
        }
        .sheet(item: $selected) { TicketSheet(flight: $0) }
    }

    private var field: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(focused ? Palette.ink : Palette.sub)
            TextField("", text: $query, prompt: Text("편명 또는 목적지").foregroundStyle(Palette.sub))
                .font(.text)
                .foregroundStyle(Palette.ink)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($focused)
            if phase == .searching {
                ProgressView().controlSize(.small).tint(Palette.sub)
            } else if !query.isEmpty {
                Button {
                    query = ""
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(Palette.faint)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("검색어 지우기")
            }
        }
        .padding(.leading, Space.m)
        .padding(.trailing, Space.s)
        .frame(height: 52)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    @ViewBuilder
    private var content: some View {
        if trimmed.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("\(store.airport.name) · 오늘부터 1주일")
                    .font(.noteStrong)
                    .foregroundStyle(Palette.sub)
                VStack(spacing: 0) {
                    hint("KE017", "편명으로")
                    Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, Space.m)
                    hint("도쿄", "목적지 이름으로")
                    Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, Space.m)
                    hint("LAX", "공항 코드로")
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            }
            .padding(.top, Space.s)
        } else if results.isEmpty {
            if phase == .done {
                EmptyState(
                    icon: "magnifyingglass",
                    title: "\"\(trimmed)\" 결과가 없어요",
                    message: "\(store.airport.name)의 1주일 \(direction.title) 여객편에서 찾아요.\n편명이나 철자를 다시 확인해 주세요."
                )
                .padding(.top, Space.xl)
            } else {
                FlightListPlaceholder(rows: 4)
            }
        } else {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.s) {
                    Text("\(store.airport.city) \(direction.title) · 1주일 \(results.count)편")
                        .font(.noteStrong)
                        .foregroundStyle(Palette.sub)
                    if store.isPreview { PreviewBadge() }
                }
                ForEach(grouped, id: \.day) { group in
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(group.label)
                            .font(.textStrong)
                            .foregroundStyle(Palette.ink)
                        FlightList(flights: group.flights) { selected = $0 }
                    }
                }
            }
            .padding(.top, Space.s)
        }
    }

    /// 결과를 날짜별로 묶는다.
    private var grouped: [(day: String, label: String, flights: [Flight])] {
        Dictionary(grouping: results, by: \.date)
            .sorted { $0.key < $1.key }
            .map { (day: $0.key, label: $0.value.first?.longDateText ?? $0.key, flights: $0.value) }
    }

    private func hint(_ example: String, _ label: String) -> some View {
        Button {
            query = example
        } label: {
            HStack {
                Text(example)
                    .font(.code(16, weight: .medium))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text(label)
                    .font(.note)
                    .foregroundStyle(Palette.sub)
            }
            .padding(.horizontal, Space.m)
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}
