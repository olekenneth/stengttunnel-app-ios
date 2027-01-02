//
//  Theme.swift
//  Stengt tunnel
//
//  The colours and shapes of stengttunnel.no.
//

import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }
}

enum Theme {
    static let skyTop = Color(light: 0x3FA6E0, dark: 0x0B2545)
    static let skyBottom = Color(light: 0xA9DAF8, dark: 0x13315C)
    static let onSky = Color(light: 0x06263D, dark: 0xF2F7FB)
    static let onSkyMuted = Color(light: 0x12405F, dark: 0xB9CDE0)
    static let background = Color(light: 0xEEF3F7, dark: 0x0A1622)
    static let surface = Color(light: 0xFFFFFF, dark: 0x12212F)
    static let text = Color(light: 0x0F1B26, dark: 0xEEF3F7)
    static let muted = Color(light: 0x4A5A68, dark: 0xA9B8C6)
    static let line = Color(light: 0xDDE5EC, dark: 0x22364A)
    static let link = Color(light: 0x0B5CAD, dark: 0x8ECAE6)
    static let badgeRed = Color(light: 0xC0302B, dark: 0xD8443E)
    static let badgeAmber = Color(light: 0x9A4A00, dark: 0xF4C460)
    static let crowd = Color(hex: 0x6941C6)
    static let noticeBackground = Color(light: 0xE3F5EC, dark: 0x0F3D2A)
    static let noticeText = Color(light: 0x0B4A30, dark: 0xC9F1DC)
    static let asphalt = Color(hex: 0x3A3A3A)
    static let lane = Color(hex: 0xFFD21F)
    static let star = Color(hex: 0xF5B301)
    static let lockedText = Color(hex: 0x3A2A00)

    static let lampRed = Color(hex: 0xF26A67)
    static let lampYellow = Color(hex: 0xFBA833)
    static let lampGreen = Color(hex: 0x6CC198)
    static let lampOff = Color(hex: 0x7E7B7B)

    static let radius: CGFloat = 18

    static var sky: LinearGradient {
        LinearGradient(colors: [skyTop, skyBottom], startPoint: .top, endPoint: .bottom)
    }

    /// The colour field behind a status: the same in light and dark mode, always with white text
    /// (dark text on the yellow one for a locked tunnel).
    static func field(_ kind: StatusKind) -> LinearGradient {
        let colors: [Color]
        switch kind {
        case .closed: colors = [Color(hex: 0xD23A33), Color(hex: 0xA5221D)]
        case .partial: colors = [Color(hex: 0xC95A0E), Color(hex: 0x9A4206)]
        case .open: colors = [Color(hex: 0x13915C), Color(hex: 0x0B6B43)]
        case .soon: colors = [Color(hex: 0xA35F00), Color(hex: 0x7D4700)]
        case .crowd: colors = [Color(hex: 0x7A52D6), Color(hex: 0x5631AD)]
        case .locked: colors = [Color(hex: 0xF6C445), Color(hex: 0xDFA114)]
        case .unknown, .loading: colors = [Color(hex: 0x5A6677), Color(hex: 0x3F4A5A)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// One colour per status, for map markers and badges.
    static func tint(_ kind: StatusKind) -> Color {
        switch kind {
        case .closed: return Color(hex: 0xD23A33)
        case .partial: return Color(hex: 0xC95A0E)
        case .open: return Color(hex: 0x13915C)
        case .soon: return Color(hex: 0xA35F00)
        case .crowd: return crowd
        case .locked: return Color(hex: 0xDFA114)
        case .unknown, .loading: return Color(hex: 0x5A6677)
        }
    }
}

/// A white card on the page background.
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .shadow(color: Color(hex: 0x0F1B26).opacity(0.06), radius: 8, x: 0, y: 3)
    }
}

extension View {
    func card() -> some View {
        modifier(CardBackground())
    }
}

/// The road under the sky: asphalt with a yellow centre line.
struct LaneDivider: View {
    var body: some View {
        ZStack {
            Theme.asphalt
            Line()
                .stroke(Theme.lane, style: StrokeStyle(lineWidth: 3, dash: [28, 20]))
                .frame(height: 3)
        }
        .frame(height: 14)
        .overlay(alignment: .top) {
            Color.black.frame(height: 3)
        }
        .accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}
