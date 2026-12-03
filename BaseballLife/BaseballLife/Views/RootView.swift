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
            item(.locker, "락커룸", "tshirt")
            item(.scout, "스카우트", "binoculars")
            homeButton
            item(.coach, "코치", "person.2")
            item(.hall, "전당", "trophy")
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.bgBottom.opacity(0.55)))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 1))
                .shadow(color: .black.opacity(0.5), radius: 18, y: 8)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private func item(_ tab: AppTab, _ title: String, _ icon: String) -> some View {
        let selected = store.tab == tab
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { store.tab = tab }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: selected ? icon + ".fill" : icon)
                    .font(.system(size: 18, weight: .medium))
                    .frame(height: 22)
                Text(title).font(.system(size: 10, weight: selected ? .semibold : .regular))
            }
            .foregroundStyle(selected ? Color.white : Color.white.opacity(0.42))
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
            withAnimation(.easeOut(duration: 0.2)) { store.tab = .home }
        } label: {
            ZStack {
                HomePlate()
                    .fill(selected ? Theme.gold : Color.white.opacity(0.92))
                Image(systemName: "house.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .offset(y: -7)
            }
            .frame(width: 60, height: 62)
            .shadow(color: (selected ? Theme.gold : Color.black).opacity(0.35), radius: 10, y: 4)
            .offset(y: -14)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("홈")
    }
}
