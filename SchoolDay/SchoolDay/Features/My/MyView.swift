import SwiftUI

struct MyView: View {
    let profile: StudentProfile

    @Environment(AppState.self) private var app
    @Environment(CommunityStore.self) private var community
    @State private var isEditingStudent = false
    @State private var isChangingSchool = false
    @State private var isRefreshing = false
    @State private var didRefresh = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    profileSection

                    group("학교생활") {
                        NavigationLink {
                            NotificationSettingsView()
                        } label: {
                            SDMenuRow(
                                systemImage: "bell", title: "알림",
                                value: app.notificationSettings.isAnyEnabled ? "켜짐" : "꺼짐"
                            )
                        }
                        SDMenuDivider()
                        NavigationLink {
                            PeriodSettingsView()
                        } label: {
                            SDMenuRow(
                                systemImage: "clock", title: "수업 시간",
                                value: "\(app.periodSettings.lessonMinutes)분 수업"
                            )
                        }
                        SDMenuDivider()
                        NavigationLink {
                            TimetableSettingsView()
                        } label: {
                            SDMenuRow(systemImage: "calendar.day.timeline.left", title: "시간표 설정")
                        }
                        SDMenuDivider()
                        NavigationLink {
                            SchoolInfoView(school: profile.school)
                        } label: {
                            SDMenuRow(systemImage: "building.columns", title: "학교 정보")
                        }
                        SDMenuDivider()
                        NavigationLink {
                            CommunitySettingsView()
                        } label: {
                            SDMenuRow(
                                systemImage: "bubble.left.and.bubble.right", title: "커뮤니티",
                                value: community.isJoined ? (community.nickname ?? "") : "시작 전"
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: SDSpace.s) {
                        group("앱 설정") {
                            Menu {
                                Picker("화면 모드", selection: Binding(get: { app.appearance }, set: { app.setAppearance($0) })) {
                                    ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                                }
                            } label: {
                                SDMenuRow(systemImage: "circle.lefthalf.filled", title: "화면 모드", value: app.appearance.title)
                            }
                            SDMenuDivider()
                            Button {
                                Task {
                                    isRefreshing = true
                                    didRefresh = false
                                    await app.refreshAllData()
                                    isRefreshing = false
                                    didRefresh = true
                                }
                            } label: {
                                HStack(spacing: 0) {
                                    SDMenuRow(
                                        systemImage: "arrow.clockwise", title: "데이터 새로고침",
                                        value: didRefresh ? "완료" : nil, showsChevron: false
                                    )
                                    if isRefreshing { ProgressView().padding(.leading, SDSpace.s) }
                                }
                            }
                            .disabled(isRefreshing)
                            SDMenuDivider()
                            NavigationLink {
                                LegalDocumentView(document: .terms)
                            } label: {
                                SDMenuRow(systemImage: "doc.text", title: "서비스 이용약관")
                            }
                            SDMenuDivider()
                            NavigationLink {
                                LegalDocumentView(document: .privacy)
                            } label: {
                                SDMenuRow(systemImage: "hand.raised", title: "개인정보 처리방침")
                            }
                            SDMenuDivider()
                            SDMenuRow(systemImage: "info.circle", title: "앱 버전", value: AppInfo.version, showsChevron: false)
                        }
                        Text("데이터 새로고침은 저장해 둔 급식 · 시간표 · 학사일정을 지우고 새로 불러와요.")
                            .font(.sdCaption)
                            .foregroundStyle(Color.sdSubText)
                            .padding(.horizontal, SDSpace.xs)
                    }

                    Text("급식 · 시간표 · 학사일정 출처: \(AppInfo.dataSource)")
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                        .padding(.horizontal, SDSpace.xs)
                }
                .padding(.horizontal, SDSpace.xl)
                .padding(.bottom, SDSpace.xxl)
            }
            .buttonStyle(.plain)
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

    // MARK: 프로필

    private var profileSection: some View {
        VStack(spacing: SDSpace.l) {
            HStack(spacing: SDSpace.l) {
                // 학년-반을 프로필 표식으로 쓴다. (사진·이름을 받지 않는다)
                Text("\(profile.grade)-\(profile.classNumber)")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, SDSpace.xs)
                    .frame(width: 64, height: 64)
                    .background(Color.sdHero, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.classLabel + (profile.number.map { " \($0)번" } ?? ""))
                        .font(.sdSubStrong)
                        .foregroundStyle(Color.sdPrimary)
                    Text(profile.school.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Color.sdText)
                        .lineLimit(2)
                    Text([profile.school.kind, profile.school.region].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.sdCaption)
                        .foregroundStyle(Color.sdSubText)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            HStack(spacing: SDSpace.s) {
                Button("학생 정보 수정") { isEditingStudent = true }
                Button("학교 변경") { isChangingSchool = true }
            }
            .buttonStyle(SDSecondaryButtonStyle())
        }
        .padding(SDSpace.xl)
        .sdCard()
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SDSpace.s) {
            Text(title)
                .font(.sdCaptionStrong)
                .foregroundStyle(Color.sdSubText)
                .padding(.horizontal, SDSpace.xs)
            SDMenuGroup { content() }
        }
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
        .background(Color.sdGrouped)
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
        .background(Color.sdGrouped)
        .navigationTitle("학교 정보")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var homepageURL: URL? {
        let raw = school.homepage.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { return nil }
        return URL(string: raw.contains("://") ? raw : "http://" + raw)
    }
}

// MARK: - 시간표 설정

struct TimetableSettingsView: View {
    @Environment(AppState.self) private var app
    @AppStorage("timetable.showsWeek") private var showsWeek = false
    @State private var isConfirmingReset = false

    var body: some View {
        List {
            Section {
                Picker("처음 보여줄 화면", selection: $showsWeek) {
                    Text("하루").tag(false)
                    Text("일주일").tag(true)
                }
            } footer: {
                Text("시간표 탭을 열 때 처음 보이는 보기예요. 시간표 화면에서 바꾸면 여기에도 반영돼요.")
            }

            Section {
                LabeledContent("직접 고친 교시", value: "\(app.timetableEdits.count)개")
                Button("직접 고친 내용 모두 지우기", role: .destructive) { isConfirmingReset = true }
                    .disabled(app.timetableEdits.isEmpty)
            } footer: {
                Text("과목 · 교실 · 메모 · 색 · 수업 시간을 직접 고친 내용을 지우고 학교가 나이스에 등록한 시간표로 돌아가요.")
            }

            Section {
                NavigationLink("수업 시간 (교시별 기본 시각)") { PeriodSettingsView() }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.sdGrouped)
        .navigationTitle("시간표 설정")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("직접 고친 시간표를 모두 지울까요?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("모두 지우기", role: .destructive) { app.resetTimetableEdits() }
            Button("취소", role: .cancel) {}
        }
    }
}
