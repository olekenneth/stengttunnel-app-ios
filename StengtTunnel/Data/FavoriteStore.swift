//
//  FavoriteStore.swift
//  Stengt tunnel
//
//  The saved tunnels, in the same file as every earlier version of the app.
//

import Foundation
import SwiftUI

@MainActor
final class FavoriteStore: ObservableObject {
    static let shared = FavoriteStore()

    @Published private(set) var favorites: [Favorite] = []

    private init() {
        favorites = Self.read()
    }

    private static var fileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("favorites.data")
    }

    private static func read() -> [Favorite] {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Favorite].self, from: data)) ?? []
    }

    private func save() {
        // Siri knows the saved tunnels by name.
        defer { TunnelShortcuts.updateAppShortcutParameters() }
        guard let url = Self.fileURL else { return }
        do {
            try JSONEncoder().encode(favorites).write(to: url, options: .atomic)
        } catch {
            print("Could not save the favourites: \(error.localizedDescription)")
        }
    }

    func contains(_ slug: String) -> Bool {
        favorites.contains(slug: slug)
    }

    func index(of slug: String) -> Int? {
        favorites.firstIndex { $0.urlFriendly == slug }
    }

    /// Saves a tunnel. Returns false when the free tunnel is used and Stengt tunnel+ is needed.
    @discardableResult
    func add(slug: String, name: String, hasPlus: Bool) -> Bool {
        var list = favorites
        guard list.add(slug: slug, name: name, hasPlus: hasPlus) else { return false }
        favorites = list
        save()
        return true
    }

    func remove(slug: String) {
        favorites.remove(slug: slug)
        save()
    }

    func remove(atOffsets offsets: IndexSet) {
        favorites.remove(atOffsets: offsets)
        save()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        favorites.move(fromOffsets: source, toOffset: destination)
        save()
    }

    /// A tunnel that has a new address in the register.
    func rename(slug old: String, to new: String, name: String) {
        favorites.rename(slug: old, to: new, name: name)
        save()
    }
}
