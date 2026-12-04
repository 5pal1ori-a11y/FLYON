import MapKit
import SwiftUI

/// 장소 검색. 입력이 없으면 즐겨찾기와 최근 검색을 보여 준다.
struct SearchSheet: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var location: LocationManager
    @Environment(\.dismiss) private var dismiss
    @StateObject private var completer = SearchCompleter()

    let onSelect: (Place) -> Void

    @State private var query = ""
    @State private var resolving = false
    @State private var notFound = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    savedSections
                } else {
                    resultSection
                }
            }
            .listStyle(.plain)
            .overlay {
                if resolving { ProgressView() }
            }
            .navigationTitle("검색")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "장소, 주소 검색")
            .onChange(of: query) { _, value in
                notFound = false
                completer.update(query: value, region: location.searchRegion)
            }
            .onSubmit(of: .search) { submit() }
        }
    }

    @ViewBuilder
    private var savedSections: some View {
        if store.favorites.isEmpty && store.recents.isEmpty {
            MessageState(
                icon: "magnifyingglass",
                title: "어디로 갈까요?",
                detail: "장소 이름이나 주소를 입력해 주세요. 즐겨찾기와 최근 검색이 여기에 모여요."
            )
            .listRowSeparator(.hidden)
        }
        if !store.favorites.isEmpty {
            Section("즐겨찾기") {
                ForEach(store.favorites) { place in
                    Button { pick(place) } label: {
                        PlaceRow(icon: "star.fill", title: place.name, subtitle: place.address)
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { store.removeFavorites(at: $0) }
            }
        }
        if !store.recents.isEmpty {
            Section {
                ForEach(store.recents) { place in
                    Button { pick(place) } label: {
                        PlaceRow(icon: "clock", title: place.name, subtitle: place.address)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                HStack {
                    Text("최근 검색")
                    Spacer()
                    Button("모두 지우기") { store.clearRecents() }
                        .font(.caption)
                }
            }
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        if notFound {
            MessageState(icon: "mappin.slash", title: "장소를 찾지 못했어요", detail: "다른 이름이나 주소로 검색해 보세요.")
                .listRowSeparator(.hidden)
        } else if completer.failed {
            MessageState(icon: "wifi.slash", title: "검색 결과를 받지 못했어요", detail: "네트워크 연결을 확인해 주세요.")
                .listRowSeparator(.hidden)
        } else {
            ForEach(Array(completer.results.enumerated()), id: \.offset) { _, completion in
                Button {
                    resolve(completion)
                } label: {
                    PlaceRow(icon: "mappin.circle", title: completion.title, subtitle: completion.subtitle)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func pick(_ place: Place) {
        onSelect(place)
        dismiss()
    }

    private func resolve(_ completion: MKLocalSearchCompletion) {
        guard !resolving else { return }
        resolving = true
        Task {
            let place = await PlaceSearch.resolve(completion)
            resolving = false
            if let place { pick(place) } else { notFound = true }
        }
    }

    private func submit() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !resolving else { return }
        resolving = true
        Task {
            let place = await PlaceSearch.first(query: text, near: location.searchRegion)
            resolving = false
            if let place { pick(place) } else { notFound = true }
        }
    }
}
