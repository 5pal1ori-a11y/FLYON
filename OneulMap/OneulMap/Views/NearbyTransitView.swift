import CoreLocation
import SwiftUI

/// 주변 지하철역과 버스 정류장. 고르면 실시간 도착 정보를 보여 준다.
struct NearbyTransitView: View {
    @EnvironmentObject private var location: LocationManager
    @Environment(\.dismiss) private var dismiss

    @State private var stations: [NearbyStation] = []
    @State private var stops: [BusStop] = []
    @State private var busProblem: String?
    @State private var state: LoadState = .idle

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("주변 교통")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("닫기") { dismiss() }
                    }
                }
                .navigationDestination(for: NearbyStation.self) { SubwayArrivalsView(station: $0) }
                .navigationDestination(for: BusStop.self) { BusArrivalsView(stop: $0) }
                .task(id: location.location == nil) { await load() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !TransitService.isConfigured {
            MessageState(
                icon: "antenna.radiowaves.left.and.right.slash",
                title: "실시간 도착 정보가 연결되지 않은 빌드예요",
                detail: "이 빌드에는 서버 주소가 들어 있지 않아요. 배포용 빌드에서 제공돼요."
            )
        } else if location.location == nil && location.isDenied {
            MessageState(
                icon: "location.slash",
                title: "현재 위치를 알 수 없어요",
                detail: "위치 권한을 허용하면 주변 역과 정류장을 찾아 드려요.",
                actionTitle: "설정 열기"
            ) {
                openSystemSettings()
            }
        } else if location.location == nil {
            MessageState(icon: "location", title: "위치를 확인하는 중이에요", detail: "잠시만 기다려 주세요.")
        } else if state == .loading && stations.isEmpty && stops.isEmpty {
            ProgressView("주변 역과 정류장을 찾는 중이에요")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                Section {
                    if stations.isEmpty {
                        Text("1.2km 안에서 지하철역을 찾지 못했어요.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    ForEach(stations) { station in
                        NavigationLink(value: station) {
                            PlaceRow(icon: "tram.fill", title: station.displayName, subtitle: Format.distance(station.distance))
                        }
                    }
                } header: {
                    Text("지하철역")
                } footer: {
                    Text("역 목록은 Apple 지도, 도착 정보는 서울 열린데이터광장(수도권 노선)에서 받아요.")
                }

                Section {
                    if let busProblem {
                        Text(busProblem)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    } else if stops.isEmpty {
                        Text("주변에서 버스 정류장을 찾지 못했어요.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    ForEach(stops) { stop in
                        NavigationLink(value: stop) {
                            PlaceRow(icon: "bus.fill", title: stop.name, subtitle: stopSubtitle(stop))
                        }
                    }
                } header: {
                    Text("버스 정류장")
                } footer: {
                    Text("국토교통부 TAGO 기준이에요. 서울 시내버스는 TAGO에 없어 아직 제공하지 않아요.")
                }
            }
            .listStyle(.insetGrouped)
            .refreshable { await load() }
        }
    }

    private func stopSubtitle(_ stop: BusStop) -> String {
        guard let here = location.location else { return stop.number }
        let distance = here.distance(from: CLLocation(latitude: stop.latitude, longitude: stop.longitude))
        return stop.number.isEmpty ? Format.distance(distance) : "\(stop.number) · \(Format.distance(distance))"
    }

    private func load() async {
        guard TransitService.isConfigured, let here = location.location else { return }
        state = .loading
        async let foundStations = NearbyStation.find(near: here)
        do {
            let feed = try await TransitService.busStops(near: here.coordinate)
            stops = Array(feed.items.prefix(15))
            busProblem = nil
        } catch {
            stops = []
            busProblem = error.localizedDescription
        }
        let found = await foundStations
        stations = Array(found.prefix(8))
        state = .loaded
    }
}

// MARK: 지하철 도착

struct SubwayArrivalsView: View {
    let station: NearbyStation

    @State private var feed: TransitFeed<SubwayArrival>?
    @State private var problem: String?
    @State private var loading = false

