import SwiftUI
import UIKit
import UserNotifications

/// 알림 설정. 모든 알림은 기본으로 꺼져 있고, 사용자가 켠 항목만 보낸다.
struct NotificationSettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var status: UNAuthorizationStatus = .notDetermined

    var body: some View {
        List {
            if status == .denied {
                Section {
                    VStack(alignment: .leading, spacing: SDSpace.s) {
                        Text("알림이 꺼져 있어요")
                            .font(.sdBodyStrong)
                        Text("iPhone 설정에서 스쿨데이 알림을 허용해야 받을 수 있어요.")
                            .font(.sdCaption)
                            .foregroundStyle(Color.sdSubText)
                    }
                    Button("설정 열기") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            }

            Section {
                Toggle("오늘의 시간표", isOn: binding(\.morningTimetable))
                Toggle("오늘의 급식", isOn: binding(\.meal))
                Toggle("직접 등록한 일정", isOn: binding(\.customEvent))
                timePicker("알림 시각", minutes: \.morningMinutes, range: 6 * 60...10 * 60)
            } header: {
                Text("아침")
            } footer: {
                Text("수업이나 급식 정보가 없는 날에는 보내지 않아요.")
            }

            Section {
                Toggle("내일 시간표", isOn: binding(\.eveningTimetable))
                Toggle("내일 시험", isOn: binding(\.exam))
                Toggle("내일 학교 행사", isOn: binding(\.schoolEvent))
                timePicker("알림 시각", minutes: \.eveningMinutes, range: 17 * 60...21 * 60)
            } header: {
                Text("저녁")
            } footer: {
                Text("알림은 이 기기 안에서 일주일 치를 미리 예약해요. 앱을 일주일 넘게 열지 않으면 다시 열 때까지 알림이 쉬어요.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.sdBackground)
        .tint(Color.sdPrimary)
        .navigationTitle("알림 설정")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase) {
            // 설정 앱에서 권한을 바꾸고 돌아온 경우를 반영한다.
            status = await NotificationScheduler.authorizationStatus()
        }
    }

    private func binding(_ keyPath: WritableKeyPath<NotificationSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { app.notificationSettings[keyPath: keyPath] && status != .denied },
            set: { newValue in Task { await set(keyPath, to: newValue) } }
        )
    }

    private func set(_ keyPath: WritableKeyPath<NotificationSettings, Bool>, to newValue: Bool) async {
        if newValue {
            if status == .notDetermined {
                _ = await NotificationScheduler.requestAuthorization()
                status = await NotificationScheduler.authorizationStatus()
            }
            // 권한이 없으면 켜지 않는다. (위쪽 안내가 이유를 알려 준다)
            guard NotificationScheduler.isAllowed(status) else { return }
        }
        var settings = app.notificationSettings
        settings[keyPath: keyPath] = newValue
        app.saveNotificationSettings(settings)
    }

    private func timePicker(
        _ title: String, minutes keyPath: WritableKeyPath<NotificationSettings, Int>, range: ClosedRange<Int>
    ) -> some View {
        DatePicker(
            title,
            selection: Binding(
                get: { Self.date(minutes: app.notificationSettings[keyPath: keyPath]) },
                set: { newValue in
                    var settings = app.notificationSettings
                    settings[keyPath: keyPath] = min(max(SDCalendar.minutesOfDay(newValue), range.lowerBound), range.upperBound)
                    app.saveNotificationSettings(settings)
                }
            ),
            in: Self.date(minutes: range.lowerBound)...Self.date(minutes: range.upperBound),
            displayedComponents: .hourAndMinute
        )
        .environment(\.timeZone, SDCalendar.timeZone)
    }

    private static func date(minutes: Int) -> Date {
        SDCalendar.calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }
}
