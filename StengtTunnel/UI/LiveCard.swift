//
//  LiveCard.swift
//  Stengt tunnel
//
//  The live card on the tunnel's screen, as on the website: cars on the edge,
//  "In the queue here", four reactions with how many have pressed each in the
//  last half hour, and the emojis flying up as people react.
//

import SwiftUI

struct LiveCard: View {
    @ObservedObject var live: LiveConnection
    /// Where the tunnel is, when it is known. Without it the position is never asked for.
    var lat: Double?
    var lon: Double?
    var tunnelClosed: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let summary = live.summary {
            VStack(spacing: 0) {
                QueueRoadView(count: live.cars, flows: live.carsDrive(tunnelClosed: tunnelClosed), own: live.marker != nil)
                VStack(alignment: .leading, spacing: 12) {
                    queueButton

                    HStack(spacing: 8) {
                        ForEach(Reaction.allCases) { reaction in
                            button(reaction, count: shown(summary.count(reaction)))
                        }
                    }

                    foot(summary)
                }
                .foregroundStyle(Theme.text)
                .card()
            }
            .overlay(alignment: .bottom) {
                if !reduceMotion {
                    sky
                }
            }
            .alert("It looks like you are moving. Are you a passenger?", isPresented: $live.asksPassenger) {
                Button("I am a passenger") { live.confirmPassenger() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var queueButton: some View {
        let on = live.marker != nil
        return Button {
            live.toggleMarker(lat: lat, lon: lon)
        } label: {
            HStack(spacing: 8) {
                if live.isMarking {
                    ProgressView()
                } else if on {
                    Image(systemName: "checkmark")
                }
                Text(on ? LocalizedStringKey("In the queue here (undo)") : LocalizedStringKey("In the queue here"))
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(on ? Theme.surface : Theme.link)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(on ? Theme.link : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.link, lineWidth: 2))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(live.isMarking)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// "12 følger med · 5 står i kø · 3 nær", or what the numbers on the buttons cover.
    private func foot(_ summary: LiveSummary) -> some View {
        var numbers: [String] = []
        if summary.showsWatching {
            numbers.append(String(format: NSLocalizedString("%lld watching", comment: "Others who have the tunnel open"), summary.others))
        }
        if summary.showsQueueing {
            numbers.append(String(format: NSLocalizedString("%lld in the queue", comment: "Those who say they stand in the queue at the tunnel"), summary.queueing))
        }
        if summary.showsNear {
            numbers.append(String(format: NSLocalizedString("%lld near", comment: "Of those in the queue, how many are near the tunnel"), summary.near))
        }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            if !numbers.isEmpty {
                Text(numbers.joined(separator: " · "))
                    .fontWeight(.semibold)
                    .monospacedDigit()
            } else if summary.showsReactions {
                Text("Reactions in the last 30 min")
            }
            Spacer(minLength: 0)
            if let url = URL(string: "https://stengttunnel.no/personvern#live") {
                Link("About the numbers", destination: url)
                    .foregroundStyle(Theme.link)
                    .fixedSize()
            }
        }
        .font(.footnote)
        .foregroundStyle(Theme.muted)
    }

    private func shown(_ count: Int?) -> Int? {
        guard let count else { return nil }
        let now = Int((Double(count) * live.counted).rounded())
        return now > 0 ? now : nil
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
                    Text(verbatim: count > 999 ? "999+" : "\(count)")
                        .font(.caption.weight(.heavy))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .foregroundStyle(.white)
                        .background(Color(hex: 0x0B5CAD), in: Capsule())
                        .offset(x: 4, y: -6)
                }
            }
        }
        .buttonStyle(ReactionButtonStyle())
        .modifier(Shake(turns: live.feeling == reaction ? 9 : 0))
        .animation(live.feeling == reaction ? .linear(duration: 1.65) : nil, value: live.feeling)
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
        HStack(spacing: 3) {
            Text(verbatim: flyer.reaction.emoji)
                .font(.system(size: flyer.size))
            if flyer.count > 1 {
                Text(verbatim: "×\(flyer.count)")
                    .font(.system(size: 20, weight: .heavy))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .foregroundStyle(Theme.text)
                    .background(Theme.surface, in: Capsule())
            }
        }
        .fixedSize()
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

/// From side to side, for the reaction most have pressed.
private struct Shake: GeometryEffect {
    var turns: CGFloat

    var animatableData: CGFloat {
        get { turns }
        set { turns = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 3 * sin(turns * 2 * .pi), y: 0))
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
