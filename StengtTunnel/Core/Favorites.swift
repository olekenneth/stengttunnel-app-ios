//
//  Favorites.swift
//  Stengt tunnel
//
//  The saved tunnels and the rule for how many are free.
//

import Foundation

/// Stored as `favorites.data` since version 1; the field names must not change.
struct Favorite: Identifiable, Codable, Equatable {
    var id = UUID()
    var roadName: String
    var urlFriendly: String

    static func == (lhs: Favorite, rhs: Favorite) -> Bool {
        lhs.urlFriendly == rhs.urlFriendly
    }
}

/// One tunnel is free. More need Stengt tunnel+.
enum FavoriteRules {
    static let freeLimit = 1

    /// Whether one more tunnel can be saved.
    static func canAdd(count: Int, hasPlus: Bool) -> Bool {
        hasPlus || count < freeLimit
    }

    /// Whether the favourite at `index` shows its status. The first ones in
    /// the list are the free ones, so the user picks by reordering.
    static func isUnlocked(index: Int, hasPlus: Bool) -> Bool {
        hasPlus || index < freeLimit
    }

    static func lockedCount(count: Int, hasPlus: Bool) -> Int {
        hasPlus ? 0 : max(0, count - freeLimit)
    }
}

extension Array where Element == Favorite {
    func contains(slug: String) -> Bool {
        contains { $0.urlFriendly == slug }
    }

    /// Adds a tunnel last, if the rule allows it. Returns false when Stengt tunnel+ is needed.
    mutating func add(slug: String, name: String, hasPlus: Bool) -> Bool {
        guard !contains(slug: slug) else { return true }
        guard FavoriteRules.canAdd(count: count, hasPlus: hasPlus) else { return false }
        append(Favorite(roadName: name, urlFriendly: slug))
        return true
    }

    mutating func remove(slug: String) {
        removeAll { $0.urlFriendly == slug }
    }

    /// A tunnel that has a new address in the register: the favourite follows, without duplicates.
    mutating func rename(slug old: String, to new: String, name: String) {
        guard let index = firstIndex(where: { $0.urlFriendly == old }) else { return }
        if contains(slug: new) {
            remove(at: index)
        } else {
            self[index].urlFriendly = new
            self[index].roadName = name
        }
    }
}
