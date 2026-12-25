//
//  LiveCard.swift
//  Stengt tunnel
//
//  Reactions on the tunnel's screen: four buttons, how many have pressed each
//  in the last half hour, and the emojis flying up as people react.
//

import SwiftUI

struct LiveCard: View {
    @ObservedObject var live: LiveConnection

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let summary = live.summary {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Live")
                        .font(.title3.weight(.heavy))
                    Spacer()
                    if summary.showsWatching {
                        Text(String(format: NSLocalizedString("%lld watching", comment: "Others who have the tunnel open"), summary.others))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.muted)
                            .monospacedDigit()
                    }
                }

                HStack(spacing: 8) {
                    ForEach(Reaction.allCases) { reaction in
                        button(reaction, count: summary.count(reaction))
                    }
                }

                Text("Reactions in the last 30 min")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            .foregroundStyle(Theme.text)
            .card()
            .overlay(alignment: .bottom) {
                if !reduceMotion {
                    sky
                }
            }
        }
    }

    private func button(_ reaction: Reaction, count: Int?) -> some View {
        let mine = live.mine == reaction
        return Button {
            live.react(reaction)
        } label: {
            VStack(spacing: 2) {
                Text(verbatim: reaction.emoji)
                    .font(.system(size: 30))
                Text(verbatim: reaction.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 66)
            .padding(.horizontal, 2)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(mine ? Theme.link : Theme.line, lineWidth: 2)
            )
            .overlay(alignment: .topTrailing) {
                if let count {
                    Text(verbatim: "\(count)")
                        .font(.caption.weight(.heavy))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .foregroundStyle(.white)
                        .background(Theme.badgeRed, in: Capsule())
                        .offset(x: 4, y: -6)
                }
            }
        }
        .buttonStyle(ReactionButtonStyle())
        .accessibilityLabel(Text(label(reaction, count: count)))
        .accessibilityAddTraits(mine ? .isSelected : [])
    }

    private func label(_ reaction: Reaction, count: Int?) -> String {
        if let count {
            return String(format: NSLocalizedString("React: %@, %lld in the last 30 minutes", comment: "Accessibility: a reaction and its count"), reaction.title, count)
        }
        return String(format: NSLocalizedString("React: %@", comment: "Accessibility: a reaction"), reaction.title)
    }

    /// The emojis in flight. They start at their own button and rise past the top of the card.
    private var sky: some View {
        GeometryReader { geometry in
            let column = geometry.size.width / CGFloat(Reaction.allCases.count)
            ForEach(live.flyers) { flyer in
                let index = Reaction.allCases.firstIndex(of: flyer.reaction) ?? 0
                FlyingEmoji(flyer: flyer) {
                    live.landed(flyer)
                }
                .position(x: column * (CGFloat(index) + 0.5), y: geometry.size.height - 70)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FlyingEmoji: View {
    let flyer: Flyer
    let landed: () -> Void

    @State private var flown = false

    var body: some View {
        Text(verbatim: flyer.reaction.emoji)
            .font(.system(size: flyer.own ? 52 : 40))
            .offset(x: flown ? CGFloat(flyer.drift) * 36 : 0, y: flown ? -300 : 0)
            .opacity(flown ? 0 : 1)
            .scaleEffect(flown ? 1.15 : 0.7)
            .onAppear {
                withAnimation(.easeOut(duration: 1.8)) {
                    flown = true
                }
                Task {
                    try? await Task.sleep(nanoseconds: 1_900_000_000)
                    landed()
                }
            }
    }
}

/// The emoji gives a little bounce when pressed.
private struct ReactionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.5), value: configuration.isPressed)
    }
}
