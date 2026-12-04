import Foundation

/// 즐겨찾기와 최근 검색. 기기(UserDefaults)에만 저장한다.
final class Store: ObservableObject {
    @Published private(set) var favorites: [Place] = []
    @Published private(set) var recents: [Place] = []

    private let defaults: UserDefaults
    private let favoritesKey = "favorites.v1"
    private let recentsKey = "recents.v1"
    private let recentLimit = 20

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        favorites = load(favoritesKey)
        recents = load(recentsKey)
    }

    func isFavorite(_ place: Place) -> Bool {
        favorites.contains { $0.id == place.id }
    }

    func toggleFavorite(_ place: Place) {
        if isFavorite(place) {
            favorites.removeAll { $0.id == place.id }
        } else {
            favorites.insert(place, at: 0)
        }
        save(favorites, favoritesKey)
    }

    func removeFavorites(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where favorites.indices.contains(index) {
            favorites.remove(at: index)
        }
        save(favorites, favoritesKey)
    }

    func addRecent(_ place: Place) {
        recents.removeAll { $0.id == place.id }
        recents.insert(place, at: 0)
        if recents.count > recentLimit { recents = Array(recents.prefix(recentLimit)) }
        save(recents, recentsKey)
    }

    func clearRecents() {
        recents = []
        defaults.removeObject(forKey: recentsKey)
    }

    func clearAll() {
        favorites = []
        recents = []
        defaults.removeObject(forKey: favoritesKey)
        defaults.removeObject(forKey: recentsKey)
    }

    private func load(_ key: String) -> [Place] {
        guard let data = defaults.data(forKey: key),
              let places = try? JSONDecoder().decode([Place].self, from: data) else { return [] }
        return places
    }

    private func save(_ places: [Place], _ key: String) {
        if let data = try? JSONEncoder().encode(places) {
            defaults.set(data, forKey: key)
        }
    }
}

enum SettingsKey {
    static let departureAlerts = "settings.departureAlerts"
    static let bufferMinutes = "settings.bufferMinutes"
}
