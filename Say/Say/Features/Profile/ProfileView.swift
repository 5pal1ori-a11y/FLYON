import SwiftUI

// 프로필: 학습 통계, 주간 기록, 리그, 배지, 목표와 알림 설정.
// 계정이 없으므로 계정 설정 대신 "기기에만 저장" 안내와 데이터 초기화를 둔다.

struct ProfileView: View {
    @EnvironmentObject private var store: AppStore
    @State private var editingName = false
    @State private var nameDraft = ""
    @State private var showReset = false
    @State private var showLegal = false
    @State private var reminderDenied = false
    @State private var month = Date()
    @State private var showLeague = false
    @State private var showAccount = false
    @State private var showDeleteAccount = false
    @State private var accountBusy = false

    private let dayLabels = ["월", "화", "수", "목", "금", "토", "일"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                profileHeader
                statsGrid
                weekSection
                calendarSection
                leagueSection
                badgeSection
                goalSection
                reminderSection
                accountSection
                infoSection
            }
            .pagePadding()
            .padding(.top, Space.s)
            .padding(.bottom, Space.xxl)
        }
        .background(SayColor.background)
        .statusBarCover()
        .sheet(isPresented: $editingName) {
            ProfileEditSheet(name: nameDraft)
                .environmentObject(store)
                .presentationDetents([.height(360)])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("모든 학습 기록을 지울까요?", isPresented: $showReset, titleVisibility: .visible) {
            Button("모두 지우기", role: .destructive) {
                Reminder.cancel()
                store.resetAll()
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("이 기기의 XP, 연속 학습, 저장한 단어가 모두 사라지고 로그아웃돼요. 서버에 백업한 기록은 '계정 삭제'로 지울 수 있어요.")
        }
        .sheet(isPresented: $showLegal) {
            LegalView()
        }
        .sheet(isPresented: $showLeague) {
            LeagueView().environmentObject(store)
        }
        .sheet(isPresented: $showAccount) {
            AccountSheet().environmentObject(store)
        }
        .confirmationDialog("계정을 삭제할까요?", isPresented: $showDeleteAccount, titleVisibility: .visible) {
            Button("계정 삭제", role: .destructive) {
                accountBusy = true
                Task {
                    let ok = await store.deleteAccount()
                    await MainActor.run {
                        accountBusy = false
                        store.accountNotice = ok ? "계정과 서버 기록을 모두 지웠어요." : "계정을 삭제하지 못했어요. 잠시 후 다시 시도해 주세요."
                    }
                }
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("서버의 계정, 기록 백업, 리그 기록이 모두 지워지고 되돌릴 수 없어요. 이 기기의 학습 기록은 남아요.")
        }
        .onAppear {
            if DebugShot.screen == "league" { showLeague = true }
            if DebugShot.screen == "account" { showAccount = true }
        }
    }

    // MARK: - 프로필

    private var profileHeader: some View {
        HStack(spacing: Space.l) {
            Text(String(store.data.nickname.prefix(1)).uppercased())
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 68, height: 68)
                .background(store.avatarColor)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(store.data.nickname)
                    .font(SayFont.title)
                    .foregroundStyle(SayColor.text)
                Text("Level \(store.currentLevel) · \(Course.shared.level(store.currentLevel)?.name ?? "")")
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.sub)
            }
            Spacer()
            CircleIconButton(icon: "pencil", size: 40) {
                nameDraft = store.data.nickname
                editingName = true
            }
            .accessibilityLabel("프로필 수정")
        }
    }

    private var statsGrid: some View {
        let columns = [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible(), spacing: Space.m), GridItem(.flexible(), spacing: Space.m)]
        return LazyVGrid(columns: columns, spacing: Space.m) {
            stat("bolt.fill", "\(store.data.totalXP)", "누적 XP", SayColor.primary)
            stat("flame.fill", "\(store.streak)일", "연속 학습", SayColor.warning)
            stat("clock.fill", "\(store.studyMinutes)분", "학습 시간", SayColor.sub)
            stat("checkmark.seal.fill", "\(store.completedLessonCount)", "완료 레슨", SayColor.success)
            stat("bubble.left.and.bubble.right.fill", "\(store.data.talkCount)회", "AI 회화", SayColor.primary)
            stat("character.book.closed.fill", "\(store.data.learnedWords.count)", "배운 단어", SayColor.sub)
        }
    }

    private func stat(_ icon: String, _ value: String, _ label: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(SayColor.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(SayFont.small)
                .foregroundStyle(SayColor.sub)
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SayColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
    }

    // MARK: - 주간 기록

    private var weekSection: some View {
        let dates = store.weekDates
        let values = dates.map { store.xp(on: $0) }
        let top = max(store.goalXP, values.max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "이번 주 학습", trailing: "\(store.weeklyXP) XP")
            HStack(alignment: .bottom, spacing: Space.s) {
                ForEach(Array(dates.enumerated()), id: \.offset) { index, date in
                    let value = values[index]
                    let isToday = store.key(date) == store.todayKey
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(value > 0 ? SayColor.primary : SayColor.light)
                            .frame(height: max(6, 80 * CGFloat(value) / CGFloat(top)))
                        Text(index < dayLabels.count ? dayLabels[index] : "")
                            .font(.system(size: 12, weight: isToday ? .bold : .medium))
                            .foregroundStyle(isToday ? SayColor.primary : SayColor.sub)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(index < dayLabels.count ? dayLabels[index] : "")요일 \(value) XP")
                }
            }
            .frame(height: 108, alignment: .bottom)
        }
    }

    // MARK: - 리그

    private var leagueSection: some View {
        let league = store.league
        let next = store.nextLeague
        return VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "주간 리그")
            HStack(spacing: Space.l) {
                Image(systemName: league.icon)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(SayColor.primary)
                    .frame(width: 56, height: 56)
                    .background(SayColor.light)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    Text(league.name)
                        .font(SayFont.heading)
                        .foregroundStyle(SayColor.text)
                    if let next {
                        SayProgressBar(value: Double(store.weeklyXP - league.minXP) / Double(max(1, next.minXP - league.minXP)), height: 8)
                        Text("\(next.name)까지 \(next.minXP - store.weeklyXP) XP")
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.sub)
                    } else {
                        Text("가장 높은 등급이에요")
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.sub)
                    }
                }
            }
            Button(store.isLoggedIn ? "리그 순위 보기" : "계정 만들고 순위 겨루기") {
                showLeague = true
            }
            .buttonStyle(SecondaryButtonStyle())
            Text("이번 주에 모은 XP로 등급과 순위가 정해지고 매주 월요일에 다시 시작해요.")
                .font(SayFont.small)
                .foregroundStyle(SayColor.sub)
                .lineSpacing(3)
        }
    }

    // MARK: - 배지

    private var badgeSection: some View {
        let items = store.achievements
        return VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "배지", trailing: "\(items.filter { $0.earned != nil }.count)/\(items.count)")
            ForEach(items) { item in
                let earned = item.earned != nil
                HStack(spacing: Space.m) {
                    Image(systemName: item.icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(earned ? Color.white : SayColor.locked)
                        .frame(width: 46, height: 46)
                        .background(earned ? SayColor.primary : SayColor.surface)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(SayFont.bodyBold)
                            .foregroundStyle(SayColor.text)
                        Text(item.detail)
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.sub)
                        if !earned {
                            SayProgressBar(value: item.progress, height: 6)
                        }
                    }
                    Spacer(minLength: Space.s)
                    Text(earned ? "획득" : "\(item.current)/\(item.target)")
                        .font(SayFont.small)
                        .foregroundStyle(earned ? SayColor.success : SayColor.sub)
                }
            }
        }
    }

    // MARK: - 학습 목표

    private var goalSection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "하루 학습 목표", trailing: "\(store.goalXP) XP")
            HStack(spacing: Space.s) {
                ForEach([5, 10, 15, 20], id: \.self) { minutes in
                    let on = store.data.dailyMinutes == minutes
                    Button {
                        store.data.dailyMinutes = minutes
                        store.save()
                    } label: {
                        Text("\(minutes)분")
                            .font(SayFont.bodyBold)
                            .foregroundStyle(on ? Color.white : SayColor.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(on ? SayColor.primary : SayColor.surface)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }

    // MARK: - 알림

    private var reminderSection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "학습 알림")
            Toggle(isOn: Binding(
                get: { store.data.reminderOn },
                set: { setReminder($0) }
            )) {
                Text("매일 알림 받기")
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.text)
            }
            .tint(SayColor.primary)
            if store.data.reminderOn {
                DatePicker(
                    "알림 시간",
                    selection: Binding(
                        get: { reminderDate },
                        set: { setReminderTime($0) }
                    ),
                    displayedComponents: .hourAndMinute
                )
                .font(SayFont.bodyBold)
                .foregroundStyle(SayColor.text)
            }
            Toggle(isOn: Binding(
                get: { store.data.streakReminderOn == true },
                set: { setStreakReminder($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("연속 학습 지키기 알림")
                        .font(SayFont.bodyBold)
                        .foregroundStyle(SayColor.text)
                    Text("그날 학습을 안 했을 때만 밤 9시에 알려 드려요.")
                        .font(SayFont.small)
                        .foregroundStyle(SayColor.sub)
                }
            }
            .tint(SayColor.primary)
            if reminderDenied {
                Text("알림 권한이 꺼져 있어요. 설정 앱에서 SAY! 알림을 허용해 주세요.")
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.danger)
            }
        }
    }

    private var reminderDate: Date {
        var components = DateComponents()
        components.hour = store.data.reminderHour
        components.minute = store.data.reminderMinute
        return Calendar.current.date(from: components) ?? Date()
    }

    private func setReminder(_ on: Bool) {
        if !on {
            store.data.reminderOn = false
            store.save()
            Reminder.cancel()
            return
        }
        Task {
            let granted = await Reminder.requestPermission()
            await MainActor.run {
                reminderDenied = !granted
                store.data.reminderOn = granted
                store.save()
                if granted {
                    Reminder.schedule(hour: store.data.reminderHour, minute: store.data.reminderMinute)
                }
            }
        }
    }

    private func setStreakReminder(_ on: Bool) {
        if !on {
            store.data.streakReminderOn = false
            store.save()
            Reminder.cancelStreak()
            return
        }
        Task {
            let granted = await Reminder.requestPermission()
            await MainActor.run {
                reminderDenied = !granted
                store.data.streakReminderOn = granted
                store.save()
                store.refreshStreakReminder()
            }
        }
    }

    // MARK: - 학습 달력

    private var calendarSection: some View {
        let calendar: Calendar = {
            var value = Calendar.current
            value.firstWeekday = 2
            return value
        }()
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month
        let dayCount = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let leading = (calendar.component(.weekday, from: start) + 5) % 7
        let stats = store.monthStats(start)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        let isThisMonth = calendar.isDate(start, equalTo: Date(), toGranularity: .month)
        return VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Text("학습 달력")
                    .font(SayFont.heading)
                    .foregroundStyle(SayColor.text)
                Spacer()
                CircleIconButton(icon: "chevron.left", size: 32) {
                    month = calendar.date(byAdding: .month, value: -1, to: start) ?? month
                }
                .accessibilityLabel("이전 달")
                Text("\(String(calendar.component(.year, from: start)))년 \(calendar.component(.month, from: start))월")
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.text)
                    .monospacedDigit()
                CircleIconButton(icon: "chevron.right", size: 32) {
                    month = calendar.date(byAdding: .month, value: 1, to: start) ?? month
                }
                .disabled(isThisMonth)
                .opacity(isThisMonth ? 0.4 : 1)
                .accessibilityLabel("다음 달")
            }
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(dayLabels, id: \.self) { label in
                    Text(label)
                        .font(SayFont.small)
                        .foregroundStyle(SayColor.sub)
                }
                ForEach(0..<(leading + dayCount), id: \.self) { cell in
                    if cell < leading {
                        Color.clear.frame(height: 36)
                    } else {
                        let day = cell - leading + 1
                        let date = calendar.date(byAdding: .day, value: day - 1, to: start) ?? start
                        let xp = store.xp(on: date)
                        let reached = xp >= store.goalXP
                        let isToday = store.key(date) == store.todayKey
                        Text("\(day)")
                            .font(.system(size: 14, weight: isToday ? .bold : .medium))
                            .foregroundStyle(reached ? Color.white : xp > 0 ? SayColor.primary : SayColor.sub)
                            .frame(width: 36, height: 36)
                            .background(reached ? SayColor.primary : xp > 0 ? SayColor.light : Color.clear)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(isToday ? SayColor.primary : Color.clear, lineWidth: 1.5))
                            .accessibilityLabel("\(day)일 \(xp) XP")
                    }
                }
            }
            HStack(spacing: Space.s) {
                StatPill(icon: "calendar", text: "학습 \(stats.days)일")
                StatPill(icon: "bolt.fill", text: "\(stats.xp) XP")
                Spacer()
                legend(SayColor.primary, "목표 달성")
                legend(SayColor.light, "학습")
            }
        }
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(label)
                .font(SayFont.small)
                .foregroundStyle(SayColor.sub)
        }
    }

    private func setReminderTime(_ date: Date) {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        store.data.reminderHour = parts.hour ?? 19
        store.data.reminderMinute = parts.minute ?? 0
        store.save()
        Reminder.schedule(hour: store.data.reminderHour, minute: store.data.reminderMinute)
    }

    // MARK: - 계정

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "계정")
            if store.isLoggedIn {
                HStack(spacing: Space.m) {
                    Image(systemName: "checkmark.icloud.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(SayColor.success)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple 계정으로 로그인됨")
                            .font(SayFont.bodyBold)
                            .foregroundStyle(SayColor.text)
                        if let synced = store.data.syncedAt {
                            Text("마지막 동기화 \(synced.formatted(.dateTime.month().day().hour().minute()))")
                                .font(SayFont.small)
                                .foregroundStyle(SayColor.sub)
                        } else {
                            Text("아직 동기화하지 않았어요")
                                .font(SayFont.small)
                                .foregroundStyle(SayColor.sub)
                        }
                    }
                    Spacer()
                    if accountBusy { ProgressView() }
                }
                HStack(spacing: Space.s) {
                    Button("지금 동기화") {
                        accountBusy = true
                        Task {
                            let ok = await store.syncNow()
                            await MainActor.run {
                                accountBusy = false
                                if !ok, store.accountNotice.isEmpty { store.accountNotice = "동기화하지 못했어요. 인터넷 연결을 확인해 주세요." }
                            }
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Button("로그아웃") {
                        accountBusy = true
                        Task {
                            await store.signOut()
                            await MainActor.run { accountBusy = false }
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .disabled(accountBusy)
                Button("계정 삭제") { showDeleteAccount = true }
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.danger)
                    .disabled(accountBusy)
                Text("다른 기기에서 같은 Apple 계정으로 로그인하면 기록을 이어 받아요. 한 번에 한 기기만 로그인 상태로 유지돼요.")
                    .font(SayFont.small)
                    .foregroundStyle(SayColor.sub)
                    .lineSpacing(3)
            } else {
                Text("지금은 기록이 이 기기에만 저장돼요. 계정을 만들면 기록을 보관하고 다른 기기에서 이어 할 수 있어요.")
                    .font(SayFont.body)
                    .foregroundStyle(SayColor.sub)
                    .fixedSize(horizontal: false, vertical: true)
                Button("계정 만들기 · 로그인") { showAccount = true }
                    .buttonStyle(SecondaryButtonStyle())
            }
            if !store.accountNotice.isEmpty {
                Text(store.accountNotice)
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 정보

    private var infoSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle(title: "정보")
                .padding(.bottom, Space.s)
            infoRow("lock.shield.fill", "개인정보와 데이터 안내") { showLegal = true }
            Divider().overlay(SayColor.line)
            infoRow("trash.fill", "이 기기의 학습 기록 모두 지우기", tint: SayColor.danger) { showReset = true }
            Text("SAY! \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") ")
                .font(SayFont.small)
                .foregroundStyle(SayColor.sub)
                .padding(.top, Space.l)
        }
    }

    private func infoRow(_ icon: String, _ title: String, tint: Color = SayColor.text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24)
                Text(title)
                    .font(SayFont.bodyBold)
                    .foregroundStyle(tint)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SayColor.locked)
            }
            .frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// 프로필 수정: 닉네임과 프로필 색
