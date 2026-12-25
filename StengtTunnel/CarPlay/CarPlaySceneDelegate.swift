//
//  CarPlaySceneDelegate.swift
//  Stengt tunnel
//
//  The saved tunnels and their status in CarPlay.
//

import CarPlay
import Combine
import Foundation

@MainActor
class CarPlaySceneDelegate: UIResponder, @preconcurrency CPTemplateApplicationSceneDelegate {
    private let store = TunnelStore.shared
    private let favorites = FavoriteStore.shared
    private let plus = PlusStore.shared

    private var interfaceController: CPInterfaceController?
    private var list: CPListTemplate?
    private var cancellables = Set<AnyCancellable>()
    private var images: [Lamp: UIImage] = [:]

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController

        let list = CPListTemplate(title: "Stengt tunnel", sections: sections())
        list.tabSystemItem = .favorites
        list.emptyViewTitleVariants = [String(localized: "No saved tunnels")]
        list.emptyViewSubtitleVariants = [String(localized: "Save a tunnel in the app on your phone.")]
        self.list = list
        interfaceController.setRootTemplate(list, animated: true, completion: nil)

        // Draw again when the status, the saved tunnels or the subscription changes.
        Publishers.Merge3(store.objectWillChange.map { _ in () },
                          favorites.objectWillChange.map { _ in () },
                          plus.objectWillChange.map { _ in () })
            .debounce(for: .milliseconds(200), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.update()
                }
            }
            .store(in: &cancellables)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        cancellables.removeAll()
        self.interfaceController = nil
        list = nil
        store.release("carplay")
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        store.retain("carplay")
        update()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        store.release("carplay")
    }

    private func update() {
        list?.updateSections(sections())
    }

    private func image(_ lamp: Lamp) -> UIImage {
        if let image = images[lamp] {
            return image
        }
        let image = TrafficLight.image(lamp)
        images[lamp] = image
        return image
    }

    /// The tunnels with their status first, then the ones that need Stengt tunnel+.
    private func sections() -> [CPListSection] {
        var unlocked: [CPListItem] = []
        var locked: [CPListItem] = []

        for (index, favorite) in favorites.favorites.enumerated() {
            let slug = favorite.urlFriendly
            let name = store.tunnel(slug)?.name ?? favorite.roadName
            if FavoriteRules.isUnlocked(index: index, hasPlus: plus.isActive) {
                let status = store.status(for: slug)
                let detail = [status.title, status.detail].compactMap { $0 }.joined(separator: " · ")
                let item = CPListItem(text: name, detailText: detail, image: image(status.lamp))
                item.handler = { [weak self] _, completion in
                    Task { @MainActor in
                        await self?.store.refresh()
                        completion()
                    }
                }
                unlocked.append(item)
            } else {
                let item = CPListItem(text: name, detailText: nil, image: image(.off))
                item.isEnabled = false
                locked.append(item)
            }
        }

        var sections: [CPListSection] = []
        if !unlocked.isEmpty {
            sections.append(CPListSection(items: unlocked))
        }
        if !locked.isEmpty {
            sections.append(CPListSection(items: locked, header: String(localized: "Buy Stengt tunnel+"), sectionIndexTitle: nil))
        }
        return sections
    }
}
