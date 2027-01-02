//
//  QueueRoadView.swift
//  Stengt tunnel
//
//  The road on the edge of the live card: cars that drive through an open
//  tunnel, or queue in front of a closed one. Decoration only.
//

import SwiftUI

struct QueueRoadView: View {
    /// The cars in the picture, the visitor's own included.
    var count: Int
    var flows: Bool
    var own: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = Model()

    static let height: CGFloat = 32
    private static let styles = 8

    /// Moved by the drawing itself, so the view is not made again for every frame.
    private final class Model {
        var road = QueueRoad()
        var last: Date?
    }

    private struct Picture: Equatable {
        var width: CGFloat
        var count: Int
        var flows: Bool
        var own: Bool
    }

    var body: some View {
        GeometryReader { space in
            let picture = Picture(width: space.size.width, count: count, flows: flows, own: own)
            TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion || scenePhase != .active)) { timeline in
                Canvas { context, size in
                    move(to: timeline.date)
                    draw(in: &context, size: size)
                }
                // Draws again when the picture changes while it stands still.
                .id(reduceMotion ? "\(picture)" : "moving")
            }
            .onChange(of: picture, initial: true) { _, new in
                guard new.width > 0 else { return }
                model.road.set(width: new.width, count: new.count, flows: new.flows, own: new.own)
            }
        }
        .frame(height: Self.height)
        .overlay(alignment: .bottomTrailing) {
            Image("QueuePortal")
                .resizable()
                .frame(width: QueueRoad.portalWidth, height: Self.height)
                .padding(.trailing, QueueRoad.portalInset)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func move(to date: Date) {
        if reduceMotion {
            model.road.settle()
        } else if let last = model.last {
            model.road.step(date.timeIntervalSince(last))
        }
        model.last = date
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let road = model.road
        for car in road.cars + (road.ownCar.map { [$0] } ?? []) {
            let image = Image(car.own ? "QueueCarOwn" : "QueueCar\(car.style % Self.styles)")
            let box = CGRect(x: car.x, y: size.height - 16, width: QueueRoad.carWidth, height: 16)
            context.opacity = reduceMotion ? 1 : road.opacity(car)
            context.draw(image, in: box)
            if car.own, !car.leaving {
                context.draw(Text("You").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.link),
                             at: CGPoint(x: box.midX, y: box.minY - 6))
            }
        }
    }
}