private struct ProfileEditSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State var name: String
    @State private var color = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Text("프로필 수정")
                .font(SayFont.title)
                .foregroundStyle(SayColor.text)
            TextField("닉네임 (12자까지)", text: $name)
                .font(SayFont.bodyBold)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, Space.l)
                .frame(height: 52)
                .background(SayColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            HStack(spacing: Space.m) {
                ForEach(AppStore.avatarColors.indices, id: \.self) { i in
                    Button {
                        color = i
                    } label: {
                        Circle()
                            .fill(AppStore.avatarColors[i])
                            .frame(width: 40, height: 40)
                            .overlay(
                                Image(systemName: "checkmark")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Color.white)
                                    .opacity(color == i ? 1 : 0)
                            )
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("프로필 색 \(i + 1)")
                }
            }
            Spacer(minLength: 0)
            Button("저장") {
                let trimmed = name.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { store.data.nickname = String(trimmed.prefix(12)) }
                store.data.avatar = color
                store.save()
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(Space.page)
        .padding(.top, Space.l)
        .onAppear { color = store.data.avatar ?? 0 }
    }
}

/// 개인정보와 데이터 안내 (앱 안 문안. 출시 전 웹에도 공개해야 한다: docs/LEGAL.md)
struct LegalView: View {
    @Environment(\.dismiss) private var dismiss

