import SwiftUI

/// 마이: 내 항공 기록(프로필·통계·내 항공편)과 맨 아래 설정
struct MyView: View {
    @Environment(FlightStore.self) private var store
    @State private var ticket: Flight?
    @State private var confirmClear = false
    @FocusState private var editingName: Bool

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    VStack(alignment: .leading, spacing: Space.l) {
                        profile(nickname: $store.nickname)
                        stats
                    }
                    flights
                    keySection(userKey: $store.userKey)
                    about
                }
                .padding(.horizontal, Space.screen)
                .padding(.top, Space.m)
                .padding(.bottom, Space.l)
            }
            .background(Palette.background)
            .scrollDismissesKeyboard(.interactively)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $ticket) { TicketSheet(flight: $0) }
            .confirmationDialog("내 항공편을 모두 지울까요?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("모두 지우기", role: .destructive) { store.removeAll() }
                Button("취소", role: .cancel) {}
            }
        }
    }

    // MARK: 프로필

    private func profile(nickname: Binding<String>) -> some View {
        HStack(spacing: Space.m) {
            Image("LogoMark")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Palette.ink)
                .padding(14)
                .frame(width: 56, height: 56)
                .background(Palette.raised, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                TextField("", text: nickname, prompt: Text("닉네임").foregroundStyle(Palette.faint))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .submitLabel(.done)
                    .focused($editingName)
                    .accessibilityLabel("닉네임")
                Text("나의 항공 기록")
                    .font(.note)
                    .foregroundStyle(Palette.sub)
            }

            Button { editingName = true } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.sub)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("닉네임 고치기")
        }
    }

    // MARK: 통계

    private var stats: some View {
        HStack(spacing: 0) {
            stat(store.saved.count, "항공편")
            divider
            stat(Set(store.saved.map(\.airportCode).filter { !$0.isEmpty }).count, "공항")
            divider
            stat(Set(store.saved.map(\.airline).filter { !$0.isEmpty }).count, "항공사")
        }
        .padding(.vertical, 20)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(width: 1, height: 36)
    }

    private func stat(_ value: Int, _ title: String) -> some View {
        VStack(spacing: 4) {
            Text("\(value)")
                .font(.system(size: 30, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
                .contentTransition(.numericText())
            Text(title)
                .font(.note)
                .foregroundStyle(Palette.sub)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: 내 항공편

    private var flights: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader(title: "내 항공편") {
                if !store.saved.isEmpty {
                    Button("모두 지우기") { confirmClear = true }
                        .font(.note)
                        .foregroundStyle(Palette.sub)
                        .buttonStyle(PressStyle())
                }
            }
            if store.saved.isEmpty {
                EmptyState(
                    icon: "ticket",
                    title: "아직 등록한 항공편이 없어요",
                    message: "홈에서 검색하거나 항공편 등록 탭에서\n탑승권을 찍어 보세요."
                )
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.saved.enumerated()), id: \.element.id) { index, flight in
                        Button { ticket = flight } label: {
                            savedRow(flight)
                        }
                        .buttonStyle(PressStyle())
                        .contextMenu {
                            Button(role: .destructive) {
                                withAnimation { store.remove(flight) }
                            } label: {
                                Label("내 항공편에서 빼기", systemImage: "trash")
                            }
                        }
                        if index < store.saved.count - 1 {
                            Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, Space.m)
                        }
                    }
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                Text("길게 누르면 뺄 수 있어요.")
                    .font(.note)
                    .foregroundStyle(Palette.faint)
            }
        }
    }

    private func savedRow(_ flight: Flight) -> some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: Space.s) {
                    Text(flight.direction == .departure ? flight.airport : code(flight))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.faint)
                    Text(flight.direction == .departure ? code(flight) : flight.airport)
                }
                .font(.code(17))
                .foregroundStyle(Palette.ink)
                HStack(spacing: 6) {
                    Text(flight.flightId)
                        .font(.code(13, weight: .medium))
                        .foregroundStyle(Palette.ink.opacity(0.8))
                    Text(flight.airportName)
                        .font(.note)
                        .foregroundStyle(Palette.sub)
                        .lineLimit(1)
                    if flight.isSample { PreviewBadge() }
                }
            }
            Spacer(minLength: Space.s)
            VStack(alignment: .trailing, spacing: 4) {
                Text(flight.dateText)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.ink)
                Text(flight.displayTime)
                    .font(.code(13, weight: .regular))
                    .foregroundStyle(Palette.sub)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.faint)
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("탑승권 보기")
    }

    private func code(_ flight: Flight) -> String {
        flight.airportCode.isEmpty ? "–" : flight.airportCode
    }

    // MARK: 설정

    private func keySection(userKey: Binding<String>) -> some View {
        let connected = store.hasKey && !store.isPreview
        return VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader(title: "인증키") {
                HStack(spacing: 6) {
                    Circle().fill(connected ? Palette.good : Palette.warn).frame(width: 6, height: 6)
                    Text(connected ? "연결됨" : (store.hasKey ? "확인 필요" : "없음"))
                        .font(.noteStrong)
                        .foregroundStyle(connected ? Palette.good : Palette.warn)
                }
            }
            SecureField("", text: userKey, prompt: Text("공공데이터포털 일반 인증키").foregroundStyle(Palette.faint))
                .font(.code(15, weight: .regular))
                .foregroundStyle(Palette.ink)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, Space.m)
                .frame(height: 54)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.control + 2, style: .continuous))
                .onSubmit { Task { await store.refreshBoard() } }
            Text("공공데이터포털에서 인천국제공항공사 \"여객편 주간 운항 현황\"과 한국공항공사 \"항공기 운항정보\"·\"운항 스케줄\"을 활용 신청하고 받은 본인 키를 넣어요. 키는 이 기기에만 저장돼요.")
                .font(.note)
                .foregroundStyle(Palette.sub)
                .lineSpacing(2)
            if let url = URL(string: "https://www.data.go.kr") {
                Link(destination: url) {
                    HStack(spacing: 4) {
                        Text("data.go.kr에서 발급받기")
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .font(.noteStrong)
                    .foregroundStyle(Palette.ink)
                }
            }
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("안내")
                .padding(.bottom, Space.xs)
            Group {
                Text("자료 출처: 공공데이터포털 · 인천국제공항공사, 한국공항공사 운항 정보")
                Text("AIRLOG는 인천국제공항공사·한국공항공사·항공사와 관계없는 비공식 앱이에요.")
                Text("운항 정보는 실제와 다를 수 있어요. 탑승 전에는 공항 전광판과 항공사 안내를 확인하세요.")
                Text("닉네임, 내 항공편, 인증키는 이 기기에만 저장하고 서버로 보내지 않아요.")
            }
            .font(.note)
            .foregroundStyle(Palette.sub)
            .lineSpacing(2)
            Text("버전 \(version)")
                .font(.note)
                .foregroundStyle(Palette.faint)
                .padding(.top, Space.xs)
        }
    }
}
