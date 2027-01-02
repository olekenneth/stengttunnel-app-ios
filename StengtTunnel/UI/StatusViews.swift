//
//  StatusViews.swift
//  Stengt tunnel
//
//  The status of a tunnel in three sizes: the panel on the tunnel's own
//  screen, the card for a saved tunnel, and the row in a list.
//

import SwiftUI

/// The big status on the tunnel's own screen.
struct StatusPanel: View {
    var status: TunnelStatus
    var refreshing = false

    var body: some View {
        HStack(alignment: .center, spacing: 20) {
            TrafficLight(lamp: status.lamp, height: 134)
            VStack(alignment: .leading, spacing: 6) {
                Text(status.title)
                    .font(.system(size: 40, weight: .heavy))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                if let detail = status.detail {
                    Text(detail)
                        .font(.callout.weight(.semibold))
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let asOf = status.asOf {
                    Text(StatusText.current.asOfText(asOf) + (refreshing ? " · " + NSLocalizedString("checking …", comment: "While the status is fetched") : ""))
                        .font(.subheadline)
                        .opacity(0.85)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 176, alignment: .leading)
        .background(Theme.field(status.kind), in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A saved tunnel on the first screen.
struct StatusCard: View {
    var name: String
    var subtitle: String = ""
    var status: TunnelStatus
    /// The arrow that says the card can be tapped.
    var showsArrow = true
    /// What people say at the tunnel right now, also when the status has not changed.
    var pulse: TunnelPulse?

    var body: some View {
        let locked = status.kind == .locked
        let queue = locked ? 0 : pulse?.queueing ?? 0
        HStack(alignment: .center, spacing: 14) {
            if locked {
                Image(systemName: "lock.fill")
                    .font(.title2)
                    .frame(width: 30)
            } else {
                TrafficLight(lamp: status.lamp, height: 84)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.headline)
                    .lineLimit(1)
                Text(status.title)
                    .font(.system(size: 26, weight: .heavy))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if locked {
                    Text("The status is shown with Stengt tunnel+")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                } else if let detail = status.detail {
                    Text(detail)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if !locked, let pulse, !pulse.isEmpty {
                PulseCorner(pulse: pulse)
            }
            if showsArrow {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .opacity(0.7)
            }
        }
        .foregroundStyle(locked ? Theme.lockedText : .white)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, queue > 0 ? 34 : 12)
        .frame(maxWidth: .infinity, minHeight: 108, alignment: .leading)
        .overlay(alignment: .bottom) {
            if queue > 0 {
                QueueStrip(count: queue)
            }
        }
        .background(Theme.field(status.kind), in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .shadow(color: Color(hex: 0x0F1B26).opacity(0.12), radius: 6, x: 0, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The two most used reactions in the last half hour, and how many say they stand in the queue.
private struct PulseCorner: View {
    var pulse: TunnelPulse

    var body: some View {
        let counts = pulse.counts
        VStack(alignment: .trailing, spacing: 1) {
            if !counts.isEmpty {
                Text(verbatim: counts.prefix(2).map { "\($0.reaction.emoji) \($0.count)" }.joined(separator: "  "))
                    .font(.subheadline.weight(.bold))
                    .contentTransition(.numericText())
                    .accessibilityLabel(Text(verbatim: counts.map { "\($0.reaction.title) \($0.count)" }.joined(separator: ", ")))
                Text("last 30 min")
                    .font(.caption2)
            }
            if pulse.queueing > 0 {
                Text(String(format: NSLocalizedString("%lld in the queue", comment: "Those who say they stand in the queue at the tunnel"), pulse.queueing))
                    .font(.caption.weight(.semibold))
            }
        }
        .monospacedDigit()
        .fixedSize()
        .animation(.default, value: pulse)
    }
}

/// One car for each who stands in the queue, bumper to bumper towards the tunnel. A long queue runs out of the card.
private struct QueueStrip: View {
    var count: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: 1) {
            ForEach((0..<min(count, 14)).reversed(), id: \.self) { index in
                Image("QueueCar\(index % 8)")
                    .resizable()
                    .frame(width: 26, height: 14)
            }
            Image("QueuePortal")
                .resizable()
                .frame(width: 36, height: 26)
        }
        .fixedSize()
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12)],
                             startPoint: .leading, endPoint: .trailing))
        .accessibilityHidden(true)
    }
}

/// A small pill: "Stengt", "Delvis", "Stenger snart".
struct StatusBadge: View {
    var status: TunnelStatus

    var body: some View {
        if let text {
            Text(text)
                .font(.footnote.weight(.heavy))
                .padding(.horizontal, 9)
                .padding(.vertical, 2)
                .foregroundStyle(.white)
                .background(Theme.tint(status.kind), in: Capsule())
        }
    }

    private var text: String? {
        switch status.kind {
        case .closed: return NSLocalizedString("Closed", comment: "Status title")
        case .partial: return NSLocalizedString("Partly", comment: "Badge: partly closed")
        case .soon: return status.title
        case .crowd: return NSLocalizedString("Reported closed", comment: "Badge")
        default: return nil
        }
    }
}

/// One tunnel in a list. The light is left out when the status is not to be shown.
struct TunnelRow: View {
    var tunnel: Tunnel
    var status: TunnelStatus?
    var detail: String?
    var distance: Double?

    var body: some View {
        HStack(spacing: 12) {
            if let status {
                TrafficLight(lamp: status.lamp, height: 40, glow: false)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(tunnel.name)
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                let line = detail ?? tunnel.subtitle
                if !line.isEmpty {
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                if let status {
                    StatusBadge(status: status)
                }
                if let distance {
                    Text(Geo.distanceText(distance))
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                        .monospacedDigit()
                }
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

/// The nudge towards Stengt tunnel+ where something is held back.
struct PlusGate: View {
    var text: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "lock.fill")
                Text(LocalizedStringKey(text))
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
            }
            .foregroundStyle(Theme.text)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .strokeBorder(Color(hex: 0xDFA114), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 12) {
            StatusPanel(status: TunnelStatus(kind: .closed, title: "Stengt", detail: "Siden kl. 14:05 · Ulykke · sluttid ikke oppgitt", asOf: Date()))
            StatusCard(name: "Oslofjordtunnelen", status: TunnelStatus(kind: .open, title: "Åpen", detail: "Ingen meldte stenginger"))
            StatusCard(name: "Hammersborgtunnelen", status: TunnelStatus(kind: .partial, title: "Delvis stengt", detail: "Ett løp stengt, i retning mot Filipstad"))
            StatusCard(name: "Bamletunnelen", status: .locked)
            PlusGate(text: "See which tunnels are closed with **Stengt tunnel+**") {}
        }
        .padding()
    }
    .background(Theme.background)
}
