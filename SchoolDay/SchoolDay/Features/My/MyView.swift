import SwiftUI

struct MyView: View {
    let profile: StudentProfile

    @Environment(AppState.self) private var app
    @State private var isEditingStudent = false
    @State private var isChangingSchool = false
    @State private var isRefreshing = false
    @State private var didRefresh = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    profileRow
                    Button("학생 정보 수정") { isEditingStudent = true }
                    Button("학교 변경") { isChangingSchool = true }
                }

                Section("알림") {
                    NavigationLink {
                        NotificationSettingsView()
                    } label: {
                        LabeledContent("알림 설정", value: app.notificationSettings.isAnyEnabled ? "켜짐" : "꺼짐")
                    }
                }

                Section("화면") {
                    Picker("화면 모드", selection: Binding(get: { app.appearance }, set: { app.setAppearance($0) })) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                    }
                    NavigationLink("수업 시간 설정") { PeriodSettingsView() }
                }

                Section {
                    Button {
                        Task {
                            isRefreshing = true
                            await app.refreshAllData()
                            isRefreshing = false
                            didRefresh = true
                        }
                    } label: {
                        HStack {
                            Text("데이터 새로고침")
                            Spacer()
                            if isRefreshing {
                                ProgressView()
                            } else if didRefresh {
                                Text("완료").foregroundStyle(Color.sdSubText)
                            }
                        }
                    }
                    .disabled(isRefreshing)
                } header: {
                    Text("데이터")
                } footer: {
                    Text("저장해 둔 급식 · 시간표 · 학사일정을 지우고 새로 불러와요.\n출처: \(AppInfo.dataSource)")
                }

                Section("정보") {
                    NavigationLink("학교 정보") { SchoolInfoView(school: profile.school) }
                    NavigationLink("개인정보 처리방침") { LegalDocumentView(document: .privacy) }
                    NavigationLink("서비스 이용약관") { LegalDocumentView(document: .terms) }
                    LabeledContent("앱 버전", value: AppInfo.version)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.sdBackground)
            .navigationTitle("MY")
            .sensoryFeedback(.success, trigger: didRefresh) { _, new in new }
            .sheet(isPresented: $isEditingStudent) {
                NavigationStack {
                    StudentInfoView(school: profile.school, initial: profile, buttonTitle: "저장") { updated in
                        app.saveProfile(updated)
                        isEditingStudent = false
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("닫기") { isEditingStudent = false }
                        }
                    }
                }
            }
            .sheet(isPresented: $isChangingSchool) {
                SchoolSetupFlow(mode: .change) { updated in
                    app.saveProfile(updated)
                    isChangingSchool = false
                }
            }
        }
    }

    private var profileRow: some View {
        HStack(spacing: SDSpace.l) {
            Image(systemName: "person.fill")
                .font(.title3)
                .foregroundStyle(Color.sdPrimary)
                .frame(width: 52, height: 52)
                .background(Color.sdPrimarySoft, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: SDSpace.xs) {
                Text(profile.school.name)
                    .font(.sdCardTitle)
                    .foregroundStyle(Color.sdText)
                Text(profile.classLabel + (profile.number.map { " \($0)번" } ?? ""))
                    .font(.sdCaption)
                    .foregroundStyle(Color.sdSubText)
            }
        }
        .padding(.vertical, SDSpace.xs)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 수업 시간 설정

/// NEIS는 교시별 시각을 제공하지 않으므로 사용자가 학교에 맞게 직접 맞춘다.
struct PeriodSettingsView: View {
    @Environment(AppState.self) private var app
    @State private var settings = PeriodSettings.default(for: nil)
    @State private var startTime = Date()
    @State private var isLoaded = false

    var body: some View {
        List {
            Section {
                DatePicker("1교시 시작", selection: $startTime, displayedComponents: .hourAndMinute)
                    .environment(\.timeZone, SDCalendar.timeZone)
                Stepper("수업 \(settings.lessonMinutes)분", value: $settings.lessonMinutes, in: 30...60, step: 5)
                Stepper("쉬는 시간 \(settings.breakMinutes)분", value: $settings.breakMinutes, in: 5...20, step: 5)
            } footer: {
                Text("학교에서 제공하는 정보가 아니에요. 우리 학교 시정표에 맞게 설정해 주세요.")
            }

            Section("점심시간") {
                Stepper("\(settings.lunchAfterPeriod)교시 후", value: $settings.lunchAfterPeriod, in: 3...5)
                Stepper("\(settings.lunchMinutes)분", value: $settings.lunchMinutes, in: 40...90, step: 5)
            }

            Section("미리 보기") {
                ForEach(1...7, id: \.self) { period in
                    LabeledContent("\(period)교시", value: settings.label(for: period))
                        .monospacedDigit()
                }
            }

            Section {
                Button("기본값으로 되돌리기") {
                    settings = .default(for: app.profile?.school.level)
                    startTime = Self.date(hour: settings.startHour, minute: settings.startMinute)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.sdBackground)
        .navigationTitle("수업 시간 설정")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !isLoaded else { return }
            settings = app.periodSettings
            startTime = Self.date(hour: settings.startHour, minute: settings.startMinute)
            isLoaded = true
        }
        .onChange(of: startTime) { _, newValue in
            let minutes = SDCalendar.minutesOfDay(newValue)
            settings.startHour = minutes / 60
            settings.startMinute = minutes % 60
        }
        .onChange(of: settings) { _, newValue in
            if isLoaded { app.savePeriodSettings(newValue) }
        }
    }

    private static func date(hour: Int, minute: Int) -> Date {
        SDCalendar.calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }
}

// MARK: - 학교 정보

struct SchoolInfoView: View {
    let school: School

    var body: some View {
        List {
            Section {
                LabeledContent("학교", value: school.name)
                if !school.kind.isEmpty { LabeledContent("학교급", value: school.kind) }
                if !school.foundation.isEmpty { LabeledContent("설립", value: school.foundation) }
                if !school.coeducation.isEmpty { LabeledContent("남녀공학", value: school.coeducation) }
                if !school.officeName.isEmpty { LabeledContent("교육청", value: school.officeName) }
            }

            Section {
                if !school.address.isEmpty {
                    VStack(alignment: .leading, spacing: SDSpace.xs) {
                        Text("주소").font(.sdCaption).foregroundStyle(Color.sdSubText)
                        Text(school.address).textSelection(.enabled)
                    }
                }
                if !school.phone.isEmpty, let url = URL(string: "tel:" + school.phone.filter { $0.isNumber }) {
                    Link(destination: url) {
                        LabeledContent("전화", value: school.phone)
                    }
                }
                if let url = homepageURL {
                    Link(destination: url) {
                        LabeledContent("홈페이지", value: school.homepage)
                    }
                }
            } header: {
                Text("연락처")
            } footer: {
                Text("출처: \(AppInfo.dataSource)")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.sdBackground)
        .navigationTitle("학교 정보")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var homepageURL: URL? {
        let raw = school.homepage.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { return nil }
        return URL(string: raw.contains("://") ? raw : "http://" + raw)
    }
}
