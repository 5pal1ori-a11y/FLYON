import MapKit
import SwiftUI

enum SheetKind: String, Identifiable {
    case search, today, assistant, transit, settings
    var id: String { rawValue }
}

/// 홈. 지도가 화면 전체를 차지하고, 위에는 검색창, 아래에는 상황에 맞는 패널이 올라온다.
struct HomeMapView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var location: LocationManager
    @EnvironmentObject private var calendar: CalendarService
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKey.bufferMinutes) private var bufferMinutes = 5
    @AppStorage(SettingsKey.departureAlerts) private var departureAlerts = false

    @State private var sheet: SheetKind?

    var body: some View {
        Map(position: $model.camera) {
            UserAnnotation()
            if let place = model.focusedPlace {
                Marker(place.name, coordinate: place.coordinate)
                    .tint(Theme.brand)
            }
            if let polyline = model.selectedOption?.polyline {
                MapPolyline(polyline)
                    .stroke(Theme.brand, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
        .safeAreaInset(edge: .top, spacing: 0) { topBar }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomPanel }
        .sheet(item: $sheet) { kind in
            switch kind {
            case .search:
                SearchSheet { place in
                    store.addRecent(place)
                    model.select(place)
                }
            case .today:
                TodayView { place in
                    model.showRoutes(to: place)
                }
            case .assistant:
                AssistantView { place, mode in
                    store.addRecent(place)
                    model.showRoutes(to: place, mode: mode)
                }
            case .transit:
                NearbyTransitView()
            case .settings:
                SettingsView()
            }
        }
        .task { location.start() }
        .task(id: location.isAuthorized) { await refreshCalendar() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshCalendar() } }
        }
    }

    private func refreshCalendar() async {
        guard calendar.hasAccess else { return }
        await calendar.refresh(origin: location.location, bufferMinutes: bufferMinutes)
        if departureAlerts {
            await DepartureNotifier.reschedule(for: calendar.events)
        }
    }

    // MARK: 위쪽 검색창

    private var topBar: some View {
        VStack(spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.s) {
                Button {
                    sheet = .search
                } label: {
                    HStack(spacing: Theme.Space.s) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Theme.textSecondary)
                        Text("장소, 주소 검색")
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Theme.Space.l)
                    .frame(minHeight: 48)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                }
                .accessibilityLabel("장소 검색")

                CircleIconButton(systemImage: "tram", label: "주변 교통") { sheet = .transit }
                CircleIconButton(systemImage: "text.bubble", label: "이동 비서") { sheet = .assistant }
                CircleIconButton(systemImage: "gearshape", label: "설정") { sheet = .settings }
            }
            if location.isDenied {
                HStack(spacing: Theme.Space.s) {
                    Image(systemName: "location.slash")
                    Text("위치 권한이 꺼져 있어 현재 위치 기준 경로를 계산할 수 없어요.")
                        .font(.caption)
                    Spacer(minLength: 0)
                    Button("설정 열기") { openSystemSettings() }
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(Theme.textPrimary)
                .padding(Theme.Space.m)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.s)
        .padding(.bottom, Theme.Space.s)
    }

    // MARK: 아래 패널

    @ViewBuilder
    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch model.panel {
            case .idle:
                idlePanel
            case .place(let place):
                PlacePanel(place: place)
            case .routes(let place):
                RoutePanel(place: place)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Theme.Space.l)
        .padding(.bottom, Theme.Space.s)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.sheet, topTrailingRadius: Theme.Radius.sheet)
                .fill(.regularMaterial)
                .ignoresSafeArea(edges: .bottom)
        }
        .animation(.default, value: model.panel)
    }

    private var idlePanel: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Button {
                sheet = .today
            } label: {
                HStack(spacing: Theme.Space.m) {
                    Image(systemName: "calendar")
                        .font(.title3)
                        .foregroundStyle(Theme.brand)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(todayTitle)
                            .font(.headline)
                            .foregroundStyle(Theme.textPrimary)
                        Text(todaySubtitle)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Theme.Space.l)

            if !store.favorites.isEmpty {
                Divider().overlay(Theme.divider)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(store.favorites) { place in
                            Button {
                                model.select(place)
                            } label: {
                                Label(place.name, systemImage: "star.fill")
                                    .font(.subheadline)
                                    .lineLimit(1)
                                    .padding(.horizontal, Theme.Space.m)
                                    .frame(minHeight: 44)
                                    .background(Theme.elevated, in: Capsule())
                            }
                            .foregroundStyle(Theme.textPrimary)
                        }
                    }
                    .padding(.horizontal, Theme.Space.l)
                }
            }
        }
    }

    private var todayTitle: String {
        if let next = calendar.nextDeparture, let leaveAt = next.leaveAt {
            let remaining = leaveAt.timeIntervalSinceNow
            if remaining <= 0 { return "지금 출발해야 해요" }
            return "\(Format.duration(remaining)) 뒤 출발"
        }
        return "오늘 일정"
    }

    private var todaySubtitle: String {
        if let next = calendar.nextDeparture {
            return "\(Format.clock(next.start)) \(next.title)"
        }
        if !calendar.hasAccess { return "캘린더를 연결하면 출발 시각을 알려 드려요" }
        if calendar.events.isEmpty { return "오늘 남은 일정이 없어요" }
        return "남은 일정 \(calendar.events.count)개"
    }
}

func openSystemSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
    }
}

// MARK: 장소 상세

struct PlacePanel: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: Store
    let place: Place

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(place.name)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    if !place.address.isEmpty {
                        Text(place.address)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: Theme.Space.s)
                Button {
                    model.close()
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("닫기")
            }
            HStack(spacing: Theme.Space.s) {
                Button {
                    model.showRoutes(to: place)
                } label: {
                    Label("경로 보기", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                Button {
                    store.toggleFavorite(place)
                } label: {
                    Image(systemName: store.isFavorite(place) ? "star.fill" : "star")
                        .font(.headline)
                        .frame(width: 48, height: 48)
                        .background(Theme.elevated, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                }
                .accessibilityLabel(store.isFavorite(place) ? "즐겨찾기 해제" : "즐겨찾기 추가")
            }
        }
        .padding(.horizontal, Theme.Space.l)
    }
}