    var body: some View {
        ArrivalScaffold(
            title: station.displayName,
            isEmpty: feed?.items.isEmpty ?? true,
            emptyText: "지금 들어오는 열차 정보가 없어요. 운행이 끝났거나 실시간 정보를 제공하지 않는 노선일 수 있어요.",
            source: feed?.source,
            fetchedAt: feed?.fetchedAt,
            stale: feed?.isStale ?? false,
            problem: problem,
            loading: loading,
            reload: load
        ) {
            ForEach(feed?.items ?? []) { arrival in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(arrival.line) · \(arrival.heading)")
                            .font(.headline)
                            .foregroundStyle(Theme.textPrimary)
                        HStack(spacing: Theme.Space.s) {
                            Text(arrival.position.isEmpty ? arrival.direction : "현재 \(arrival.position)")
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                            if arrival.express { StatusBadge(text: "급행", kind: .neutral) }
                            if arrival.lastTrain { StatusBadge(text: "막차", kind: .caution) }
                        }
                    }
                    Spacer(minLength: Theme.Space.s)
                    Text(remainingText(arrival))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.trailing)
                }
                .padding(.vertical, Theme.Space.xs)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// 남은 초가 있으면 분으로, 없으면 제공처 문구("전역 도착" 등)를 그대로 보여 준다.
    private func remainingText(_ arrival: SubwayArrival) -> String {
        if let seconds = arrival.seconds {
            return seconds < 60 ? "곧 도착" : "\(seconds / 60)분"
        }
        return arrival.message.isEmpty ? "정보 없음" : arrival.message
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            feed = try await TransitService.subwayArrivals(station: station.queryName)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

// MARK: 버스 도착

struct BusArrivalsView: View {
    let stop: BusStop

    @State private var feed: TransitFeed<BusArrival>?
    @State private var problem: String?
    @State private var loading = false

    var body: some View {
        ArrivalScaffold(
            title: stop.name,
            isEmpty: feed?.items.isEmpty ?? true,
            emptyText: "지금 도착 예정인 버스가 없어요.",
            source: feed?.source,
            fetchedAt: feed?.fetchedAt,
            stale: feed?.isStale ?? false,
            problem: problem,
            loading: loading,
            reload: load
        ) {
            ForEach(feed?.items ?? []) { arrival in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(arrival.route)
                            .font(.headline)
                            .foregroundStyle(Theme.textPrimary)
                        HStack(spacing: Theme.Space.s) {
                            if !arrival.routeType.isEmpty {
                                Text(arrival.routeType)
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            if let stopsAway = arrival.stopsAway {
                                Text("\(stopsAway)정거장 전")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            if arrival.lowFloor { StatusBadge(text: "저상", kind: .neutral) }
                        }
                    }
                    Spacer(minLength: Theme.Space.s)
                    Text(arrival.seconds.map { $0 < 60 ? "곧 도착" : "\($0 / 60)분" } ?? "정보 없음")
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                }
                .padding(.vertical, Theme.Space.xs)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            feed = try await TransitService.busArrivals(stop: stop)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

// MARK: 도착 화면 공통 틀

/// 로딩·빈 화면·오류·출처 표기와 20초 자동 새로 고침을 한곳에서 처리한다.
struct ArrivalScaffold<Rows: View>: View {
    let title: String
    let isEmpty: Bool
    let emptyText: String
    let source: String?
    let fetchedAt: Date?
    let stale: Bool
    let problem: String?
    let loading: Bool
    let reload: () async -> Void
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        List {
            if let problem {
                Section {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textPrimary)
                    Button("다시 시도") { Task { await reload() } }
                }
            }
            Section {
                if fetchedAt == nil && loading {
                    HStack(spacing: Theme.Space.m) {
                        ProgressView()
                        Text("도착 정보를 받는 중이에요")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                } else if isEmpty && problem == nil {
                    Text(emptyText)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    rows()
                }
            } footer: {
                if let source, let fetchedAt {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        if stale || problem != nil {
                            StatusBadge(text: "지연된 정보", kind: .caution)
                        } else {
                            StatusBadge(text: "실시간", kind: .good)
                        }
                        SourceStamp(source: source, date: fetchedAt, verb: "갱신")
                    }
                    .padding(.top, Theme.Space.xs)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload() }
        .task {
            // 화면이 보이는 동안 20초마다 새로 받는다. 화면을 벗어나면 취소된다.
            while !Task.isCancelled {
                await reload()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }
}
