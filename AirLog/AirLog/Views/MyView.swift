import SwiftUI

/// 마이: 내 정보, 내 항공편, 인증키, 안내
struct MyView: View {
    @Environment(FlightStore.self) private var store
    @State private var ticket: Flight?
    @State private var confirmClear = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenTitle(title: "마이", subtitle: "내 정보와 등록한 항공편")
                    profile(nickname: $store.nickname)
                    stats
                    flights
                    keySection(userKey: $store.userKey)
                    about
                }
                .padding(16)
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

    private func profile(nickname: Binding<String>) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Palette.amber)
                Image("LogoMark")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Palette.board)
                    .padding(14)
            }
            .frame(width: 60, height: 60)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                TextField("닉네임을 입력하세요", text: nickname)
                    .font(.app(20, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .submitLabel(.done)
                Text("이 기기에만 저장돼요")
                    .font(.app(12))
                    .foregroundStyle(Palette.faint)
            }
        }
        .card()
    }

    private var stats: some View {
        HStack(spacing: 12) {
            stat("\(store.saved.count)", "등록한 항공편", "bookmark.fill")
            stat("\(Set(store.saved.map(\.airportCode).filter { !$0.isEmpty }).count)", "오간 공항", "mappin.and.ellipse")
            stat("\(Set(store.saved.map(\.airline).filter { !$0.isEmpty }).count)", "이용 항공사", "airplane")
        }
    }

    private func stat(_ value: String, _ title: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.amber)
            Text(value)
                .font(.board(26))
                .foregroundStyle(Palette.ink)
            Text(title)
                .font(.app(12))
                .foregroundStyle(Palette.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    private var flights: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("내 항공편")
                    .font(.app(17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if !store.saved.isEmpty {
                    Button("모두 지우기") { confirmClear = true }
                        .font(.app(13, weight: .medium))
                        .foregroundStyle(Palette.sub)
                }
            }
            if store.saved.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "ticket")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(Palette.faint)
                    Text("아직 등록한 항공편이 없어요.\n홈에서 검색하거나 항공편 등록 탭에서 탑승권을 찍어 보세요.")
                        .font(.app(13))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Palette.sub)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .card()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(store.saved.enumerated()), id: \.element.id) { index, flight in
                        HStack(spacing: 0) {
                            Button { ticket = flight } label: {
                                savedRow(flight)
                            }
                            .buttonStyle(.plain)
                            Button { store.remove(flight) } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Palette.faint)
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("\(flight.flightId) 지우기")
                        }
                        if index < store.saved.count - 1 {
                            Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.leading, 16)
                        }
                    }
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                )
            }
        }
    }

    private func savedRow(_ flight: Flight) -> some View {
        HStack(spacing: 12) {
            Image(systemName: flight.direction.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.amber)
                .frame(width: 34, height: 34)
                .background(Palette.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(flight.flightId).font(.board(15)).foregroundStyle(Palette.ink)
                    if flight.isSample { PreviewBadge() }
                }
                Text(flight.direction == .departure
                     ? "인천 → \(flight.airportName)"
                     : "\(flight.airportName) → 인천")
                    .font(.app(13))
                    .foregroundStyle(Palette.sub)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(flight.displayTime).font(.board(14)).foregroundStyle(Palette.amber)
                Text(flight.dateText).font(.app(11)).foregroundStyle(Palette.faint)
            }
        }
        .padding(.leading, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func keySection(userKey: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("인증키")
                    .font(.app(17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Label(store.hasKey ? (store.isPreview ? "확인 필요" : "연결됨") : "없음",
                      systemImage: store.hasKey && !store.isPreview ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .font(.app(12, weight: .bold))
                    .foregroundStyle(store.hasKey && !store.isPreview ? Palette.good : Palette.warn)
            }
            SecureField("공공데이터포털 일반 인증키", text: userKey)
                .font(.board(13, weight: .medium))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .frame(height: 46)
                .background(Palette.board, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onSubmit { Task { await store.refreshBoard() } }
            Text("공공데이터포털에서 \"인천국제공항공사_여객편 운항현황(다국어)\" 활용 신청 후 받은 본인 키를 넣어요. 키는 이 기기에만 저장돼요.")
                .font(.app(12))
                .foregroundStyle(Palette.sub)
            if let url = URL(string: "https://www.data.go.kr") {
                Link("data.go.kr에서 발급받기", destination: url)
                    .font(.app(13, weight: .semibold))
            }
        }
        .card()
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("안내")
                .font(.app(17, weight: .bold))
                .foregroundStyle(Palette.ink)
            Group {
                Text("· 자료 출처: 공공데이터포털 · 인천국제공항공사 여객편 운항현황")
                Text("· AIRLOG는 인천국제공항공사나 항공사와 관계없는 비공식 앱이에요.")
                Text("· 운항 정보는 실제와 다를 수 있어요. 탑승 전에는 공항 전광판과 항공사 안내를 확인하세요.")
                Text("· 닉네임, 내 항공편, 인증키는 이 기기에만 저장하고 서버로 보내지 않아요.")
            }
            .font(.app(12))
            .foregroundStyle(Palette.sub)
            Text("버전 \(version)")
                .font(.app(12))
                .foregroundStyle(Palette.faint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
