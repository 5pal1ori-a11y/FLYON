import SwiftUI

struct HomeView: View {
    @Environment(FlightStore.self) private var store
    @State private var showSearch = DebugShot.screen == "search"
    @State private var selected: Flight?

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header

                    Button { showSearch = true } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 16, weight: .semibold))
                            Text("내 항공편 검색하기")
                                .font(.app(16, weight: .semibold))
                            Spacer()
                            Text("편명 · 목적지")
                                .font(.app(12))
                                .foregroundStyle(Palette.faint)
                        }
                        .foregroundStyle(Palette.sub)
                        .padding(.horizontal, 16)
                        .frame(height: 52)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Palette.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    Picker("구분", selection: $store.direction) {
                        ForEach(Direction.allCases) { direction in
                            Text(direction.title).tag(direction)
                        }
                    }
                    .pickerStyle(.segmented)

                    BoardPanel(
                        title: store.direction.english,
                        subtitle: "ICN 인천국제공항 · \(store.direction.title)",
                        direction: store.direction,
                        flights: store.board,
                        isPreview: store.isPreview,
                        emptyText: store.isLoading ? "불러오는 중…" : "곧 \(store.direction.title)하는 항공편이 없어요",
                        onSelect: { selected = $0 }
                    ) {
                        HStack {
                            if store.isLoading {
                                ProgressView().controlSize(.mini).tint(Palette.sub)
                            }
                            if let updated = store.updatedAt {
                                Text("\(updated, format: .dateTime.hour().minute().second()) 기준 · 1분마다 갱신")
                            }
                            Spacer()
                            Text("상위 10편")
                        }
                        .font(.app(11))
                        .foregroundStyle(Palette.faint)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Palette.tile.opacity(0.6))
                    }
                    .id(store.direction)

                    if let notice = store.notice {
                        Label(notice, systemImage: "info.circle")
                            .font(.app(12))
                            .foregroundStyle(Palette.sub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
            }
            .background(Palette.background)
            .refreshable { await store.refreshBoard() }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: store.direction) {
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
                .frame(height: 26)
                .foregroundStyle(Palette.ink)
                .accessibilityLabel("AIRLOG")
            Spacer()
            Text(Date(), format: .dateTime.month().day().weekday(.wide))
                .font(.app(13, weight: .medium))
                .foregroundStyle(Palette.sub)
        }
        .padding(.top, 4)
    }
}

/// 내 항공편 검색: 편명·목적지·항공사로 오늘 운항편을 찾아 전광판 모양으로 보여 준다.
struct SearchView: View {
    @Environment(FlightStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = DebugShot.screen == "search" ? "KE" : ""
    @State private var direction: Direction = .departure
    @State private var results: [Flight] = []
    @State private var searched = false
    @State private var isSearching = false
    @State private var selected: Flight?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Palette.sub)
                        TextField("편명(KE017) 또는 목적지(도쿄, NRT)", text: $query)
                            .font(.app(16, weight: .medium))
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .focused($focused)
                            .onSubmit { Task { await run() } }
                        if !query.isEmpty {
                            Button { query = ""; results = []; searched = false } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.faint)
                            }
                            .accessibilityLabel("지우기")
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 50)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    Picker("구분", selection: $direction) {
                        ForEach(Direction.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if searched {
                        BoardPanel(
                            title: "MY FLIGHT",
                            subtitle: "\"\(query)\" 검색 결과 \(results.count)편 · 오늘 \(direction.title)",
                            direction: direction,
                            flights: results,
                            isPreview: store.isPreview,
                            emptyText: isSearching ? "찾는 중…" : "오늘 운항편 중에 찾지 못했어요",
                            onSelect: { selected = $0 }
                        ) { EmptyView() }
                        .id("\(direction.rawValue)-\(results.count)-\(query)")
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "airplane.circle")
                                .font(.system(size: 44, weight: .light))
                                .foregroundStyle(Palette.faint)
                            Text("편명이나 목적지를 입력하면\n탑승구·시각·현황을 전광판으로 보여 드려요")
                                .font(.app(14))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(Palette.sub)
                        }
                        .padding(.top, 60)
                    }
                }
                .padding(16)
            }
            .background(Palette.background)
            .navigationTitle("내 항공편 검색")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
            .onAppear {
                if query.isEmpty { focused = true } else { Task { await run() } }
            }
            .onChange(of: direction) { Task { await run() } }
            .sheet(item: $selected) { TicketSheet(flight: $0) }
        }
        .preferredColorScheme(.dark)
    }

    private func run() async {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isSearching = true
        searched = true
        results = Array(await store.search(query, direction: direction).prefix(30))
        isSearching = false
    }
}
