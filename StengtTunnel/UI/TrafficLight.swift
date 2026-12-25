//
//  TrafficLight.swift
//  Stengt tunnel
//
//  The traffic light: the status indicator of Stengt tunnel since the first
//  version. Red is closed, yellow is uncertain, green is open.
//

import SwiftUI

struct TrafficLight: View {
    var lamp: Lamp
    /// The height of the housing; the width follows (48 × 134).
    var height: CGFloat = 100
    /// A soft glow around the lit lamp. Off in small sizes.
    var glow = true

    private var width: CGFloat { height * 48 / 134 }

    var body: some View {
        let diameter = height * 38 / 134
        let gap = height * 5 / 134
        VStack(spacing: gap) {
            light(.red, color: Theme.lampRed, diameter: diameter)
            light(.yellow, color: Theme.lampYellow, diameter: diameter)
            light(.green, color: Theme.lampGreen, diameter: diameter)
        }
        .frame(width: width, height: height)
        .background(Color.black, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: max(1, height / 60)))
        .accessibilityElement()
        .accessibilityLabel(Text(label))
    }

    private func light(_ which: Lamp, color: Color, diameter: CGFloat) -> some View {
        let on = lamp == which
        return Circle()
            .fill(on ? color : Theme.lampOff)
            .frame(width: diameter, height: diameter)
            .shadow(color: on && glow ? color.opacity(0.8) : .clear, radius: on && glow ? height / 22 : 0)
    }

    private var label: String {
        switch lamp {
        case .red: return NSLocalizedString("Traffic light showing red", comment: "Accessibility")
        case .yellow: return NSLocalizedString("Traffic light showing yellow", comment: "Accessibility")
        case .green: return NSLocalizedString("Traffic light showing green", comment: "Accessibility")
        case .off: return NSLocalizedString("Traffic light with no light", comment: "Accessibility")
        }
    }

    /// The light as an image, for CarPlay lists.
    @MainActor
    static func image(_ lamp: Lamp) -> UIImage {
        let renderer = ImageRenderer(content: TrafficLight(lamp: lamp, height: 110, glow: false).frame(width: 115, height: 115))
        renderer.scale = 3
        return renderer.uiImage ?? UIImage()
    }
}

#Preview {
    HStack(spacing: 20) {
        TrafficLight(lamp: .red)
        TrafficLight(lamp: .yellow)
        TrafficLight(lamp: .green)
        TrafficLight(lamp: .off)
        TrafficLight(lamp: .green, height: 40, glow: false)
    }
    .padding()
    .background(Theme.field(.open))
}
