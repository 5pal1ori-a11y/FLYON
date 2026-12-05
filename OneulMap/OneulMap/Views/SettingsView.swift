import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var calendar: CalendarService
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.bufferMinutes) private var bufferMinutes = 5
    @AppStorage(SettingsKey.departureAlerts) private var departureAlerts = false

    @State private var notificationDenied = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("출발 시각 알림", isOn: $departureAlerts)
                        .onChange(of: departureAlerts) { _, enabled in
                            Task { await applyAlerts(enabled) }
                        }
                    Stepper("여유 시간 \(bufferMinutes)분", value: $bufferMinutes, in: 0...30, step: 5)
                    if notificationDenied {
                        Button("알림 권한이 꺼져 있어요 · 설정 열기") { openSystemSettings() }
                            .font(.subheadline)
                    }
                } header: {
                    Text("알림")
                } footer: {
                    Text("캘린더 일정의 장소까지 이동 시간을 계산해 출발할 시각에 기기에서 알림을 보내요. 앱을 열거나 일정을 새로 고친 시점의 예상치로 예약돼요.")
                }

                Section {
                    NavigationLink("지원 현황") { SupportStatusView() }
                    NavigationLink("데이터 출처") { SourcesView() }
                } header: {
                    Text("서비스")
                }

                Section {
                    LabeledContent("위치", value: "저장하지 않음")
                    LabeledContent("일정", value: "기기 안에서만 읽음")
                    LabeledContent("즐겨찾기 \(store.favorites.count)개 · 최근 검색 \(store.recents.count)개", value: "기기에 저장")
                    Button("최근 검색 지우기") { store.clearRecents() }
                        .disabled(store.recents.isEmpty)
                    Button("저장된 데이터 모두 삭제", role: .destructive) { confirmDelete = true }
                } header: {
                    Text("개인정보")
                } footer: {
                    Text("계정이 없고 위치·일정·검색 기록을 저장하는 서버도 없어요. 장소 검색과 경로 요청은 Apple 지도 서버로, 주변 버스 정류장을 찾을 때는 현재 좌표가 오늘맵 서버로 전송되며 서버는 이를 저장하지 않아요.")
                }

                Section {
                    LabeledContent("버전", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-")
                }
            }
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
            .confirmationDialog("즐겨찾기, 최근 검색, 예약된 출발 알림을 모두 삭제할까요?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("모두 삭제", role: .destructive) {
                    store.clearAll()
                    Task { await DepartureNotifier.cancelAll() }
                }
                Button("취소", role: .cancel) {}
            }
        }
    }

    private func applyAlerts(_ enabled: Bool) async {
        if enabled {
            let granted = await DepartureNotifier.requestPermission()
            notificationDenied = !granted
            if granted {
                await DepartureNotifier.reschedule(for: calendar.events)
            } else {
                departureAlerts = false
            }
        } else {
            await DepartureNotifier.cancelAll()
        }
    }
}

/// 기능별로 지금 쓸 수 있는지, 무엇이 있어야 켜지는지 숨기지 않고 보여 준다.
struct SupportStatusView: View {
    private struct Item: Identifiable {
        let id = UUID()
        let name: String
        let detail: String
        let available: Bool
    }

    private let available: [Item] = [
        Item(name: "지도, 현재 위치, 장소 검색", detail: "Apple 지도", available: true),
        Item(name: "도보·자동차 경로", detail: "Apple 지도 경로, 지도 위 표시", available: true),
        Item(name: "대중교통 예상 소요 시간", detail: "Apple 지도 예상치. 노선·환승·요금은 Apple 지도 앱에서 확인", available: true),
        Item(name: "오늘 일정과 출발 시각", detail: "Apple 캘린더 읽기, 기기 알림", available: true),
        Item(name: "즐겨찾기, 최근 검색", detail: "기기 저장", available: true)
    ]

    /// 서버 주소가 들어 있는 빌드에서만 쓸 수 있다. 실제 제공 여부는 서버에 등록된 인증키에 따라 화면에서 안내한다.
    private let realtime = Item(
        name: "지하철(수도권)·버스(서울 제외) 실시간 도착",
        detail: TransitService.isConfigured
            ? "서버가 공공 API를 중계해요. 서울 열린데이터광장, 국토교통부 TAGO"
            : "이 빌드에는 서버 주소가 들어 있지 않아요.",
        available: TransitService.isConfigured
    )

    private let pending: [Item] = [
        Item(name: "서울 시내버스 실시간 도착", detail: "TAGO에 없어 서울시 버스 API를 따로 연결해야 해요.", available: false),
        Item(name: "대중교통 통합 경로(노선·환승·요금)", detail: "민간 경로 API의 요금과 상업 이용 조건 확인 뒤 연결해요.", available: false),
        Item(name: "자전거 경로", detail: "경로 공급자 확정 뒤 추가해요.", available: false),
        Item(name: "철도 시간표", detail: "서버 연결 뒤 시간표 기준으로 제공해요. 실시간 지연은 공개 데이터가 확인되지 않았어요.", available: false),
        Item(name: "항공편 상태", detail: "서버 연결 뒤 국내 공항부터 제공해요.", available: false),
        Item(name: "AI 비서(모델 기반)", detail: "지금은 규칙 기반이에요. 모델 서버 연결이 필요해요.", available: false),
        Item(name: "지연·장애·날씨 알림", detail: "서버 푸시가 필요해요.", available: false),
        Item(name: "Google·Outlook 캘린더 직접 연동", detail: "기기 캘린더에 추가한 계정은 지금도 읽어요.", available: false),
        Item(name: "계정, 구독, 기업 기능", detail: "서버와 사업자 준비 뒤 제공해요.", available: false)
    ]

    var body: some View {
        List {
            Section("지금 사용할 수 있어요") {
                ForEach(available) { row($0) }
                if realtime.available { row(realtime) }
            }
            Section("아직 연결되지 않았어요") {
                if !realtime.available { row(realtime) }
                ForEach(pending) { row($0) }
            }
        }
        .navigationTitle("지원 현황")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ item: Item) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Image(systemName: item.available ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(item.available ? Theme.onTime : Theme.textSecondary)
                .accessibilityLabel(item.available ? "사용 가능" : "미연결")
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                Text(item.detail)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }
}

struct SourcesView: View {
    var body: some View {
        List {
            Section {
                LabeledContent("지도, 장소 검색", value: "Apple 지도")
                LabeledContent("경로, 예상 소요 시간", value: "Apple 지도")
                LabeledContent("일정", value: "기기 캘린더(EventKit)")
                LabeledContent("지하철 실시간 도착", value: "서울 열린데이터광장")
                LabeledContent("버스 정류장·실시간 도착", value: "국토교통부 TAGO")
            } footer: {
                Text("경로와 소요 시간 옆에는 받아 온 시각을 함께 표시해요. 실시간 도착 정보는 서버가 공공 API에서 받아 전달하며, 받지 못하면 값을 만들어 내지 않고 받지 못했다고 표시해요.")
            }
        }
        .navigationTitle("데이터 출처")
        .navigationBarTitleDisplayMode(.inline)
    }
}
