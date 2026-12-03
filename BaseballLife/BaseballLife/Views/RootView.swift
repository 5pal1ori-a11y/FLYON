import SwiftUI

struct RootView: View {
    @Environment(GameStore.self) private var store

    var body: some View {
        @Bindable var store = store
        ZStack(alignment: .bottom) {
            Theme.background

            Group {
                switch store.tab {
                case .locker: LockerRoomView()
                case .scout: ScoutView()
                case .home: HomeView()
                case .coach: CoachView()
                case .hall: HallView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            TabBar()
        }
        .foregroundStyle(.white)
        .fullScreenCover(item: $store.activeCareer) { ref in
            CareerView(playerID: ref.id)
                .environment(store)
                .preferredColorScheme(.dark)
        }
    }
}

private struct TabBar: View {
    @Environment(GameStore.self) private var store

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            item(.locker, "락커룸", "tshirt.fill")
            item(.scout, "스카우트", "binoculars.fill")
            homeButton
            item(.coach, "코치", "person.crop.rectangle.stack.fill")
            item(.hall, "전당", "trophy.fill")
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(red: 0.05, green: 0.09, blue: 0.16).opacity(0.96))
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
                .shadow(color: .black.opacity(0.45), radius: 16, y: 6)
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
    }

    private func item(_ tab: AppTab, _ title: String, _ icon: String) -> some View {
        let selected = store.tab == tab
        return Button {
            withAnimation(.spring(response: 0.3)) { store.tab = tab }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .scaleEffect(selected ? 1.12 : 1)
                Text(title).font(Theme.body(10, .bold))
            }
            .foregroundStyle(selected ? Theme.gold : Color.white.opacity(0.5))
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 정중앙의 홈 베이스 모양 버튼
    private var homeButton: some View {
        let selected = store.tab == .home
        return Button {
            withAnimation(.spring(response: 0.3)) { store.tab = .home }
        } label: {
            ZStack {
                HomePlate()
                    .fill(LinearGradient(colors: selected ? [Color.white, Theme.gold] : [Color.white.opacity(0.9), Color.white.opacity(0.6)],
                                         startPoint: .top, endPoint: .bottom))
                HomePlate()
                    .stroke(Color.black.opacity(0.25), lineWidth: 2)
                VStack(spacing: 0) {
                    Image(systemName: "house.fill").font(.system(size: 17, weight: .bold))
                    Text("홈").font(Theme.body(10, .heavy))
                }
                .foregroundStyle(Color.black.opacity(0.8))
                .offset(y: -6)
            }
            .frame(width: 66, height: 66)
            .shadow(color: (selected ? Theme.gold : Color.white).opacity(0.45), radius: selected ? 12 : 4)
            .offset(y: -16)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("홈")
    }
}
