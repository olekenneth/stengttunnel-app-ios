//
//  SiriAnswer.swift
//  Stengt tunnel
//
//  The answer to a question to Siri: what is said, and the cards shown with
//  it where there is a screen.
//

import AppIntents
import SwiftUI

struct SiriAnswer {
    /// Everything, for when there is nothing to look at.
    var full: String
    /// Said or shown together with the cards.
    var short: String
    var items: [SpokenStatus.Item]

    var dialog: IntentDialog {
        IntentDialog(full: "\(full)", supporting: "\(short)")
    }

    @MainActor
    static func one(slug: String, name: String) async -> SiriAnswer {
        let store = TunnelStore.shared
        let status = await store.statusForSiri([slug])[slug] ?? .unknown(asOf: nil)
        let item = SpokenStatus.Item(name: store.tunnel(slug)?.name ?? name, status: status)
        return SiriAnswer(full: withSourceNote(SpokenStatus.sentence(item), [item]),
                          short: SpokenStatus.headline(item), items: [item])
    }

    /// The saved tunnels, with the same rule for how many are free as on the first screen.
    @MainActor
    static func mine() async -> SiriAnswer {
        let store = TunnelStore.shared
        let plus = PlusStore.shared
        // The app may have been started just for this, so the App Store has not been asked yet.
        await plus.refreshEntitlement()
        let favorites = FavoriteStore.shared.favorites
        let unlocked = favorites.enumerated()
            .filter { FavoriteRules.isUnlocked(index: $0.offset, hasPlus: plus.isActive) }
            .map(\.element)
        var statuses: [String: TunnelStatus] = [:]
        if !unlocked.isEmpty {
            statuses = await store.statusForSiri(unlocked.map(\.urlFriendly))
        }
        let items = unlocked.map { favorite in
            SpokenStatus.Item(name: store.tunnel(favorite.urlFriendly)?.name ?? favorite.roadName,
                              status: statuses[favorite.urlFriendly] ?? .unknown(asOf: nil))
        }
        let now = Date()
        let text = withSourceNote(SpokenStatus.summary(items, locked: favorites.count - unlocked.count, now: now), items)
        // The cards start with the ones that are not simply open.
        let sorted = items.filter { SpokenStatus.needsAttention($0.status, now: now) }
            + items.filter { !SpokenStatus.needsAttention($0.status, now: now) }
        return SiriAnswer(full: text, short: text, items: sorted)
    }

    @MainActor
    private static func withSourceNote(_ text: String, _ items: [SpokenStatus.Item]) -> String {
        guard items.contains(where: { $0.status.degraded }), let note = TunnelStore.shared.sourceNote else { return text }
        return text + " " + note
    }
}

/// The cards under Siri's answer. Like a widget: nothing to tap, and no animation.
struct SiriAnswerView: View {
    var answer: SiriAnswer

    /// There is room for about this many.
    private static let maxCards = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if answer.items.count == 1, let item = answer.items.first {
                Text(verbatim: item.name)
                    .font(.title3.weight(.heavy))
                StatusPanel(status: item.status)
            } else {
                ForEach(Array(answer.items.prefix(Self.maxCards).enumerated()), id: \.offset) { _, item in
                    StatusCard(name: item.name, status: item.status, showsArrow: false)
                }
            }
        }
        .padding(answer.items.isEmpty ? 0 : 12)
    }
}

#if DEBUG
/// The answer on a screen of its own (`-debugAsk`), since a simulator cannot be asked aloud. Runs the intents
/// themselves, without the rest of the app, as when Siri starts it.
struct SiriAnswerPreview: View {
    var question: String

    @State private var found: [String] = []
    @State private var answer: SiriAnswer?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: "? " + question)
                .font(.headline)
            ForEach(found, id: \.self) { line in
                Text(verbatim: "= " + line)
            }
            if let answer {
                Text(verbatim: answer.full)
                    .font(.title3)
                SiriAnswerView(answer: answer)
            }
            if let error {
                Text(verbatim: error)
                    .foregroundStyle(.red)
            }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background)
        .task {
            do {
                if question == "mine" {
                    _ = try await CheckMyTunnelsIntent().perform()
                    answer = await SiriAnswer.mine()
                } else {
                    let matches = try await TunnelQuery().entities(matching: question)
                    found = matches.map { "\($0.name) (\($0.place))" }
                    guard let match = matches.first else { return }
                    let intent = CheckTunnelIntent()
                    intent.tunnel = match
                    _ = try await intent.perform()
                    answer = await SiriAnswer.one(slug: match.id, name: match.name)
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
#endif