    private let sections: [(String, String)] = [
        ("저장하는 정보", "닉네임, 학습 진행 상황, XP, 저장한 단어, 회화 교정 기록을 이 기기 안에 저장해요. 계정을 만들지 않으면 서버에는 어떤 학습 기록도 저장하지 않아요."),
        ("계정을 만들면", "Apple로 로그인해 계정을 만들면 닉네임, 프로필 색, XP, 학습 기록 백업이 서버(Cloudflare)에 저장돼요. Apple 계정을 구분하는 값은 알아볼 수 없게 바꿔서(해시) 저장하고, 이메일과 이름은 받지 않아요. AI 회화에서 말한 문장은 백업에 넣지 않아요. 만 14세 이상만 계정을 만들 수 있어요."),
        ("리그 순위", "계정이 있으면 닉네임, 프로필 색, 이번 주 XP가 리그 순위에서 다른 사용자에게 보여요. 부적절한 닉네임은 순위 화면에서 신고할 수 있고, 신고가 쌓이면 가려져요."),
        ("AI 회화", "AI 회화에서 말하거나 입력한 문장은 글자로 바뀌어 AI 서버(Cloudflare Workers AI)로 전송되고, 답을 만드는 데만 쓰여요. 운영자는 대화 내용을 저장하지 않아요. 이름, 학교, 연락처, 주소 같은 개인정보는 말하지 말아 주세요."),
        ("음성 인식", "음성은 Apple의 음성 인식 기능으로 글자로 바뀌어요. 기기가 지원하면 기기 안에서만 처리하고, 지원하지 않으면 Apple 서버에서 처리될 수 있어요. 녹음 파일은 저장하지 않아요."),
        ("AI 답변의 한계", "AI의 답, 번역, 문장 교정은 틀릴 수 있어요. 학습 참고용으로 활용해 주세요."),
        ("알림", "학습 알림은 기기 안에서만 예약하는 로컬 알림이에요. 기본은 꺼져 있고, 광고성 알림은 보내지 않아요."),
        ("기록 삭제", "프로필의 '이 기기의 학습 기록 모두 지우기'로 기기의 기록을, '계정 삭제'로 서버의 계정·백업·리그 기록을 지울 수 있어요. 계정을 삭제하면 서버 기록은 바로 지워져요."),
        ("광고와 추적", "광고와 분석 도구를 쓰지 않고, 사용자를 추적하지 않아요."),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    ForEach(sections, id: \.0) { section in
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text(section.0)
                                .font(SayFont.heading)
                                .foregroundStyle(SayColor.text)
                            Text(section.1)
                                .font(SayFont.body)
                                .foregroundStyle(SayColor.sub)
                                .lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let email = Bundle.main.object(forInfoDictionaryKey: "SupportEmail") as? String, !email.isEmpty {
                        Text("문의: \(email)")
                            .font(SayFont.caption)
                            .foregroundStyle(SayColor.sub)
                    }
                }
                .pagePadding()
                .padding(.vertical, Space.xl)
            }
            .navigationTitle("개인정보와 데이터 안내")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { dismiss() }
                }
            }
        }
    }
}
